; Peek - selectable column sorting in the main list.
;
; SPDX-License-Identifier: Apache-2.0
;
; The process thread owns the selected sort column and a bounded vector
; of census offsets. Native ArrayQuickSort orders only these offsets,
; leaving the census, owner hash and history unchanged.

include chunkarr.def

udata segment
peekSortColumn      byte ?      ; PID, Name, Status, RAM, Fixed RAM, Handles
peekSortDescending  byte ?
peekRowOrder        word PEEK_MAX_ENTRIES dup (?)
udata ends

PeekCode segment resource

; Offsets of the four numeric columns. Text columns use the same
; display-name and status helpers as PeekDrawTableRow.
PeekSortFields word offset PE_pid, 0, 0
               word offset PE_memParas, offset PE_fixedParas, offset PE_handles

;
; Collect offsets of rows in the active tab, then sort in place using
; the kernel's median-of-three quicksort (bounded logarithmic stack).
; No new handles or sorting of PeekEntry data.
;
PeekBuildVisibleRows proc near
params local QuickSortParameters
        .enter
        clr     ds:[peekShownCount]
        mov     si, offset peekEntries
        mov     bx, offset peekRowOrder
        mov     cx, ds:[peekEntryCount]
        jcxz    sortRows
collect:
        call    PeekRowMatches
        jne     next
        mov     ds:[bx], si
        add     bx, 2
        inc     ds:[peekShownCount]
next:
        add     si, size PeekEntry
        loop    collect
sortRows:
        mov     cx, ds:[peekShownCount]
        cmp     cx, 1
        jbe     done
        mov     params.QSP_compareCallback.segment, SEGMENT_CS
        mov     params.QSP_compareCallback.offset, offset PeekCompareRows
        clr     params.QSP_lockCallback.segment
        clr     params.QSP_unlockCallback.segment
        mov     params.QSP_insertLimit, DEFAULT_INSERTION_SORT_LIMIT
        mov     params.QSP_medianLimit, DEFAULT_MEDIAN_LIMIT
        mov     si, offset peekRowOrder
        mov     ax, size word
        clr     bx
        call    ArrayQuickSort
done:
        .leave
        ret
PeekBuildVisibleRows endp

;
; ArrayQuickSort callback: DS:SI and ES:DI point to the same dgroup
; vector. Compare unsigned numeric values or actual display strings.
; Only the primary key reverses; equal values always use ascending PID
; so ties do not jitter as the census changes between timer samples.
;
PeekCompareRows proc far
        mov     si, ds:[si]
        mov     di, es:[di]
        push    si, di
        tst     ds:[peekSortDescending]
        jz      forward
        xchg    si, di
forward:
        mov     bl, ds:[peekSortColumn]
        cmp     bl, 1
        je      names
        cmp     bl, 2
        je      status
        clr     bh
        shl     bx, 1
        mov     bx, cs:[PeekSortFields][bx]
        mov     ax, ds:[bx][si]
        mov     dx, ds:[bx][di]
        jmp     short unsignedCompare
names:
        call    PeekLookupName
        push    bx
        mov     si, di
        call    PeekLookupName
        jmp     short compareText
status:
        call    PeekLookupStatus
        push    bx
        mov     si, di
        call    PeekLookupStatus
compareText:
        mov     di, bx
        pop     si
        clr     cx              ; NUL-terminated strings, GEOS locale
        call    LocalCmpStringsNoCase
        je      primaryDone
        ; The locale comparator uses unsigned lexicographic flags.
        ; Normalize nonzero results for ArrayQuickSort's signed test.
        sbb     ax, ax
        or      ax, 1
        jmp     short primaryDone
unsignedCompare:
        ; ArrayQuickSort consumes signed comparison flags. XOR changes
        ; the representation, not the ordering of the unsigned words.
        xor     ax, 8000h
        xor     dx, 8000h
        cmp     ax, dx
primaryDone:
        pop     si, di
        jne     done
        mov     ax, ds:[si].PE_pid
        mov     dx, ds:[di].PE_pid
        xor     ax, 8000h
        xor     dx, 8000h
        cmp     ax, dx
done:
        ret
PeekCompareRows endp

;
; A heading click selects a primary key or reverses the current one.
; Keep the selected identity, but show the start of the new order.
; Timer-driven refreshes still retain the leading identity independently.
;
PeekSortColumnMethod method PeekProcessClass, MSG_PEEK_SORT_COLUMN
        cmp     cx, 5
        ja      done
        tst     ds:[peekClosing]
        jnz     done
        tst     ds:[pkInfoOpen]
        jnz     done
        push    cx
        call    PeekCaptureListState
        pop     cx
        clr     ds:[pkTopPID]
        clr     ds:[peekWantedTop]
        cmp     cl, ds:[peekSortColumn]
        je      reverseOrder
        mov     ds:[peekSortColumn], cl
        clr     ds:[peekSortDescending]
        jmp     short sorted
reverseOrder:
        xor     ds:[peekSortDescending], 1
sorted:
        call    PeekRefreshList
        clr     cx
        clr     dx
        mov     cl, ds:[peekSortColumn]
        mov     dl, ds:[peekSortDescending]
        mov     ax, MSG_PEEK_HEADER_SET_SORT
        PeekUI  PeekList
done:
        ret
PeekSortColumnMethod endm

PeekCode ends
