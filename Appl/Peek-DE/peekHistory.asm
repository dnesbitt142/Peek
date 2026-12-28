;
; SPDX-License-Identifier: Apache-2.0
;
; Bounded lifetime observations. These are peaks and age since Peek first
; observed a geode, not lifetime kernel counters. Never retain a kernel
; pointer. The current snapshot owner index makes refresh linear in the
; number of entries (except ordinary hash collisions).
;
; ATTENTION: 96 records, one per displayed snapshot row. If an entry is
; absent (including a truncated snapshot), its history is forgotten.
; A geode identity that is entirely reused between polls is indistinguishable.
; No dynamic allocations, file writes or extra kernel-table scans.

PeekHistoryRecord struct
    PH_pid          word
    PH_serial       word
    PH_thread       word
    PH_name         char 8 dup (?) ; snapshot's ninth byte is always NUL
    PH_firstLow     word
    PH_firstHigh    word
    PH_ram          word
    PH_total        word
    PH_handles      word
    PH_lowRAM       word
PeekHistoryRecord ends

CheckHack <size PeekHistoryRecord eq 26>
; The first three identity words are contiguous in both structures;
; only the current row inserts the two-byte attribute word before name.
CheckHack <offset PE_name eq 8>
CheckHack <offset PH_name eq 6>
CheckHack <offset PE_firstThread eq 4>
CheckHack <offset PH_thread eq 4>
CheckHack <size PeekHistoryRecord * PEEK_MAX_ENTRIES + 4 lt 2560>

idata segment
peekHistoryNowLow   word 0
peekHistoryNowHigh  word 0
PeekHNoAge          byte "nicht verf", 9Fh, "gbar",0
idata ends

udata segment
peekHistory         PeekHistoryRecord PEEK_MAX_ENTRIES dup (<>)
udata ends

PeekCode segment resource

; Clear retained observations at start/reset. DS = dgroup; registers preserved.
PeekHistoryReset proc near
    uses ax,cx,di,es
    .enter
        segmov  es, ds, ax
        mov     di, offset peekHistory
        mov     cx, size PeekHistoryRecord * PEEK_MAX_ENTRIES / 2
        clr     ax
        cld
        rep     stosw
    .leave
    ret
PeekHistoryReset endp

; DS:SI = current entry, DS:DI = history record.
; Return Z if complete identity matches; preserve AX.
PeekHistoryIdentity proc near
    uses ax,bx,cx
    .enter
        mov     ax, ds:[si].PE_pid
        cmp     ax, ds:[di].PH_pid
        jne     done
        mov     ax, ds:[si].PE_serial
        cmp     ax, ds:[di].PH_serial
        jne     done
        mov     ax, ds:[si].PE_firstThread
        cmp     ax, ds:[di].PH_thread
        jne     done
        clr     bx
        mov     cx, 4
nameWord:
        mov     ax, {word} ds:[si+bx].PE_name
        cmp     ax, {word} ds:[di+bx].PH_name
        jne     done
        add     bx, 2
        loop    nameWord
        ; The index arithmetic changed flags after the last match.
        cmp     bx, 8
done:
    .leave
    ret
PeekHistoryIdentity endp

; Find current snapshot row by owner handle in AX. SI = entry or zero.
; Reuse the census hash lookup instead of maintaining a second probe loop.
; Preserve the caller's DI history record; PeekFindOwner preserves BX/CX.
PeekHistoryFindRow proc near
        push    di
        call    PeekFindOwner
        mov     si, di
        pop     di
        ret
PeekHistoryFindRow endp

; Update independent maxima in a matching record. Total means RAM+swap,
; not the sum of the two separately observed maxima. Saturate paragraph
; sums before comparing; existing per-entry values are already saturated.
PeekHistoryMax proc near
    uses ax
    .enter
        mov     ax, ds:[si].PE_memParas
        cmp     ax, ds:[di].PH_lowRAM
        jae     maxRAM
        mov     ds:[di].PH_lowRAM, ax
maxRAM:
        cmp     ax, ds:[di].PH_ram
        jbe     total
        mov     ds:[di].PH_ram, ax
total:
        add     ax, ds:[si].PE_swapParas
        jnc     totalFits
        mov     ax, 0ffffh
totalFits:
        cmp     ax, ds:[di].PH_total
        jbe     handles
        mov     ds:[di].PH_total, ax
handles:
        mov     ax, ds:[si].PE_handles
        cmp     ax, ds:[di].PH_handles
        jbe     done
        mov     ds:[di].PH_handles, ax
done:
    .leave
    ret
PeekHistoryMax endp

; Refresh after a valid snapshot. First retain matching history entries and
; release absent/changed records. Then fill empty slots for unmatched rows;
; even full-capacity replacement cannot evict another surviving record.
; The match byte in each current row is zeroed by PeekRefreshSnapshot.
PeekHistoryRefresh proc near
    uses ax,bx,cx,dx,si,di,bp,es
    .enter
        tst     ds:[peekSnapshotValid]
        jz      done
        call    TimerGetCount
        mov     ds:[peekHistoryNowLow], ax
        mov     ds:[peekHistoryNowHigh], bx
        segmov  es, ds, ax
        cld
        mov     di, offset peekHistory
        mov     cx, PEEK_MAX_ENTRIES
retain:
        mov     ax, ds:[di].PH_pid
        tst     ax
        jz      nextRetain
        call    PeekHistoryFindRow
        tst     si
        jz      forget
        call    PeekHistoryIdentity
        jne     forget
        call    PeekHistoryMax

        mov     ds:[si].PE_historyMatched, 1
        jmp     nextRetain
forget:
        clr     ds:[di].PH_pid
nextRetain:
        add     di, size PeekHistoryRecord
        loop    retain

        mov     cx, ds:[peekEntryCount]
        jcxz    done
        mov     si, offset peekEntries
        mov     di, offset peekHistory
fill:
        tst     ds:[si].PE_historyMatched
        jnz     nextFill
findEmpty:
        ; Capacity invariant: #current rows <= #records, and each retained
        ; record matches exactly one distinct current row.
        cmp     di, offset peekHistory + size PeekHistoryRecord * PEEK_MAX_ENTRIES
        jae     done
        tst     ds:[di].PH_pid
        jz      emptyFound
        add     di, size PeekHistoryRecord
        jmp     findEmpty
emptyFound:
        push    cx,si,di
        mov     cx, 3
        rep     movsw
        add     si, 2                   ; skip PE_attrs
        mov     cx, 4
        rep     movsw
        pop     cx,si,di
        mov     ax, ds:[peekHistoryNowLow]
        mov     ds:[di].PH_firstLow, ax
        mov     ax, ds:[peekHistoryNowHigh]
        mov     ds:[di].PH_firstHigh, ax
        clr     ds:[di].PH_ram
        clr     ds:[di].PH_total
        clr     ds:[di].PH_handles
        mov     ax, ds:[si].PE_memParas
        mov     ds:[di].PH_lowRAM, ax
        call    PeekHistoryMax
        add     di, size PeekHistoryRecord
nextFill:
        add     si, size PeekEntry
        loop    fill
done:
    .leave
    ret
PeekHistoryRefresh endp

; Find a row's retained history. DS:SI = current entry.
; BX = matching record offset or 0. Preserve formatter's ES:DI.
PeekHistoryFind proc near
    uses ax,cx,di
    .enter
        clr     bx
        tst     ds:[peekSnapshotValid]
        jz      done
        mov     di, offset peekHistory
        mov     cx, PEEK_MAX_ENTRIES
find:
        call    PeekHistoryIdentity
        je      found
        add     di, size PeekHistoryRecord
        loop    find
        jmp     done
found:
        mov     bx, di
done:
    .leave
    ret
PeekHistoryFind endp

; Format elapsed observed age for DS:SI row, or unavailable; returns DS:DX.
PeekFormatAge proc near
        PeekTextBegin
        call    PeekHistoryFind
        tst     bx
        jz      unknown
        mov     si, bx
        mov     ax, ds:[peekHistoryNowLow]
        mov     dx, ds:[peekHistoryNowHigh]
        sub     ax, ds:[si].PH_firstLow
        sbb     dx, ds:[si].PH_firstHigh

        ; DX:AX elapsed ticks, divide unsigned doubleword by 60. Divide
        ; the high word first to avoid overflow after 18 minutes of use.
        mov     cx, 60
        mov     bx, ax
        mov     ax, dx
        clr     dx
        div     cx
        xchg    ax, bx
        div     cx
        mov     dx, bx

        ; DX:AX seconds. Even the largest 32-bit tick interval is under
        ; 20,000 hours, so the following word quotient is always safe.
        mov     bx, 3600
        div     bx
        call    PeekAppendWord
        mov     al, 'h'
        stosb
        mov     al, ' '
        stosb
        mov     ax, dx
        clr     dx
        div     cx
        call    PeekAppendWord
        mov     al, 'm'
        stosb
        mov     al, ' '
        stosb
        mov     ax, dx
        call    PeekAppendWord
        mov     al, 's'
        stosb
        jmp     finish
unknown:
        mov     bx, offset PeekHNoAge
        call    PeekAppendText
finish:
        PeekTextEnd
PeekFormatAge endp

PeekCode ends
