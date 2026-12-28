;
; SPDX-License-Identifier: Apache-2.0
;
; Peek formatting routines. Output storage is in dgroup, and the returned
; pointers are valid only until the next format call. Copy them synchronously.
; Input DS:SI = PeekEntry.
; Output DS:DX = formatted data; other registers preserved.
;
; The main table uses the shipped ExtUITableClass: its own column bounds,
; text clipping, justification, moniker generation and native selection.

include gstring.def
include fontID.def

udata segment

; Native table callback scratch data. The library calls are synchronous;
; these buffers are only borrowed during each call.
PeekDrawList    optr
PeekDrawIndex   word ?
PeekTableBounds Rectangle 9 dup (<>)
PeekDrawPID     char 5 dup (?)
PeekDrawName    word ?
PeekDrawStatus  word ?
PeekDrawRAM     char 10 dup (?) ; "1023+ KB" plus NUL
PeekDrawFixedRAM char 10 dup (?) ; "1023+ KB" plus NUL
PeekDrawHandles char 6 dup (?)  ; unsigned word plus NUL

PeekTextBuffer	byte 96 dup (?)
udata ends

idata segment
PeekKBLabel	byte " KB",0
PeekThreadsLimited byte "  (erste 24 gezeigt)",0
PeekSuffixOpen	byte " (",0

PeekStatusActive byte "Aktiv",0
PeekStatusIdle	byte "Leerlauf",0
PeekStatusLoaded byte "Geladen",0
PeekStatusEnding byte "Wird beendet",0
PeekStateActive	byte "Zuletzt aktiv",0
PeekStateIdle	byte "Zuletzt nicht aktiv",0
PeekStateLoaded	byte "Geladen (keine eigenen Threads)",0
PeekStateEnding byte "Beenden l", 8Ah, "uft",0

; Friendly display names are returned as DS pointers.
PeekNameWrite	byte "GeoWrite",0
PeekNameCalc	byte "GeoCalc",0
PeekNameDraw	byte "GeoDraw",0
PeekNameManager	byte "GeoManager",0
PeekNamePrefs	byte "Einstellungen",0
PeekNameBanner	byte "GeoBanner",0
PeekNameWeb	byte "WebBox",0
PeekNameCalculator byte "Rechner",0
PeekNamePeek	byte "Peek",0

idata ends

PeekCode segment resource

; These lookup-only strings and pointer entries need no fixed dgroup RAM.
; Friendly names for permanent names verified in the upstream geode .gp
; files. Unknown names, including user-added geodes, remain unmodified.
PeekNameTable	word offset PeekKeyWrite, offset PeekNameWrite
		word offset PeekKeyCalc, offset PeekNameCalc
		word offset PeekKeyDraw, offset PeekNameDraw
		word offset PeekKeyManager, offset PeekNameManager
		word offset PeekKeyPrefs, offset PeekNamePrefs
		word offset PeekKeyBanner, offset PeekNameBanner
		word offset PeekKeyWeb, offset PeekNameWeb
		word offset PeekKeyCalculator, offset PeekNameCalculator
		word offset PeekKeyBigCalculator, offset PeekNameCalculator
		word offset PeekKeyPeek, offset PeekNamePeek
		word 0
PeekKeyWrite	byte "write",0
PeekKeyCalc	byte "geocalc",0
PeekKeyDraw	byte "draw",0
PeekKeyManager	byte "manager",0
PeekKeyPrefs	byte "prefmgr",0
PeekKeyBanner	byte "banner",0
PeekKeyWeb	byte "bw97",0
PeekKeyCalculator byte "calc",0
PeekKeyBigCalculator byte "bigcalc",0
PeekKeyPeek	byte "peek",0


;
; Copy DS:BX ASCIIZ into ES:DI, advancing DI, without copying the NUL.
;
PeekAppendText proc near
	uses ax,bx
	.enter
copyNext:
		mov al, ds:[bx]
		tst al
		jz copyDone
		stosb
		inc bx
		jmp copyNext
copyDone:
	.leave
	ret
PeekAppendText endp

;
; Append a word as unsigned decimal, with no leading zeroes.
;
PeekAppendWord proc near
	uses ax,bx,cx,dx
	.enter
		clr cx
		mov bx, 10
decimalDivide:
		clr dx
		div bx
		push dx
		inc cx
		tst ax
		jnz decimalDivide
decimalCopy:
		pop ax
		add al, '0'
		stosb
		loop decimalCopy
	.leave
	ret
PeekAppendWord endp

;
; Append AX as four hexadecimal digits (e.g. a GEOS handle).
;
PeekAppendHex proc near
	uses ax,bx,cx
	.enter
		mov bx, ax
		mov cx, 0404h	; four iterations, rotate four bits
hexNext:
		rol bx, cl
		mov al, bl
		and al, 0fh
		add al, '0'
		cmp al, '9'
		jbe hexDigit
		add al, 'A' - '9' - 1
hexDigit:
		stosb
		dec ch
		jnz hexNext
	.leave
	ret
PeekAppendHex endp

;
; Append AX paragraphs as KB with the unit suffix. ES:DI advances;
; preserve AX/BX/CX so callers can continue using the original count.
;
PeekAppendKB proc near
	uses bx
	.enter
		call PeekAppendKBNumber
		mov bx, offset PeekKBLabel
		call PeekAppendText
	.leave
	ret
PeekAppendKB endp

; Append the KB number only (used where the unit is already in the
; column header), rounding down and marking sub-KB/saturated values.
; AX = paragraphs, ES:DI destination; preserve AX/BX/CX.
PeekAppendKBNumber proc near
	uses ax,cx
	.enter
		tst ax
		jz writeKB
		cmp ax, 64
		jae convertKB
		mov al, '<'
		stosb
		mov ax, 1
		jmp writeKB
convertKB:
		cmp ax, 0ffffh
		jne ordinaryKB
		mov ax, 1023
		call PeekAppendWord
		mov al, '+'
		stosb
		jmp done
ordinaryKB:
		mov cl, 6
		shr ax, cl
writeKB:
		call PeekAppendWord
done:
	.leave
	ret
PeekAppendKBNumber endp

; Shared footer geometry: one native graphics moniker, not eight UI
; objects or a new memory block per field. Fixed right edges leave room
; for the longest RAM value, with the same text size as the main headings.
PeekSummaryPrelude label byte
        GSBeginString
        GSSetFont FID_BERKELEY, 10, 0
        GSDrawText 154, 2, <Belegt>
        GSDrawText 260, 2, <Fest>
        GSDrawText 352, 2, <Frei>
        GSDrawText 472, 2, <Gesamt>
        GSDrawText 4, 16, <Speicher>
        GSDrawText 4, 30, <Handles>
PeekSummaryPreludeEnd label byte
        GSEndString

PeekSummaryFrame struct
        PSF_params ReplaceVisMonikerFrame
        PSF_state word
        PSF_gstring byte 224 dup (?)
PeekSummaryFrame ends

CheckHack <(offset PeekSummaryPreludeEnd-offset PeekSummaryPrelude) + 8*(size OpDrawText+8) + 1 le 224>

; Update only on a new sample. The one temporary GState is released
; before the glyph copies the GString; the footer retains no new handle.
PeekUpdateSummary proc near
        segmov  es, ds
        cld
        mov     di, offset peekSummary
        tst     ds:[peekSummary].PSS_memTotal
        jnz     compare
        ; A failed/unavailable census is not a valid zero reading.
        mov     ax, -1
        mov     cx, size PeekSystemSummary / 2
        rep     stosw
compare:
        mov     si, offset peekSummary
        mov     di, offset peekSummaryShown
        mov     cx, size PeekSystemSummary / 2
        repe    cmpsw
        LONG je unchanged
        mov     si, offset peekSummary
        mov     di, offset peekSummaryShown
        mov     cx, size PeekSystemSummary / 2
        rep     movsw

        sub     sp, size PeekSummaryFrame
        mov     bp, sp
        clr     di
        call    GrCreateState
        mov     ss:[bp].PSF_state, di
        mov     cx, FID_BERKELEY
        mov     dx, 10
        clr     ah
        call    GrSetFont

        ; Copy the constant font, heading and label operations.
        segmov  es, ss
        lea     di, ss:[bp].PSF_gstring
        push    ds
        segmov  ds, cs
        mov     si, offset PeekSummaryPrelude
        mov     cx, offset PeekSummaryPreludeEnd-offset PeekSummaryPrelude
        rep     movsb
        pop     ds

        mov     si, offset peekSummary
        mov     bx, 180
        mov     dx, 16
nextValue:
        ; Write the text operation, then append an exactly sized string.
        mov     es:[di].ODT_opcode, GR_DRAW_TEXT
        mov     es:[di].ODT_x1, bx
        mov     es:[di].ODT_y1, dx
        push    bx,dx,si
        mov     bx, di
        add     di, size OpDrawText
        mov     ax, ds:[si]
        cmp     ax, -1
        jne     formatValue
        mov     al, '-'
        stosb
        jmp     short measure
formatValue:
        cmp     si, offset peekSummary + offset PSS_handleUsed
        jae     handles
        call    PeekAppendKB
        jmp     short measure
handles:
        call    PeekAppendWord
measure:
        mov     cx, di
        sub     cx, bx
        sub     cx, size OpDrawText
        mov     es:[bx].ODT_len, cx
        ; Align the actual rendered text width at the fixed right edge.
        push    ds,di
        mov     si, bx
        add     si, size OpDrawText
        segmov  ds, es
        mov     di, ss:[bp].PSF_state
        call    GrTextWidth
        pop     ds,di
        sub     es:[bx].ODT_x1, dx
        pop     bx,dx,si
        add     si, size word
        cmp     si, offset peekSummary+size PeekSystemSummary
        je      complete
        add     bx, 110
        cmp     si, offset peekSummary+offset PSS_handleUsed
        jne     nextValue
        mov     bx, 180
        mov     dx, 30
        jmp     nextValue
complete:
        mov     al, GR_END_GSTRING
        stosb
        lea     ax, ss:[bp].PSF_gstring
        sub     di, ax
        mov     ss:[bp].RVMF_length, di
        mov     ss:[bp].RVMF_source.low, ax
        mov     ss:[bp].RVMF_source.high, ss
        mov     ss:[bp].RVMF_sourceType, VMST_FPTR
        mov     ss:[bp].RVMF_dataType, VMDT_GSTRING
        mov     ss:[bp].RVMF_width, 520
        mov     ss:[bp].RVMF_height, 46
        mov     ss:[bp].RVMF_updateMode, VUM_NOW
        mov     di, ss:[bp].PSF_state
        call    GrDestroyState
        GetResourceHandleNS PeekSummaryGlyph, bx
        mov     si, offset PeekSummaryGlyph
        mov     ax, MSG_GEN_REPLACE_VIS_MONIKER
        mov     dx, size ReplaceVisMonikerFrame
        mov     di, mask MF_CALL or mask MF_STACK
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size PeekSummaryFrame
unchanged:
        ret
PeekUpdateSummary endp

;
; Return BX = friendly name (or pointer to the permanent name if unknown).
; Compare ASCIIZ names case-insensitively. DS:SI remains the entry.
;
PeekLookupName proc near
	uses ax,si,bp
	.enter
		mov bx, offset PeekNameTable
nameNext:
		mov bp, cs:[bx]
		tst bp
		jz nameRaw
		push bx,si
		mov bx, bp
		add si, offset PE_name
nameCompare:
		mov al, ds:[si]
		cmp al, 'A'
		jb nameCheck
		cmp al, 'Z'
		ja nameCheck
		or al, 20h
nameCheck:
		cmp al, cs:[bx]
		jne nameNoMatch
		tst al
		jz nameFound
		inc bx
		inc si
		jmp nameCompare
nameNoMatch:
		pop bx,si
		add bx, 4
		jmp nameNext
nameFound:
		pop bx,si
		mov bx, cs:[bx+2]
		jmp nameDone
nameRaw:
		lea bx, ds:[si].PE_name
nameDone:
	.leave
	ret
PeekLookupName endp

;
; Return BX = appropriate short status for the observed CPU score, not a
; claim about the thread's instantaneous scheduling state.
;
PeekLookupStatus proc near
		mov bx, offset PeekStatusEnding
		call PeekIsPending
		jc statusDone
		mov bx, offset PeekStatusLoaded
		tst ds:[si].PE_threads
		jz statusDone
		mov bx, offset PeekStatusIdle
		tst ds:[si].PE_usage
		jz statusDone
		mov bx, offset PeekStatusActive
statusDone:
	ret
PeekLookupStatus endp

;
; Native inherited list query: CX:DX = ExtUITable object; BP = row index.
; The library computes field bounds from its columns; the app supplies
; the six strings and calls the standard field-text rendering method.
;
PeekDrawTableRow proc near
        mov     ds:[PeekDrawList].handle, cx
        mov     ds:[PeekDrawList].chunk, dx
        mov     ds:[PeekDrawIndex], bp
        call    PeekFindRow
        jc      unavailable

        segmov  es, ds
        cld
        mov     di, offset PeekDrawPID
        mov     ax, ds:[si].PE_pid
        call    PeekAppendHex
        clr     al
        stosb
        call    PeekLookupName
        mov     ds:[PeekDrawName], bx
        call    PeekLookupStatus
        mov     ds:[PeekDrawStatus], bx

        ; Format from this snapshot entry before object dispatch changes SI.
        segmov  es, ds
        cld
        mov     di, offset PeekDrawRAM
        mov     ax, ds:[si].PE_memParas
        call    PeekAppendKB
        clr     al
        stosb
        mov     di, offset PeekDrawFixedRAM
        mov     ax, ds:[si].PE_fixedParas
        call    PeekAppendKB
        clr     al
        stosb
        mov     di, offset PeekDrawHandles
        mov     ax, ds:[si].PE_handles
        call    PeekAppendWord
        clr     al
        stosb

        ; Ask the native table for the current six field rectangles.
        mov     ax, 6
        call    PeekGetFieldBounds
        cmp     ds:[bx].R_right, 8
        ja      haveWidths
        ; The first layout pass may not yet have a real view width.
        mov     si, offset PeekMainInitialBounds
        mov     cx, 6
        call    PeekFallbackFieldBounds
        mov     bx, offset PeekTableBounds
haveWidths:
        mov     cx, 6
        call    PeekPadFields

        ; ExtUI accepts one cell at a time, final=TRUE on the last cell.
        mov     bx, offset PeekDrawPID
        mov     cx, offset PeekTableBounds
        clr     dx
        clr     ax
        call    PeekDrawTableField
        mov     bx, ds:[PeekDrawName]
        mov     cx, offset PeekTableBounds + size Rectangle
        mov     dx, 1
        clr     ax
        call    PeekDrawTableField
        mov     bx, ds:[PeekDrawStatus]
        mov     cx, offset PeekTableBounds + 2*size Rectangle
        mov     dx, 2
        clr     ax
        call    PeekDrawTableField
        mov     bx, offset PeekDrawRAM
        mov     cx, offset PeekTableBounds + 3*size Rectangle
        mov     dx, 3
        clr     ax
        call    PeekDrawTableField
        mov     bx, offset PeekDrawFixedRAM
        mov     cx, offset PeekTableBounds + 4*size Rectangle
        mov     dx, 4
        clr     ax
        call    PeekDrawTableField
        mov     bx, offset PeekDrawHandles
        mov     cx, offset PeekTableBounds + 5*size Rectangle
        mov     dx, 5
        mov     ax, -1
        call    PeekDrawTableField
unavailable:
        ret
PeekDrawTableRow endp

; Native baseline column boundaries, only for early layout.
PeekMainInitialBounds word 0,52,187,254,337,435,520

; Query current ExtUI field rectangles in the shared scratch buffer.
; AX = column count; DS = dgroup; returns BX = PeekTableBounds.
; The library truncates the optr-typed item parameter to a row index.
; The same synchronous message and clobbers apply to all callers.
PeekGetFieldBounds proc near
        sub     sp, size ExtUITableBoundsParams
        mov     bp, sp
        mov     ss:[bp].EUTBP_count, ax
        mov     ax, ds:[PeekDrawIndex]
        mov     ss:[bp].EUTBP_item.low, ax
        clr     ss:[bp].EUTBP_item.high
        clr     ss:[bp].EUTBP_column
        mov     ss:[bp].EUTBP_bounds.offset, offset PeekTableBounds
        mov     ss:[bp].EUTBP_bounds.segment, ds
        mov     bx, ds:[PeekDrawList].handle
        mov     si, ds:[PeekDrawList].chunk
        mov     ax, MSG_EXTUI_TABLE_GET_FIELD_BOUNDS
        mov     dx, size ExtUITableBoundsParams
        mov     di, mask MF_CALL or mask MF_STACK
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size ExtUITableBoundsParams
        mov     bx, offset PeekTableBounds
        ret
PeekGetFieldBounds endp

; Use baseline column boundary words while the view has no usable width.
; CS:SI = N+1 boundary words, DS:BX = N rectangles, CX = N (>0).
; Advances SI/BX, clobbers AX/CX, leaves row heights for PeekPadFields.
PeekFallbackFieldBounds proc near
fallback:
        mov     ax, cs:[si]
        mov     ds:[bx].R_left, ax
        mov     ax, cs:[si+2]
        mov     ds:[bx].R_right, ax
        add     si, 2
        add     bx, size Rectangle
        loop    fallback
        ret
PeekFallbackFieldBounds endp

; Pad each native field for readable text: leave a four-pixel gap on the
; left and use the full native row height, including font descenders.
; DS:BX = first rectangle; CX = count (>0). Clobbers AX/BX/CX.
PeekPadFields proc near
pad:
        add     ds:[bx].R_left, 4
        mov     ax, ds:[bx].R_bottom
        sub     ax, ds:[bx].R_top
        add     ax, 2
        cmp     ax, 8
        jge     hasHeight
        mov     ax, 14
hasHeight:
        clr     ds:[bx].R_top
        mov     ds:[bx].R_bottom, ax
        add     bx, size Rectangle
        loop    pad
        ret
PeekPadFields endp

; DS:BX = NUL-terminated text; DS:CX = Rectangle; DX = column;
; AX = final Boolean. All data is copied/consumed synchronously.
PeekDrawTableField proc near
        sub     sp, size ExtUITableDrawTextParams
        mov     bp, sp
        mov     ss:[bp].EUTDTP_text.offset, bx
        mov     ss:[bp].EUTDTP_text.segment, ds
        mov     ss:[bp].EUTDTP_bounds.offset, cx
        mov     ss:[bp].EUTDTP_bounds.segment, ds
        mov     ss:[bp].EUTDTP_column, dx
        mov     ss:[bp].EUTDTP_final, ax
        mov     ax, ds:[PeekDrawIndex]
        mov     ss:[bp].EUTDTP_item, ax
        mov     bx, ds:[PeekDrawList].handle
        mov     si, ds:[PeekDrawList].chunk
        mov     ss:[bp].EUTDTP_list.handle, bx
        mov     ss:[bp].EUTDTP_list.chunk, si
        mov     ss:[bp].EUTDTP_attrs, EUITCA_LEFT_JUSTIFIED
        mov     ax, MSG_EXTUI_TABLE_DRAW_FIELD_TEXT
        mov     dx, size ExtUITableDrawTextParams
        mov     di, mask MF_CALL or mask MF_STACK
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size ExtUITableDrawTextParams
        ret
PeekDrawTableField endp

; All plain-text builders initialise ES:DI to the same buffer, append a
; terminating NUL, and return the pointer. Share the setup and tail epilogue
; within PeekCode to avoid duplicating instructions in each formatter.
PeekTextBegin macro
		push ax,bx,cx,si,di,es
		call PeekTextInit
endm

PeekTextEnd macro
		jmp PeekTextFinish
endm

; Prepare the borrowed text buffer, returning ES:DI at its beginning.
PeekTextInit proc near
		segmov es, ds
		cld
		mov di, offset PeekTextBuffer
		ret
PeekTextInit endp

; Tail-jumped from PeekTextEnd: restore PeekTextBegin's exact saved registers
; and return directly to the formatter's caller.
PeekTextFinish proc near
		clr al
		stosb
		mov dx, offset PeekTextBuffer
		pop ax,bx,cx,si,di,es
		ret
PeekTextFinish endp

; Build the selected geode ID in hexadecimal with handle suffix.
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatPID proc near
		PeekTextBegin
		mov ax, ds:[si].PE_pid
		call PeekBlockAppendHex
		PeekTextEnd
PeekFormatPID endp

; Build a friendly display name, adding the permanent name if different.
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatName proc near
		PeekTextBegin
		call PeekLookupName
		call PeekAppendText
		lea ax, ds:[si].PE_name
		cmp ax, bx
		je nameOnly
		mov bx, offset PeekSuffixOpen
		call PeekAppendText
		lea bx, ds:[si].PE_name
		call PeekAppendText
		mov al, ')'
		stosb
nameOnly:
		PeekTextEnd
PeekFormatName endp

; Build the descriptive status from the sampled activity and pending route.
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatState proc near
		PeekTextBegin
		mov bx, offset PeekStateEnding
		call PeekIsPending
		jc writeState
		mov bx, offset PeekStateLoaded
		tst ds:[si].PE_threads
		jz writeState
		mov bx, offset PeekStateIdle
		tst ds:[si].PE_usage
		jz writeState
		mov bx, offset PeekStateActive
writeState:
		call PeekAppendText
		PeekTextEnd
PeekFormatState endp

; Build the count of open file handles (not a byte or disk-space count).
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatDisk proc near
		PeekTextBegin
		mov ax, ds:[si].PE_files
		call PeekAppendWord
		PeekTextEnd
PeekFormatDisk endp

; Build the observed CPU score, not an instantaneous percentage.
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatCPU proc near
		PeekTextBegin
		mov ax, ds:[si].PE_usage
		call PeekAppendWord
		PeekTextEnd
PeekFormatCPU endp

; Build owned thread count and disclose the cap on detailed thread rows.
; DS:SI = PeekEntry; returns borrowed ASCIIZ in DS:DX.
PeekFormatThreads proc near
		PeekTextBegin
		mov ax, ds:[si].PE_threads
		call PeekAppendWord
		cmp ax, PEEK_MAX_THREADS
		jbe allThreadsShown
		mov bx, offset PeekThreadsLimited
		call PeekAppendText
allThreadsShown:
		PeekTextEnd
PeekFormatThreads endp

PeekCode ends
