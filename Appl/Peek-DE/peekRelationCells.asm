;
; SPDX-License-Identifier: Apache-2.0
;
; Cell formatters for the native Threads and Dependencies tables.
; DS:SI = selected PeekEntry (0 when unavailable), BP = row, CX = column.
; Return DS:DX = ASCIIZ; all other registers preserved. Borrow the same
; formatting buffer as the other details; no per-row allocations.

PEEK_DEP_SUMMARY_ROWS = 3

idata segment
PeekRCParent       byte 86h, "bergeordnete Geode",0
PeekRCRefs         byte "Geode-Verweise",0
PeekRCImports      byte "Bibliotheksimporte",0
PeekRCUnknown      byte "Unbekannte Geode",0
idata ends

PeekCode segment resource

; Format one bounded thread row (BP, field CX), or unavailable. Return DS:DX.
PeekFormatThreadCell proc near
        PeekTextBegin
        tst     si
        LONG jz unavailable
        tst     ds:[peekDetailsValid]
        LONG jz unavailable
        cmp     bp, PEEK_MAX_THREADS
        LONG jae unavailable
        cmp     bp, ds:[peekThreadCount]
        LONG jae unavailable
        cmp     cx, 6
        jae     unavailable
        mov     ax, size PeekThread
        mul     bp
        mov     si, offset peekThreads
        add     si, ax
        tst     cx
        jz      handleCell
        cmp     cx, 1
        je      priority
        cmp     cx, 2
        je      score
        cmp     cx, 3
        je      queue
        cmp     cx, 4
        je      pending
        mov     bx, offset PeekDTIdle
        tst     ds:[si].PT_usage
        jz      writeText
        mov     bx, offset PeekDTActive
        jmp     writeText

handleCell:
        mov     ax, ds:[si].PT_handle
writeHex:
        call    PeekAppendHex
        mov     al, 'h'
        stosb
        jmp     done

priority:
        clr     ah
        mov     al, ds:[si].PT_curPriority
        call    PeekAppendWord
        mov     al, '/'
        stosb
        clr     ah
        mov     al, ds:[si].PT_priority
        jmp     number

score:
        clr     ah
        mov     al, ds:[si].PT_usage
        jmp     number

queue:
        mov     ax, ds:[si].PT_queue
        tst     ax
        jnz     writeHex
        mov     al, '-'
        jmp     character

pending:
        mov     ax, ds:[si].PT_pending
        cmp     ax, PEEK_PENDING_UNKNOWN
        jne     number
        mov     al, '?'
character:
        stosb
        jmp     done

number:
        call    PeekAppendWord
        jmp     done

unavailable:
        mov     bx, offset PeekDTUnavailable
writeText:
        call    PeekAppendText
done:
        PeekTextEnd
PeekFormatThreadCell endp

; Format a dependency summary or bounded import; resolve names from the snapshot.
PeekFormatDependencyCell proc near
        PeekTextBegin
        cmp     cx, 2
        LONG jae unavailable
        cmp     bp, PEEK_DEP_SUMMARY_ROWS
        jae     library
        tst     cx
        jnz     summaryValue

        ; Summary labels survive a vanished selection.
        mov     bx, offset PeekRCParent
        tst     bp
        je      writeText
        mov     bx, offset PeekRCRefs
        cmp     bp, 1
        je      writeText
        mov     bx, offset PeekRCImports
        jmp     writeText

summaryValue:
        tst     si
        jz      unavailable
        tst     ds:[peekDetailsValid]
        jz      unavailable
        tst     bp
        jnz     notParent
        mov     ax, ds:[peekDetail].PD_parent
        tst     ax
        jnz     namedParent
        mov     bx, offset PeekDTNone
        jmp     writeText
namedParent:
        call    PeekDTAppendNamedHandle
        jmp     done
notParent:
        cmp     bp, 1
        jne     imports
        mov     ax, ds:[peekDetail].PD_refs
        jmp     number
imports:
        mov     ax, ds:[peekDetail].PD_imports
        call    PeekAppendWord
        cmp     ax, ds:[peekDepCount]
        jbe     done
        mov     bx, offset PeekDTFirst
        call    PeekAppendText
        mov     ax, ds:[peekDepCount]
        call    PeekAppendWord
        mov     bx, offset PeekDTShown
        jmp     writeText

library:
        tst     si
        jz      unavailable
        tst     ds:[peekDetailsValid]
        jz      unavailable
        mov     bx, bp
        sub     bx, PEEK_DEP_SUMMARY_ROWS
        cmp     bx, PEEK_MAX_DEPS
        jae     unavailable
        cmp     bx, ds:[peekDepCount]
        jae     unavailable
        shl     bx, 1
        mov     ax, ds:[peekDeps][bx]
        tst     ax
        jz      unavailable
        tst     cx
        jnz     libraryName
        call    PeekAppendHex
        mov     al, 'h'
        stosb
        jmp     done

libraryName:
        ; Only resolve a handle already captured by the bounded census.
        mov     bx, offset PeekRCUnknown
        mov     cx, ds:[peekEntryCount]
        jcxz    writeText
        cmp     cx, PEEK_MAX_ENTRIES
        ja      writeText
        mov     si, offset peekEntries
findName:
        cmp     ax, ds:[si].PE_pid
        je      nameFound
        add     si, size PeekEntry
        loop    findName
        jmp     writeText
nameFound:
        call    PeekLookupName
        jmp     writeText

number:
        call    PeekAppendWord
        jmp     done
unavailable:
        mov     bx, offset PeekDTUnavailable
writeText:
        call    PeekAppendText
done:
        PeekTextEnd
PeekFormatDependencyCell endp

PeekCode ends
