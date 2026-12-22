;
; SPDX-License-Identifier: Apache-2.0
;
; Stable selection shared by the native table and the graph. All object
; messages are sent outside the heap lock. Only the inspected block gets
; an additional metadata record; no per-row UI state or sample history.

PeekCode segment resource

; Find current visible ID. AX preserved, CX=index, DS:SI=row, CF absent.
PeekBlockFindID proc near
    uses bx
    .enter
        tst     ax
        jz      absent
        mov     bx, ds:[peekMapCount]
        clr     cx
        mov     si, offset peekMapRows
next:
        cmp     cx, bx
        jae     absent
        cmp     ax, ds:[si].PM_handle
        je      done          ; equal comparison cleared carry
        add     si, size PeekMapEntry
        inc     cx
        jmp     short next
absent:
        stc
done:
    .leave
    ret
PeekBlockFindID endp

; Resolve the stored identity, not a stale row or clicked coordinate.
PeekBlockGetSelected proc near
        tst     ds:[pkInfoOpen]
        jz      absent
        cmp     ds:[pkInfoTab], 4
        jne     absent
        tst     ds:[peekDetailsValid]
        jz      absent
        tst     ds:[peekBlockGone]
        jnz     absent
        mov     ax, ds:[peekBlockSelID]
        call    PeekBlockFindID
        jc      absent
        mov     ax, ds:[si].PM_owner
        cmp     ax, ds:[peekBlockSelOwner]
        jne     absent
        mov     ax, ds:[si].PM_size
        cmp     ax, ds:[peekBlockSelSize]
        jne     absent
        ret                   ; equal comparison cleared carry
absent:
        stc
        ret
PeekBlockGetSelected endp

; Cache the trigger's state, avoiding geometry work on ordinary refresh.
PeekUpdateBlockButton proc near
    uses ax,bx,cx,dx,si,di,bp
    .enter
        clr     al
        tst     ds:[peekBlockInfoOpen]
        jnz     compare
        call    PeekBlockGetSelected
        mov     al, 0
        jc      compare
        inc     al
compare:
        cmp     al, ds:[peekBlockButtonEnabled]
        je      done
        mov     ds:[peekBlockButtonEnabled], al
        tst     al
        mov     ax, MSG_GEN_SET_NOT_ENABLED
        jz      send
        mov     ax, MSG_GEN_SET_ENABLED
send:
        mov     dl, VUM_NOW
        PeekUI  PeekBlockMoreInfo
done:
    .leave
    ret
PeekUpdateBlockButton endp

; Drop stale identity and inspector history; redraw only if a tile was selected.
PeekBlockResetSelection proc near
        push    ax
        mov     ax, ds:[peekBlockSelID]
        clr     ds:[peekBlockSelID]
        clr     ds:[peekBlockSelOwner]
        clr     ds:[peekBlockSelSize]
        clr     ds:[peekBlockGone]
        call    PeekBlockReset
        call    PeekUpdateBlockButton
        tst     ax
        jz      done
        call    PeekGraphForceRedraw
done:
        pop     ax
        ret
PeekBlockResetSelection endp

; AX=ID (0 clears), preserve all regs; CF clear only for a valid tile.
PeekBlockSelectByID proc near
    uses ax,bx,cx,dx,si,di,bp
    .enter
        tst     ds:[peekBlockInfoOpen]
        jnz     invalid
        tst     ds:[pkInfoOpen]
        jz      clearSelection
        cmp     ds:[pkInfoTab], 4
        jne     clearSelection
        tst     ds:[peekDetailsValid]
        jz      clearSelection
        call    PeekBlockFindID
        jc      clearSelection
        mov     bx, ds:[si].PM_owner
        mov     dx, ds:[si].PM_size
        cmp     ax, ds:[peekBlockSelID]
        jne     changed
        cmp     bx, ds:[peekBlockSelOwner]
        jne     changed
        cmp     dx, ds:[peekBlockSelSize]
        jne     changed
        tst     ds:[peekBlockGone]
        jz      selected
changed:
        mov     ds:[peekBlockSelID], ax
        mov     ds:[peekBlockSelOwner], bx
        mov     ds:[peekBlockSelSize], dx
        clr     ds:[peekBlockGone]
        call    PeekBlockReset
        call    PeekUpdateBlockButton
        call    PeekGraphForceRedraw
selected:
        clc
        jmp     short done
clearSelection:
        call    PeekBlockResetSelection
invalid:
        stc
done:
    .leave
    ret
PeekBlockSelectByID endp

; AX=ID, CX=native selected index, DS:SI=row, CF absent.
PeekBlockCurrentTableID proc near
        mov     ax, MSG_GEN_ITEM_GROUP_GET_SELECTION
        PeekUI  PeekMapList
        cmp     ax, ds:[peekMapCount]
        jae     absent
        mov     cx, ax
        mov     bx, size PeekMapEntry
        mul     bx
        mov     si, ax
        add     si, offset peekMapRows
        mov     ax, ds:[si].PM_handle
        clc
        ret
absent:
        clr     ax
        stc
        ret
PeekBlockCurrentTableID endp

; Capture the table selection before the snapshot is replaced. Preserve all registers.
PeekBlockCaptureTableSelection proc near
    uses ax,bx,cx,dx,si,di,bp
    .enter
        cmp     ds:[pkInfoTab], 4
        jne     done
        tst     ds:[peekMapMode]
        jnz     done
        tst     ds:[peekBlockInfoOpen]
        jnz     done
        call    PeekBlockCurrentTableID
        call    PeekBlockSelectByID
done:
    .leave
    ret
PeekBlockCaptureTableSelection endp

; Missing/reassigned handles never silently reattach while inspector is
; open. Keep its title/ID, invalidate all other measurements.
PeekBlockInvalidate proc near
        tst     ds:[peekBlockInfoOpen]
        jz      clearSelection
        mov     ds:[peekBlockGone], 1
        call    PeekBlockReset
        call    PeekUpdateBlockButton
        call    PeekGraphForceRedraw
        ret
clearSelection:
        jmp     PeekBlockResetSelection
PeekBlockInvalidate endp

; Called on a completed snapshot before replacing native rows.
; Size can legitimately change in place; ID and raw owner are mandatory.
PeekBlockReconcile proc near
    uses ax,cx,si
    .enter
        tst     ds:[peekBlockGone]
        jnz     done
        mov     ax, ds:[peekBlockSelID]
        tst     ax
        jz      done
        call    PeekBlockFindID
        jc      gone
        mov     ax, ds:[si].PM_owner
        cmp     ax, ds:[peekBlockSelOwner]
        jne     gone
        tst     ds:[peekBlockInfoOpen]
        jz      sizeChanged
        tst     ds:[peekBlockValid]
        jz      gone
sizeChanged:
        mov     ax, ds:[si].PM_size
        mov     ds:[peekBlockSelSize], ax
        jmp     short done
gone:
        call    PeekBlockInvalidate
done:
    .leave
    ret
PeekBlockReconcile endp

; Restore selection by identity after a census; then caller restores top.
PeekBlockSyncTableSelection proc near
        call    PeekBlockGetSelected
        jnc     desired
        mov     cx, GIGS_NONE
desired:
        push    cx
        mov     ax, MSG_GEN_ITEM_GROUP_GET_SELECTION
        PeekUI  PeekMapList
        pop     cx
        cmp     ax, cx
        je      done
        clr     dx
        cmp     cx, GIGS_NONE
        mov     ax, MSG_GEN_ITEM_GROUP_SET_NONE_SELECTED
        je      send
        mov     ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
send:
        PeekUI  PeekMapList
done:
        ret
PeekBlockSyncTableSelection endp

; Native table selection notification; synchronize the inspected handle identity.
PeekSelectBlock method PeekProcessClass, MSG_PEEK_SELECT_BLOCK
        call    PeekBlockCaptureTableSelection
        ret
PeekSelectBlock endm

; Native double press, CX = selected row index. Open only if both presses
; resolve to exactly the same current handle, owner and size.
PeekBlockDoublePress method PeekProcessClass, MSG_PEEK_BLOCK_DOUBLE_PRESS
        cmp     ds:[pkInfoTab], 4
        jne     done
        tst     ds:[peekMapMode]
        jnz     done
        tst     ds:[peekBlockInfoOpen]
        jnz     done
        push    cx
        call    PeekBlockCurrentTableID
        pop     dx
        jc      done
        cmp     cx, dx
        jne     done
        cmp     ax, ds:[peekBlockSelID]
        jne     selectOnly
        mov     bx, ds:[si].PM_owner
        cmp     bx, ds:[peekBlockSelOwner]
        jne     selectOnly
        mov     bx, ds:[si].PM_size
        cmp     bx, ds:[peekBlockSelSize]
        jne     selectOnly
        call    PeekBlockOpenSelected
        jmp     short done
selectOnly:
        call    PeekBlockSelectByID
done:
        ret
PeekBlockDoublePress endm

; Info trigger: resolve the current table selection or reuse graph selection.
PeekBlockMoreInfoMethod method PeekProcessClass, MSG_PEEK_BLOCK_MORE_INFO
        call    PeekBlockCaptureTableSelection
        call    PeekBlockOpenSelected
        ret
PeekBlockMoreInfoMethod endm

; Common open route for table, graph and trigger. Refresh via the same
; existing census once now; no second timer or extra handle traversal.
PeekBlockOpenSelected proc near
    uses ax,bx,cx,dx,si,di,bp
    .enter
        tst     ds:[peekBlockInfoOpen]
        jnz     done
        call    PeekBlockGetSelected
        jc      done
        call    PeekBlockReset
        mov     ds:[peekBlockInfoOpen], 1
        call    PeekUpdateBlockButton
        PeekLabel PeekBlockFormatTitle, PeekBlockInfoDialog
        call    PeekUpdateDetails
        mov     ax, MSG_GEN_INTERACTION_INITIATE
        PeekUI  PeekBlockInfoDialog
done:
    .leave
    ret
PeekBlockOpenSelected endp

; Refresh only instantiated rows of the open inspector after a new census.
PeekRefreshBlockInfo proc near
        tst     ds:[peekBlockInfoOpen]
        jz      done
        GetResourceHandleNS PeekBlockInfoList, bx
        mov     si, offset PeekBlockInfoList
        call    PeekListRange
        jc      done
        mov     bp, ax
draw:
        cmp     bp, PEEK_BLOCK_FIELDS
        jae     done
        push    bp, dx
        GetResourceHandleNS PeekBlockInfoList, cx
        mov     dx, offset PeekBlockInfoList
        call    PeekDrawDetailRow
        pop     bp, dx
        inc     bp
        dec     dx
        jnz     draw
done:
        ret
PeekRefreshBlockInfo endp

; Close the inspector, invalidate its history, and restore the trigger state.
PeekBlockDismiss proc near
        tst     ds:[peekBlockInfoOpen]
        jz      done
        clr     ds:[peekBlockInfoOpen]
        mov     cx, IC_DISMISS
        mov     ax, MSG_GEN_GUP_INTERACTION_COMMAND
        PeekUI  PeekBlockInfoDialog
        tst     ds:[peekBlockGone]
        jz      stillSelected
        call    PeekBlockResetSelection
        jmp     short done
stillSelected:
        call    PeekBlockReset
        call    PeekUpdateBlockButton
done:
        ret
PeekBlockDismiss endp

; Inspector reply message: dismiss and synchronize the parent map.
PeekCloseBlockInfo method PeekProcessClass, MSG_PEEK_CLOSE_BLOCK_INFO
        call    PeekBlockDismiss
        cmp     ds:[pkInfoTab], 4
        jne     done
        call    PeekRefreshMap
done:
        ret
PeekCloseBlockInfo endm

PeekCode ends
