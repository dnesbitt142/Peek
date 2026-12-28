;
; SPDX-License-Identifier: Apache-2.0
;
; Text builders for the four native More Information pages. Each borrows
; the same 96-byte buffer as peekFormat.asm. No allocations. DS is dgroup.
; Input DS:SI = PeekEntry for the title and type formatters.
; Return DS:DX text, all other registers preserved.
;
; Only call detail builders while peekDetailsValid is set. The process
; checks the selected geode identity and clears the labels otherwise.

idata segment
PeekDTTitle       byte "Weitere Informationen - ",0
PeekDTApp         byte "Anwendung",0
PeekDTSystem      byte "System",0
PeekDTDriver      byte "Treiber",0
PeekDTLibrary     byte "Bibliothek",0
PeekDTProcess     byte "Prozess",0
PeekDTOther       byte "Sonstige Geode",0
PeekDTLimited     byte " (teilweise)",0
PeekDTNone        byte "Keine",0
PeekDTFirst       byte " (erste ",0
PeekDTShown       byte " gezeigt)",0
PeekDTUnavailable byte "Nicht verf", 9Fh, "gbar",0
PeekDTActive      byte "Zuletzt CPU-aktiv",0
PeekDTIdle        byte "Zuletzt keine CPU-Aktivit", 8Ah, "t",0
idata ends

PeekCode segment resource

; Helpers local to these formatters, only the named source values change.
PeekDTText macro name
        mov     bx, offset name
        call    PeekAppendText
endm

PeekDTWord macro value
        mov     ax, value
        call    PeekAppendWord
endm

PeekDTKB macro value
        mov     ax, value
        call    PeekAppendKB
endm

PeekDTChar macro value
        mov     al, value
        stosb
endm

; Build the More Information title from the selected row name. Return DS:DX.
PeekFormatInfoTitle proc near
        PeekTextBegin
        PeekDTText PeekDTTitle
        call    PeekLookupName
        call    PeekAppendText
        PeekTextEnd
PeekFormatInfoTitle endp

; Append a type flag if set; use CX as count of flags already shown.
PeekDTTypeFlag macro flag, string
local nextFlag, firstFlag
        test    ds:[peekDetail].PD_type, mask flag
        jz      nextFlag
        tst     cx
        jz      firstFlag
        PeekDTChar '/'
firstFlag:
        PeekDTText string
        inc     cx
nextFlag:
endm

; Build a slash-separated list of selected geode attribute types. Return DS:DX.
PeekFormatType proc near
        PeekTextBegin
        clr     cx
        PeekDTTypeFlag GA_APPLICATION, PeekDTApp
        PeekDTTypeFlag GA_SYSTEM, PeekDTSystem
        PeekDTTypeFlag GA_DRIVER, PeekDTDriver
        PeekDTTypeFlag GA_LIBRARY, PeekDTLibrary
        PeekDTTypeFlag GA_PROCESS, PeekDTProcess
        tst     cx
        jnz     haveType
        PeekDTText PeekDTOther
haveType:
        PeekTextEnd
PeekFormatType endp

; Append a geode handle plus its friendly name (if captured in the
; bounded snapshot). No foreign pointer or additional geode lock.
; AX = handle; clobbers AX, BX, CX, SI.
PeekDTAppendNamedHandle proc near
        call    PeekAppendHex
        push    ax
        PeekDTChar 'h'
        pop     ax
        mov     cx, ds:[peekEntryCount]
        mov     si, offset peekEntries
        jcxz   noNamedHandle
namedNext:
        cmp     ax, ds:[si].PE_pid
        je      namedFound
        add     si, size PeekEntry
        loop    namedNext
noNamedHandle:
        ret
namedFound:
        PeekDTText PeekSuffixOpen
        call    PeekLookupName
        call    PeekAppendText
        PeekDTChar ')'
        ret
PeekDTAppendNamedHandle endp

PeekCode ends
