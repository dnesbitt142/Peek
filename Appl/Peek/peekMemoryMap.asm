;
; SPDX-License-Identifier: Apache-2.0
;
;
; Bounded per-block memory display. Only populated while the display
; page is selected. The existing selected-owner handle scan supplies
; rows in ascending handle order; no new handle scan or kernel lock.
; Include in peek.asm after the swap-tier resolver.
;

PEEK_MAX_MAP = 192
; Pack the resident HF_FIXED state into the spare high bit. It is
; metadata, not part of the tier or movement identity.
PEEK_MAP_FIXED = 80h
PEEK_MAP_TIER_MASK = 7fh

PeekMapEntry struct
    PM_handle       word    ; GEOS handle number (not a generation ID)
    PM_owner        word    ; raw memory owner (may be a VM file handle)
    PM_size         word    ; size in paragraphs, logical when nonresident
    PM_location     word    ; resident segment or opaque swap ID
    PM_tier         byte    ; tier | PEEK_MAP_FIXED
    PM_previous     byte    ; NONE = no observed change, same tier = relocated
PeekMapEntry ends

CheckHack <size PeekMapEntry eq 10>
CheckHack <2 * size PeekMapEntry * PEEK_MAX_MAP + 6 le 4096>
CheckHack <size PeekThread * PEEK_MAX_THREADS le size PeekMapEntry * PEEK_MAX_MAP>

idata segment
peekMapCount            word 0
peekMapTotal            word 0
peekMapPriorCount       word 0
idata ends

udata segment
peekMapRows             PeekMapEntry PEEK_MAX_MAP dup (<>)
; Thread rows and previous-map rows are mutually exclusive: the map
; page's census never writes thread rows, and entering that page resets
; map history. Only the map refresh/graph consumes the previous rows.
; Keep live map rows separate (a delayed UI query can still see them).
; All callbacks run on the process thread; count is cleared before reuse.
peekThreads             label PeekThread
peekMapPriorRows        PeekMapEntry PEEK_MAX_MAP dup (<>)
udata ends

PeekCode segment resource

;
; Reset on page/identity change or failed sample. DS = dgroup.
; Counts delimit all valid storage, so no need to clear unused records.
;
PeekMapReset proc far
        mov     ds:[peekMapCount], 0
        mov     ds:[peekMapTotal], 0
        mov     ds:[peekMapPriorCount], 0
        ret
PeekMapReset endp

;
; Begin immediately before the selected-owner census. Save the previous
; valid rows, keeping only one earlier sample. DS = dgroup.
;
PeekMapBeginSample proc far
    uses ax, cx, si, di, es
    .enter
        ; Invalidate the overlaid thread rows before the first write.
        clr     ds:[peekThreadCount]
        mov     cx, ds:[peekMapCount]
        mov     ds:[peekMapPriorCount], cx
        jcxz    clearCurrent
        ; Five words per record (10 bytes).
        mov     ax, cx
        shl     cx, 1
        shl     cx, 1
        add     cx, ax
        segmov  es, ds, ax
        mov     si, offset peekMapRows
        mov     di, offset peekMapPriorRows
        cld
        rep     movsw
clearCurrent:
        mov     ds:[peekMapCount], 0
        mov     ds:[peekMapTotal], 0
    .leave
        ret
PeekMapBeginSample endp

;
; ES:BX = selected-owned real memory handle, DS = dgroup. Existing
; caller has validated ownership, excluded fake physical gaps, holds
; the heap semaphore and inhibits thread switches. Preserve registers;
; do not lock blocks, call drivers, allocate or issue object messages.
;
PeekMapRecord proc near
    uses ax, cx, di
    .enter
        call    PeekBlockObserve
        inc     ds:[peekMapTotal]
        mov     di, ds:[peekMapCount]
        cmp     di, PEEK_MAX_MAP
        LONG jae done
        ; Row offset = count * 10; the bound prevents word overflow.
        mov     cx, di
        shl     di, 1
        shl     di, 1
        add     di, cx
        shl     di, 1
        add     di, offset peekMapRows
        mov     ds:[di].PM_handle, bx
        mov     ax, es:[bx].HM_owner
        mov     ds:[di].PM_owner, ax
        mov     ax, es:[bx].HM_size
        mov     ds:[di].PM_size, ax
        mov     ds:[di].PM_previous, PEEK_TIER_NONE
        mov     ax, es:[bx].HM_addr
        mov     ds:[di].PM_location, ax
        tst     ax
        jnz     resident
        ; Zero address: swapped records overlay two HandleMem fields.
        ; The swap ID has no physical-address meaning.
        test    es:[bx].HM_flags, mask HF_SWAPPED
        jz      notSwapped
        mov     ax, es:[bx].HSM_swapID
        mov     ds:[di].PM_location, ax
        mov     ax, es:[bx].HSM_swapDriver
        call    PeekSwapTier
        jmp     storeTier
notSwapped:
        mov     al, PEEK_TIER_DISCARD
        test    es:[bx].HM_flags, mask HF_DISCARDED
        jnz     storeTier
        mov     al, PEEK_TIER_OTHER
        jmp     storeTier
resident:
        ; A real-mode mapped heap segment above conventional memory
        ; is upper/mapped RAM, not evidence of a particular swap driver.
        cmp     ax, 0a000h
        mov     al, PEEK_TIER_CONV
        jb      testFixed
        mov     al, PEEK_TIER_UPPER
testFixed:
        ; Only actual resident blocks can reach this fixed-state test.
        ; Nonresident rows bypass it, just as in the main table.
        test    es:[bx].HM_flags, mask HF_FIXED
        jz      storeTier
        or      al, PEEK_MAP_FIXED
storeTier:
        mov     ds:[di].PM_tier, al
        inc     ds:[peekMapCount]
done:
    .leave
        ret
PeekMapRecord endp

;
; Called only after a completed, identity-validated snapshot, outside
; the heap lock. Merge two already sorted handle lists in linear time.
; Same handle, raw owner and recorded size are required before
; attributing a change. ATTENTION: GEOS may recycle a handle with all
; three equal between samples; this is observed movement, not a trace.
; The bounded list contains the first PEEK_MAX_MAP handles in ID order.
;
PeekMapEndSample proc far
    uses ax, cx, dx, si, di
    .enter
        mov     cx, ds:[peekMapCount]
        jcxz    done
        mov     dx, ds:[peekMapPriorCount]
        mov     si, offset peekMapRows
        mov     di, offset peekMapPriorRows
next:
        tst     dx
        jz      done
        mov     ax, ds:[si].PM_handle
        cmp     ax, ds:[di].PM_handle
        jb      advanceCurrent
        ja      advancePrior
        mov     ax, ds:[si].PM_owner
        cmp     ax, ds:[di].PM_owner
        jne     advanceBoth
        mov     ax, ds:[si].PM_size
        cmp     ax, ds:[di].PM_size
        jne     advanceBoth
        mov     al, ds:[di].PM_tier
        mov     ah, ds:[si].PM_tier
        and     ax, 7f7fh       ; ignore fixed flag in both tiers
        cmp     al, ah
        jne     moved
        mov     ax, ds:[di].PM_location
        cmp     ax, ds:[si].PM_location
        je      advanceBoth
moved:
        mov     al, ds:[di].PM_tier
        and     al, PEEK_MAP_TIER_MASK
        mov     ds:[si].PM_previous, al
advanceBoth:
        add     di, size PeekMapEntry
        dec     dx
advanceCurrent:
        add     si, size PeekMapEntry
        loop    next
        jmp     done
advancePrior:
        add     di, size PeekMapEntry
        dec     dx
        jmp     next
done:
    .leave
        ret
PeekMapEndSample endp

PeekCode ends
