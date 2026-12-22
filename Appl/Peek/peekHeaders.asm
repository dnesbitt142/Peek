; Peek - native table and tree headings.
;
; SPDX-License-Identifier: Apache-2.0
;
; Keep native table headings in step with the actual ExtUI view width,
; not the enclosing window (which also includes borders and scrollbars).
; The UI thread owns the native widgets and their private moniker chunks.
;
; Queue the update on a width change so it runs outside the size method
; and uses the latest EUITI_viewWidth even when sizes change rapidly.

PeekCode segment resource

; Handle a native table resize, queue a heading update on width changes,
; and forward the original native resize-message arguments.
PeekTableResize method dynamic PeekHeaderTableClass, MSG_META_CONTENT_VIEW_SIZE_CHANGED
        cmp     cx, ds:[di].EUITI_viewWidth
        je      callSuper
        push    ax,cx,dx,bp
        mov     ax, MSG_PEEK_TABLE_HEADER
        call    PeekQueueHeader
        pop     ax,cx,dx,bp
callSuper:
        mov     di, offset PeekHeaderTableClass
        call    ObjCallSuperNoLock
        ret
PeekTableResize endm

; Handle a native tree resize with the same deferred heading update,
; preserving the native tree superclass resize behavior.
PeekTreeResize method dynamic PeekHeaderTreeClass, MSG_META_CONTENT_VIEW_SIZE_CHANGED
        cmp     cx, ds:[di].EUITI_viewWidth
        je      callSuper
        push    ax,cx,dx,bp
        mov     ax, MSG_PEEK_TREE_HEADER
        call    PeekQueueHeader
        pop     ax,cx,dx,bp
callSuper:
        mov     di, offset PeekHeaderTreeClass
        call    ObjCallSuperNoLock
        ret
PeekTreeResize endm

; Queue the method in AX for the current object (*DS:SI); coalesce
; duplicate resize notifications and preserve the object segment.
PeekQueueHeader proc near
        ; The pending message reads the current width when delivered, so
        ; another copy of the same message to this object is redundant.
        mov     bx, ds:[LMBH_handle]
        mov     di, mask MF_FORCE_QUEUE or mask MF_CHECK_DUPLICATE or mask MF_FIXUP_DS
        call    ObjMessage
        ret
PeekQueueHeader endp

; Run the table heading builder on the UI thread using the latest width.
PeekTableUpdateHeader method dynamic PeekHeaderTableClass, MSG_PEEK_TABLE_HEADER
        cmp     si, offset PeekList
        jne     detail
        call    PeekResizeSortHeaders
        ret
detail:
        call    PeekRebuildHeader
        ret
PeekTableUpdateHeader endm

; Run the tree heading builder on the UI thread using the latest width.
PeekTreeUpdateHeader method dynamic PeekHeaderTreeClass, MSG_PEEK_TREE_HEADER
        call    PeekRebuildHeader
        ret
PeekTreeUpdateHeader endm

; Let the native group lay out its children and determine its height.
; The trigger widths reflect the previous table viewport, so they must
; not become a new minimum width when the window shrinks. Report the
; normal 520-pixel minimum, or the parent's explicitly offered width,
; and let the queued table resize sync buttons to the new viewport.
PeekSortHeaderRecalc method dynamic PeekSortHeaderClass, MSG_VIS_RECALC_SIZE
        push    cx
        mov     di, offset PeekSortHeaderClass
        call    ObjCallSuperNoLock
        pop     ax
        test    ax, mask RSA_CHOOSE_OWN_SIZE
        jnz     naturalWidth
        mov     cx, ax
        cmp     cx, 520
        jae     done
naturalWidth:
        mov     cx, 520
done:
        ret
PeekSortHeaderRecalc endm

; Native clickable main headings, with plain, ascending, and descending
; monikers. The sort-column action data uses this same order.
PeekSortHeaders label word
        word offset PeekSortPID, offset PeekSortPIDPlain, offset PeekSortPIDUp, offset PeekSortPIDDown
        word offset PeekSortName, offset PeekSortNamePlain, offset PeekSortNameUp, offset PeekSortNameDown
        word offset PeekSortStatus, offset PeekSortStatusPlain, offset PeekSortStatusUp, offset PeekSortStatusDown
        word offset PeekSortRAM, offset PeekSortRAMPlain, offset PeekSortRAMUp, offset PeekSortRAMDown
        word offset PeekSortFixed, offset PeekSortFixedPlain, offset PeekSortFixedUp, offset PeekSortFixedDown
        word offset PeekSortHandles, offset PeekSortHandlesPlain, offset PeekSortHandlesUp, offset PeekSortHandlesDown
PeekSortHeadersEnd label word

; Change the native GenTrigger monikers on the UI thread. MSG_GEN_USE_
; VIS_MONIKER switches existing monikers without allocating replacements.
; CX = active column (0..5), DX = direction (0 ascending, 1 descending).
PeekSetSortHeader method dynamic PeekHeaderTableClass, MSG_PEEK_HEADER_SET_SORT
        cmp     si, offset PeekList
        jne     done
        cmp     cx, 6
        jae     done
        cmp     dx, 1
        ja      done
        mov     bp, cx
        clr     ax
        mov     di, offset PeekSortHeaders
next:
        mov     cx, cs:[di+2]             ; plain label
        cmp     ax, bp
        jne     setMoniker
        mov     cx, cs:[di+4]             ; ascending
        tst     dx
        jz      setMoniker
        mov     cx, cs:[di+6]             ; descending
setMoniker:
        mov     si, cs:[di]
        push    ax,di,bp,dx
        mov     bx, ds:[LMBH_handle]
        mov     ax, MSG_GEN_USE_VIS_MONIKER
        mov     dl, VUM_DELAYED_VIA_UI_QUEUE
        mov     di, mask MF_CALL or mask MF_FIXUP_DS
        call    ObjMessage
        pop     ax,di,bp,dx
        inc     ax
        add     di, 8
        cmp     di, offset PeekSortHeadersEnd
        jb      next
done:
        ret
PeekSetSortHeader endm

PeekSortSizeFrame struct
        PSSF_args SetSizeArgs
        PSSF_width word
        PSSF_remaining word
        PSSF_columns word
        PSSF_colOffset word
        PSSF_button word
PeekSortSizeFrame ends

; Size native header triggers as NewDesk's setTitleWidth does: the
; fixed-width hint specifies content width, excluding four border pixels.
; ExtUI's final column receives the remainder of the percentage division.
; DS:DI = native table instance, *DS:SI = PeekList.
PeekResizeSortHeaders proc near
        mov     ax, ds:[di].EUITI_viewWidth
        tst     ax
        jz      done
        sub     sp, size PeekSortSizeFrame
        mov     bp, sp
        mov     ss:[bp].PSSF_width, ax
        mov     ss:[bp].PSSF_remaining, ax
        mov     ax, ds:[di].EUITI_columnDesc
        mov     ss:[bp].PSSF_columns, ax
        clr     ax
        mov     ss:[bp].PSSF_colOffset, ax
        mov     ss:[bp].SSA_height, ax
        mov     ss:[bp].SSA_count, ax
        mov     ss:[bp].SSA_updateMode, VUM_DELAYED_VIA_UI_QUEUE
        mov     ss:[bp].PSSF_button, offset PeekSortHeaders
next:
        mov     bx, ss:[bp].PSSF_columns
        mov     bx, ds:[bx]
        add     bx, ss:[bp].PSSF_colOffset
        mov     ax, ss:[bp].PSSF_remaining
        cmp     word ptr ds:[bx+6], 0
        je      sizeButton
        mov     ax, ds:[bx+2]
        and     ax, not EUITCW_PERCENT
        mul     ss:[bp].PSSF_width
        mov     cx, 100
        div     cx
sizeButton:
        sub     ss:[bp].PSSF_remaining, ax
        sub     ax, 4
        jnc     setWidth
        clr     ax
setWidth:
        mov     ss:[bp].SSA_width, ax
        mov     bx, ss:[bp].PSSF_button
        mov     si, cs:[bx]
        mov     bx, ds:[LMBH_handle]
        mov     ax, MSG_GEN_SET_FIXED_SIZE
        mov     dx, size SetSizeArgs
        mov     di, mask MF_CALL or mask MF_STACK or mask MF_FIXUP_DS
        push    bp
        call    ObjMessage
        pop     bp
        add     ss:[bp].PSSF_colOffset, 4
        add     ss:[bp].PSSF_button, 8
        cmp     ss:[bp].PSSF_button, offset PeekSortHeadersEnd
        jb      next
        add     sp, size PeekSortSizeFrame
done:
        ret
PeekResizeSortHeaders endp

; Each entry names a detail table, its own header and read-only template.
PeekHeaderPairs label word
        word offset PeekGeneralTable, offset PeekInfoGeneralHeader, offset PeekDetailHeading
        word offset PeekMemoryTable, offset PeekInfoMemoryHeader, offset PeekDetailHeading
        word offset PeekThreadList, offset PeekInfoThreadsHeader, offset PeekDetailHeading
        word offset PeekDependencyList, offset PeekInfoDependenciesHeader, offset PeekDetailHeading
        word offset PeekMapList, offset PeekMapHeader, offset PeekMapHeading
        word offset PeekBlockInfoList, offset PeekBlockInfoHeader, offset PeekDetailHeading
PeekHeaderPairsEnd label word

; Single short-lived buffer, shared by all six detail headers. The longest
; template (nine text ops and eight separators) fits comfortably.
PeekHeaderFrame struct
        PHF_params ReplaceVisMonikerFrame
        PHF_target word
        PHF_width word
        PHF_columns word
        PHF_gstring byte 192 dup (?)
PeekHeaderFrame ends

; Copy the corresponding heading template to temporary stack storage,
; update its text and line x coordinates from native percentages, then
; synchronously replace the glyph moniker with its private copy.
; DS:DI = table's Gen instance, *DS:SI = table object.
PeekRebuildHeader proc near
        mov     ax, ds:[di].EUITI_viewWidth
        tst     ax
        LONG jz done
        sub     sp, size PeekHeaderFrame
        mov     bp, sp
        mov     ss:[bp].PHF_width, ax
        mov     bx, ds:[di].EUITI_columnDesc
        mov     bx, ds:[bx]
        mov     ss:[bp].PHF_columns, bx

        mov     bx, offset PeekHeaderPairs
findPair:
        cmp     si, cs:[bx]
        je      found
        add     bx, 6
        cmp     bx, offset PeekHeaderPairsEnd
        jne     findPair
        jmp     finish
found:
        mov     ax, cs:[bx+2]
        mov     ss:[bp].PHF_target, ax
        mov     bx, cs:[bx+4]
        mov     si, ds:[bx]
        ChunkSizePtr ds, si, cx
        ; A graphics moniker starts with VisMoniker and a cached height.
        sub     cx, VM_data + VMGS_gstring
        cmp     cx, 192
        ja      finish
        add     si, VM_data + VMGS_gstring
        mov     ss:[bp].RVMF_length, cx
        segmov  es, ss
        lea     di, ss:[bp].PHF_gstring
        cld
        rep     movsb

        ; UI templates contain one font op, one text op per column, and
        ; a line op for each boundary (except the first and last edges).
        ; ExtUI uses floor(viewWidth * percent / 100) for each width.
        lea     di, ss:[bp].PHF_gstring
        add     di, size OpSetFont
        mov     bx, ss:[bp].PHF_columns
        clr     cx
nextText:
        cmp     word ptr ds:[bx+2], 0
        jz      startLines
        mov     ax, cx
        add     ax, 4
        mov     es:[di].ODT_x1, ax
        mov     ax, es:[di].ODT_len
        add     di, size OpDrawText
        add     di, ax
        call    PeekHeaderColumnWidth
        add     cx, ax
        add     bx, 4
        jmp     nextText
startLines:
        mov     bx, ss:[bp].PHF_columns
        clr     cx
nextLine:
        call    PeekHeaderColumnWidth
        add     cx, ax
        add     bx, 4
        cmp     word ptr ds:[bx+2], 0
        jz      replaceHeader
        mov     es:[di].ODL_x1, cx
        mov     es:[di].ODL_x2, cx
        add     di, size OpDrawLine
        jmp     nextLine
replaceHeader:
        ; The native glyph expands with its parent. Keep the original
        ; natural width/height to avoid a geometry feedback loop when a
        ; GString is replaced, especially when shrinking the window.
        lea     ax, ss:[bp].PHF_gstring
        mov     ss:[bp].RVMF_source.low, ax
        mov     ss:[bp].RVMF_source.high, ss
        mov     ss:[bp].RVMF_sourceType, VMST_FPTR
        mov     ss:[bp].RVMF_dataType, VMDT_GSTRING
        mov     ss:[bp].RVMF_width, 520
        mov     ss:[bp].RVMF_height, 18
        mov     ss:[bp].RVMF_updateMode, VUM_DELAYED_VIA_UI_QUEUE
        mov     si, ss:[bp].PHF_target
        mov     bx, ds:[LMBH_handle]
        mov     ax, MSG_GEN_REPLACE_VIS_MONIKER
        mov     dx, size ReplaceVisMonikerFrame
        mov     di, mask MF_CALL or mask MF_STACK
        call    ObjMessage
finish:
        add     sp, size PeekHeaderFrame
done:
        ret
PeekRebuildHeader endp

; All Peek descriptors use percentage widths. Match ExtUI's integer
; division; any trailing remainder belongs to the final cell only.
; DS:BX = column descriptor, SS:BP = header frame. AX = pixel width.
PeekHeaderColumnWidth proc near
        mov     ax, ds:[bx+2]
        and     ax, not EUITCW_PERCENT
        mul     ss:[bp].PHF_width
        push    bx
        mov     bx, 100
        div     bx
        pop     bx
        ret
PeekHeaderColumnWidth endp

PeekCode ends
