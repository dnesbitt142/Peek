; Deutsche Fassung (DE) von Peek 0.10.6.1, Original von Daniel Nesbitt
; (Apache-2.0). Nur Texte uebersetzt; Umlaute stehen als Byte-Werte
; des GEOS-Zeichensatzes zwischen den Zeichenkettenteilen
; (ae=8Ah, oe=9Ah, ue=9Fh, Ae=80h, Oe=85h, Ue=86h, sz=0A7h), damit
; die Quellen reines ASCII bleiben.
; Peek - native PC/GEOS system monitor.
;
; SPDX-License-Identifier: Apache-2.0
;
; Application entry point and process/UI controller. Owns the refresh
; timer, selected and inspected geode identities, native table/tree
; lifecycle, view selection and confirmation routing. Includes the
; bounded snapshot, presentation and action modules below. All reads
; of shared process state and formatting run on the process thread
; except the table-header width handlers, which run on the UI thread.
include geos.def
include heap.def
include geode.def
include resource.def
include ec.def
include object.def
include graphics.def
include fontID.def
include gstring.def
include timer.def
include initfile.def
include thread.def
include sysstats.def
include Internal/heapInt.def
include Internal/geodeStr.def
include Internal/interrup.def

UseLib ui.def
UseLib extui.def
include Objects/vTextC.def

PeekProcessClass class GenProcessClass
MSG_PEEK_REFRESH message
MSG_PEEK_SWITCH_TAB message
MSG_PEEK_QUERY_ITEM message
MSG_PEEK_SELECT_ITEM message
MSG_PEEK_MORE_INFO message
MSG_PEEK_ASK_QUIT message
MSG_PEEK_TERMINATE message
MSG_PEEK_QUERY_THREAD message
MSG_PEEK_CLOSE_INFO message
MSG_PEEK_SWITCH_INFO_TAB message
MSG_PEEK_QUERY_DEPENDENCY message
MSG_PEEK_QUERY_DETAIL message
MSG_PEEK_TREE_ATTACH message
MSG_PEEK_TREE_DETACH message
MSG_PEEK_QUERY_MAP message
MSG_PEEK_SWITCH_MAP_VIEW message
MSG_PEEK_SELECT_BLOCK message
MSG_PEEK_BLOCK_DOUBLE_PRESS message
MSG_PEEK_BLOCK_MORE_INFO message
MSG_PEEK_CLOSE_BLOCK_INFO message
MSG_PEEK_QUERY_BLOCK_INFO message
MSG_PEEK_GRAPH_ORIENTATION message
MSG_PEEK_FORCE_QUIT_OPTION message
MSG_PEEK_ITEM_DOUBLE_PRESS message
MSG_PEEK_SORT_COLUMN message
PeekProcessClass endc

PeekMemoryGraphClass class VisContentClass
PeekMemoryGraphClass endc

; Native ExtUI subclasses observe the same view-width message used to
; calculate cell rectangles. Header work is queued outside layout.
PeekHeaderTableClass class ExtUITableClass
MSG_PEEK_TABLE_HEADER message
MSG_PEEK_HEADER_SET_SORT message
PeekHeaderTableClass endc

PeekHeaderTreeClass class ExtUITreeClass
MSG_PEEK_TREE_HEADER message
PeekHeaderTreeClass endc

; The main header has resizable native triggers, not a drawable glyph.
; Its minimum width must not follow the previous trigger widths.
PeekSortHeaderClass class GenInteractionClass
PeekSortHeaderClass endc

idata segment
        PeekProcessClass mask CLASSF_NEVER_SAVED
        ; Exported graph content must support ordinary object relocation.
        PeekMemoryGraphClass
        PeekHeaderTableClass
        PeekHeaderTreeClass
        PeekSortHeaderClass
        peekMapStatusCount word -1
        peekMapStatusTotal word -1
        peekMapStatusValid byte -1
        peekInfoQuitValue word offset peekUnavailable
        peekInfoTerminateValue word offset peekUnavailable
        peekShownSel    word -1
        peekUnavailable char "Nicht verf", 9Fh, "gbar",0
        peekAskOK       char "Verf", 9Fh, "gbar",0
        peekAskCritical char "Gefahr f", 9Fh, "r Systemstabilit", 8Ah, "t",0
        peekAskNo       char "Nicht unterst", 9Fh, "tzt",0
        peekAskPending  char "Zwangsbeenden l", 8Ah, "uft",0
        peekDetachOK    char "Natives Abtrennen m", 9Ah, "glich",0
        peekDetachPending char "Warten auf Aufr", 8Ah, "umen",0
        peekDetachBusy  char "Andere Anforderung l", 8Ah, "uft",0
        peekDetachDisabled char "In Optionen deaktiviert",0
        peekAskStatus   word offset peekAskOK, offset peekAskCritical
                        word offset peekAskNo, offset peekAskPending
                        word offset peekAskPending
        peekDetachStatus word offset peekDetachOK, offset peekAskCritical
                         word offset peekAskNo, offset peekDetachPending
                         word offset peekDetachBusy, offset peekDetachDisabled
idata ends

; Loader-zeroed process/UI state need not occupy space in the geode.
; Selection and scroll anchors are independent of one another.
udata segment
        peekTab         word ?
        peekTimerH      word ?
        peekTimerID     word ?
        peekClosing     byte ?
        pkSelPID      word ?
        pkSelThread   word ?
        pkSelName     char 9 dup (?)
        pkInfoTab     word ?
        pkInfoPID     word ?
        pkInfoSerial  word ?
        pkInfoEntry   word ?
        pkInfoOpen    byte ?
        pkInfoNewPage byte ?
        pkInfoLastThreads word ?
        pkInfoLastDeps word ?
        peekMapMode word ?       ; 0 = native table, 1 = graphic view
        peekBlockSelID word ?
        peekBlockSelOwner word ?
        peekBlockSelSize word ?
        peekBlockGone byte ?
        peekBlockInfoOpen byte ?
        peekBlockButtonEnabled byte ?
        peekMapTopID word ?
        peekMapTopIndex word ?
        pkInfoThread  word ?
        pkInfoName    char 9 dup (?)
        pkEndPID      word ?
        pkEndThread   word ?
        pkEndName     char 9 dup (?)
        pkEndMode     word ?
        pkPendingPID  word ?
        pkPendingThread word ?
        pkPendingName char 9 dup (?)
        peekShownCount  word ?
        peekWantedTop   word ?
        pkTopPID        word ?
        pkTopThread     word ?
        pkTopName       char 9 dup (?)
        peekOverflowShown byte ?
udata ends

include UI/peek.rdef

include peekSwapTiers.asm
include peekStats.asm
include peekMemoryMap.asm
include peekDetails.asm
include peekFormat.asm
include peekBlockInfo.asm
include peekDetailFormat.asm
include peekHistory.asm
include peekQuit.asm
include peekPropertyCells.asm
include peekRelationCells.asm

; These calls are synchronous so borrowed formatting buffers remain valid.
; The process's own dgroup is fixed; preserve DS around object dispatch.
PeekUI macro obj
        GetResourceHandleNS obj, bx
        mov     si, offset obj
        call    PeekListCall
endm

PeekLabel macro formatter, obj
        push    si
        call    formatter
        mov     cx, ds
        mov     bp, VUM_NOW
        mov     ax, MSG_GEN_REPLACE_VIS_MONIKER_TEXT
        PeekUI  obj
        pop     si
endm


include peekTreeData.asm
include peekMemoryDisplay.asm
include peekMemoryGraph.asm
include peekBlockSelection.asm
include peekSettings.asm
include peekHeaders.asm
include peekSort.asm

PeekCode segment resource

; Known Ensemble services which are geodes flagged as applications
; but normally have no user-facing main application window.
peekBackgroundNames char "trayapps",0, "sclock",0,0,0
                    char "firstrun",0, "isdesk",0,0,0
                    char "lastword",0
peekBackgroundEnd label byte

; Immutable native page and tree offsets; all live in Interface.
peekInfoPageChunks word offset PeekInfoGeneralPage, offset PeekInfoMemoryPage
                   word offset PeekInfoThreadsPage, offset PeekInfoDependenciesPage
                   word offset PeekInfoMapPage
peekInfoTableChunks word offset PeekGeneralTable, offset PeekMemoryTable
                    word offset PeekThreadList, offset PeekDependencyList

;
; Start a one-shot timer after work completes so slow machines do not
; accumulate a queue of expired refresh events.
;
PeekArmTimer proc near
        tst     ds:[peekClosing]
        jnz     done
        call    GeodeGetProcessHandle
        clr     si
        mov     ax, TIMER_EVENT_ONE_SHOT
        mov     cx, 60
        mov     dx, MSG_PEEK_REFRESH
        clr     di
        call    TimerStart
        mov     ds:[peekTimerH], bx
        mov     ds:[peekTimerID], ax
done:
        ret
PeekArmTimer endp

; Start the application, initialise settings and snapshots, and arm the refresh timer.
PeekOpen method PeekProcessClass, MSG_GEN_PROCESS_OPEN_APPLICATION
        push    ds
        mov     di, offset PeekProcessClass
        call    ObjCallSuperNoLock
        pop     ds
        clr     ds:[peekClosing]
        clr     ds:[peekTab]
        clr     ds:[peekSortColumn]
        clr     ds:[peekSortDescending]
        clr     ds:[pkSelPID]
        clr     ds:[pkInfoPID]
        clr     ds:[pkEndPID]
        clr     ds:[pkPendingPID]
        clr     ds:[pkTopPID]
        clr     ds:[peekWantedTop]
        clr     cx
        clr     dx
        mov     ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
        PeekUI  PeekTabs
        call    PeekSettingsInit
        call    PeekHistoryReset
        call    PeekRefreshSnapshot
        call    PeekHistoryRefresh
        call    PeekRefreshList
        call    PeekUpdateSummary
        call    PeekArmTimer
        ret
PeekOpen endm

; Stop the live timer before handing application shutdown to the superclass.
PeekClose method PeekProcessClass, MSG_GEN_PROCESS_CLOSE_APPLICATION
        mov     ds:[peekClosing], 1
        mov     bx, ds:[peekTimerH]
        tst     bx
        jz      closeSuper
        mov     ax, ds:[peekTimerID]
        call    TimerStop
        clr     ds:[peekTimerH]
closeSuper:
        mov     ax, MSG_GEN_PROCESS_CLOSE_APPLICATION
        mov     di, offset PeekProcessClass
        call    ObjCallSuperNoLock
        ret
PeekClose endm

; Capture UI anchors, replace the census, refresh the active views, and rearm once.
PeekRefresh method PeekProcessClass, MSG_PEEK_REFRESH
        clr     ds:[peekTimerH]
        tst     ds:[peekClosing]
        jnz     done
        ; Capture the real UI state against the OLD census before replacing it.
        call    PeekCaptureListState
        clr     ds:[pkInfoEntry]
        call    PeekRefreshSnapshot
        call    PeekHistoryRefresh
        call    PeekCheckPending
        call    PeekRefreshList
        call    PeekUpdateSummary
        tst     ds:[pkInfoPID]
        jz      rearm
        call    PeekUpdateDetails
rearm:
        call    PeekArmTimer
done:
        ret
PeekRefresh endm

;
; ZF=1 when the row belongs in the currently selected tab.
; All loaded GEOS geodes are visible in one of the two tabs.
;
PeekRowMatches proc near
        test    ds:[si].PE_attrs, mask GA_SYSTEM or mask GA_DRIVER or mask GA_LIBRARY
        jnz     background
        test    ds:[si].PE_attrs, mask GA_APPLICATION
        jz      background
        call    PeekIsKnownBackground
        jc      background
        cmp     ds:[peekTab], 0
        ret
background:
        cmp     ds:[peekTab], 1
        ret
PeekRowMatches endp

;
; Input BP = visual row number; return DS:SI = complete census row,
; CF set if the row no longer exists.
;
PeekFindRow proc near
        cmp     bp, ds:[peekShownCount]
        jae     bad
        push    bx
        mov     bx, bp
        shl     bx, 1
        mov     si, ds:[peekRowOrder][bx]
        pop     bx
        clc
        ret
bad:
        stc
        ret
PeekFindRow endp

;
; Compare/copy the deterministic, zero-padded permanent name.
; DS:SI = entry, DX = address of 9-byte identity name.
;
PeekSameName proc near
        uses    cx, si, di, es
        .enter
        segmov  es, ds, cx
        mov     di, dx
        lea     si, ds:[si].PE_name
        mov     cx, 9
        cld
        repe    cmpsb
        .leave
        ret
PeekSameName endp

; Test DS:SI against the named background application list; CF set if matched.
PeekIsKnownBackground proc near
        uses    ax, cx, si, di, es
        .enter
        segmov  es, cs, ax
        lea     si, ds:[si].PE_name
        mov     di, offset peekBackgroundNames
        mov     ax, (offset peekBackgroundEnd - offset peekBackgroundNames) / 9
        cld
scan:
        push    si, di
        mov     cx, 9
        repe    cmpsb
        pop     si, di
        je      found
        add     di, 9
        dec     ax
        jnz     scan
        clc
        jmp     short done
found:
        stc
done:
        .leave
        ret
PeekIsKnownBackground endp

; Copy the nine-byte identity name from DS:SI to DS:DX, preserving the source.
PeekCopyName proc near
        uses    cx, si, di, es
        .enter
        segmov  es, ds, cx
        mov     di, dx
        lea     si, ds:[si].PE_name
        mov     cx, 9
        cld
        rep     movsb
        .leave
        ret
PeekCopyName endp

;
; Input BX = geode handle, CX = first thread handle,
; DX = stored permanent name. CF set if the identity is absent.
;
PeekFindIdentity proc near
        uses    ax
        .enter
        mov     si, offset peekEntries
        mov     ax, ds:[peekEntryCount]
        tst     ax
        jz      absent
scan:
        cmp     bx, ds:[si].PE_pid
        jne     next
        cmp     cx, ds:[si].PE_firstThread
        jne     next
        call    PeekSameName
        je      found
next:
        add     si, size PeekEntry
        dec     ax
        jnz     scan
absent:
        stc
        jmp     short done
found:
        clc
done:
        .leave
        ret
PeekFindIdentity endp

;
; ExtUI forwards selection notifications asynchronously. Read the current
; table selection rather than trusting an old row number from the queue.
;
PeekCurrentRow proc near
        mov     ax, MSG_GEN_ITEM_GROUP_GET_SELECTION
        PeekUI  PeekList
        cmp     ax, GIGS_NONE
        je      absent
        mov     bp, ax
        call    PeekFindRow
        ret
absent:
        stc
        ret
PeekCurrentRow endp

;
; Verify the actual selected row still matches the retained identity.
; Return BX/CX = geode/initial thread, DS:SI = row, BP = visual index,
; CF set if stale.
;
PeekSelectedIdentity proc near
        call    PeekCurrentRow
        jc      absent
        mov     bx, ds:[si].PE_pid
        cmp     bx, ds:[pkSelPID]
        jne     absent
        mov     cx, ds:[si].PE_firstThread
        cmp     cx, ds:[pkSelThread]
        jne     absent
        mov     dx, offset pkSelName
        call    PeekSameName
        jne     absent
        clc
        ret
absent:
        stc
        ret
PeekSelectedIdentity endp

;
; A queued termination is not proof of exit. Keep the identity until
; the next complete census shows it is gone. Never send duplicate
; detach requests while a previous one might still be executing.
;
PeekCheckPending proc near
        mov     bx, ds:[pkPendingPID]
        tst     bx
        jz      done
        mov     cx, ds:[pkPendingThread]
        mov     dx, offset pkPendingName
        call    PeekFindIdentity
        jnc     done
        tst     ds:[peekEntriesOverflow]
        jnz     done
        clr     ds:[pkPendingPID]
done:
        ret
PeekCheckPending endp

;
; DS:SI = snapshot row. CF set for the pending termination identity.
;
PeekIsPending proc near
        uses ax, dx
        .enter
        mov     ax, ds:[pkPendingPID]
        tst     ax
        jz      no
        cmp     ax, ds:[si].PE_pid
        jne     no
        mov     ax, ds:[pkPendingThread]
        cmp     ax, ds:[si].PE_firstThread
        jne     no
        mov     dx, offset pkPendingName
        call    PeekSameName
        jne     no
        stc
        jmp     short done
no:
        clc
done:
        .leave
        ret
PeekIsPending endp

;
; AX = 0 normal quit or 1 native forced detach. BX, CX, DS:SI identify
; the geode. The backend returns 0/1/2; additionally 3 means termination
; already queued for this target, 4 means another target is pending,
; 5 means force quit is disabled in Options.
; Only one detach may be outstanding. No timeout may authorize resending
; a possibly half-completed detach.
;
PeekActionRisk proc near
        ; Do not re-inspect an application's class or queue while
        ; its already-requested detach may be dismantling resources.
        tst     bx
        jz      unsupported
        cmp     bx, ds:[pkPendingPID]
        je      pending
        tst     ax
        jz      ask
        tst     ds:[peekForceQuitEnabled]
        jz      disabled
        tst     ds:[pkPendingPID]
        jnz     busy
        call    PeekTerminateRisk
        ret
ask:
        call    PeekQuitRisk
        ret
busy:
        mov     ax, 4
        ret
disabled:
        mov     ax, 5
        ret
pending:
        mov     ax, 3
        ret
unsupported:
        mov     ax, 2
        ret
PeekActionRisk endp

;
; Call a generic list object without changing our dgroup selector.
; ^lBX:SI = list; AX, CX, DX, BP = message and arguments.
;
PeekListCall proc near
        push    ds
        mov     di, mask MF_CALL
        call    ObjMessage
        pop     ds
        ret
PeekListCall endp

;
; Determine the instantiated range of a native scrolling dynamic list.
; Like GenDynamicList's own InitItemChanges, use its first generic
; child's identifier and child count (the current viewport capacity).
; Input ^lBX:SI = valid list. Return AX = first identifier,
; DX = number of visible children, CF set if no instantiated rows.
;
PeekListRange proc near
        uses bx, cx, si, di, bp
        .enter
        push    bx, si
        mov     ax, MSG_GEN_COUNT_CHILDREN
        call    PeekListCall
        pop     bx, si
        tst     dx
        jz      absent
        push    dx
        clr     cx
        mov     ax, MSG_GEN_FIND_CHILD_AT_POSITION
        call    PeekListCall
        jc      noChild
        tst     cx
        jz      noChild
        movdw   bxsi, cxdx
        mov     ax, MSG_GEN_ITEM_GET_IDENTIFIER
        call    PeekListCall
        pop     dx
        clc
        jmp     short done
noChild:
        pop     dx
absent:
        stc
done:
        .leave
        ret
PeekListRange endp

;
; Retain the actual selection rather than trusting its asynchronous
; change notification. Also retain the first visible row's identity,
; independently of the selected/focused row.
;
PeekCaptureListState proc near
        call    PeekCaptureSelection
        clr     ds:[pkTopPID]
        clr     ds:[peekWantedTop]
        GetResourceHandleNS PeekList, bx
        mov     si, offset PeekList
        call    PeekListRange
        jc      done
        cmp     ax, ds:[peekShownCount]
        jae     done
        mov     ds:[peekWantedTop], ax
        mov     bp, ax
        call    PeekFindRow
        jc      done
        mov     ax, ds:[si].PE_pid
        mov     ds:[pkTopPID], ax
        mov     ax, ds:[si].PE_firstThread
        mov     ds:[pkTopThread], ax
        mov     dx, offset pkTopName
        call    PeekCopyName
done:
        ret
PeekCaptureListState endp

;
; Set the length of a generic dynamic list incrementally. Full
; INITIALIZE deselects everything and invalidates every native item.
; ^lBX:SI = list; CX = new size. Caller's snapshot already holds the
; new data. Change the tail count only; visible monikers are replaced
; against the new snapshot separately.
;
PeekResizeList proc near
        uses bx, si
        .enter
        push    bx, si, cx
        mov     ax, MSG_GEN_DYNAMIC_LIST_GET_NUM_ITEMS
        call    PeekListCall
        mov     dx, cx
        pop     bx, si, cx
        cmp     cx, dx
        je      done
        jb      shrink
        sub     cx, dx
        xchg    cx, dx          ; insertion position, count to add
        mov     ax, MSG_GEN_DYNAMIC_LIST_ADD_ITEMS
        jmp     short resize
shrink:
        sub     dx, cx          ; deletion position, count to delete
        mov     ax, MSG_GEN_DYNAMIC_LIST_REMOVE_ITEMS
resize:
        call    PeekListCall
done:
        .leave
        ret
PeekResizeList endp

;
; Restore the first visible position of the main list using its retained
; geode identity (or prior numeric row if that identity disappeared).
PeekRestoreListTop proc near
        mov     cx, ds:[peekWantedTop]
        mov     bp, ds:[peekShownCount]
        GetResourceHandleNS PeekList, bx
        mov     si, offset PeekList
        jmp     PeekRestoreTop
PeekRestoreListTop endp

; Restore the leading row for either native table.
; BX:SI = table, CX = desired top row, BP = current row count.
; Leave a correct viewport untouched; otherwise clamp to the last full
; viewport. Scroll down to its trailing row, or up to its leading row.
PeekRestoreTop proc near
        tst     bp
        jz      done
        call    PeekListRange
        jc      done
        cmp     cx, ax
        je      done            ; already anchored, even at a partial last row
        sub     bp, dx
        jnc     haveLimit
        clr     bp
haveLimit:
        cmp     cx, bp
        jbe     haveTarget
        mov     cx, bp
haveTarget:
        cmp     cx, ax
        je      done
        jb      makeVisible
        add     cx, dx
        dec     cx
makeVisible:
        mov     ax, MSG_GEN_ITEM_GROUP_MAKE_ITEM_VISIBLE
        call    PeekListCall
done:
        ret
PeekRestoreTop endp

;
; Refresh only instantiated rows, and use the native field renderer
; directly. Do not rebuild, deselect, invalidate or mark the visible
; items non-interactable on a timer tick.
;
PeekRedrawListRows proc near
        GetResourceHandleNS PeekList, bx
        mov     si, offset PeekList
        call    PeekListRange
        jc      done
        mov     bp, ax
drawRow:
        cmp     bp, ds:[peekShownCount]
        jae     done
        push    bp, dx
        GetResourceHandleNS PeekList, cx
        mov     dx, offset PeekList
        call    PeekDrawTableRow
        pop     bp, dx
        inc     bp
        dec     dx
        jnz     drawRow
done:
        ret
PeekRedrawListRows endp

;
; Build the sorted visible order and resolve selected and leading
; identities against it. If the leading row disappears, retain the
; previous numeric scroll position as closely as possible.
;
PeekRefreshList proc near
        call    PeekBuildVisibleRows
        mov     ds:[peekShownSel], -1
        clr     bp
scan:
        call    PeekFindRow
        jc      show
        mov     bx, ds:[pkSelPID]
        cmp     bx, ds:[si].PE_pid
        jne     anchor
        mov     bx, ds:[pkSelThread]
        cmp     bx, ds:[si].PE_firstThread
        jne     anchor
        mov     dx, offset pkSelName
        call    PeekSameName
        jne     anchor
        mov     ds:[peekShownSel], bp
anchor:
        mov     bx, ds:[pkTopPID]
        cmp     bx, ds:[si].PE_pid
        jne     next
        mov     bx, ds:[pkTopThread]
        cmp     bx, ds:[si].PE_firstThread
        jne     next
        mov     dx, offset pkTopName
        call    PeekSameName
        jne     next
        mov     ds:[peekWantedTop], bp
next:
        inc     bp
        jmp     scan
show:
        mov     cx, ds:[peekShownCount]
        GetResourceHandleNS PeekList, bx
        mov     si, offset PeekList
        call    PeekResizeList

        ; Only change the selected identifier if it really moved.
        ; Setting the same selection repeatedly forces the native
        ; list back to that row when the user scrolls elsewhere.
        mov     ax, MSG_GEN_ITEM_GROUP_GET_SELECTION
        PeekUI  PeekList
        mov     cx, ds:[peekShownSel]
        cmp     cx, GIGS_NONE
        je      noSelection
        cmp     cx, ax
        je      setOverflow
        clr     dx
        mov     ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
        PeekUI  PeekList
        jmp     short setOverflow
noSelection:
        clr     ds:[pkSelPID]
        clr     ds:[pkSelThread]
        cmp     ax, GIGS_NONE
        je      setOverflow
        clr     dx
        mov     ax, MSG_GEN_ITEM_GROUP_SET_NONE_SELECTED
        PeekUI  PeekList
setOverflow:
        mov     al, ds:[peekEntriesOverflow]
        cmp     al, ds:[peekOverflowShown]
        je      restoreView
        mov     ds:[peekOverflowShown], al
        tst     al
        mov     ax, MSG_GEN_SET_NOT_USABLE
        jz      overflowMsg
        mov     ax, MSG_GEN_SET_USABLE
overflowMsg:
        mov     dl, VUM_NOW
        PeekUI  PeekOverflow
restoreView:
        call    PeekRestoreListTop
        call    PeekRedrawListRows
        call    PeekUpdateButtons
        ret
PeekRefreshList endp

;
; Inspection is available for any loaded item. Each close route has a
; separate live eligibility check, including an outstanding detach.
;
PeekUpdateButtons proc near
        call    PeekSelectedIdentity
        jc      unavailable
        mov     ax, MSG_GEN_SET_ENABLED
        mov     dl, VUM_NOW
        PeekUI  PeekMoreButton

        mov     bx, ds:[pkSelPID]
        mov     cx, ds:[pkSelThread]
        mov     si, offset pkSelName
        clr     ax
        call    PeekActionRisk
        tst     ax
        mov     ax, MSG_GEN_SET_NOT_ENABLED
        jnz     setAsk
        mov     ax, MSG_GEN_SET_ENABLED
setAsk:
        mov     dl, VUM_NOW
        PeekUI  PeekAskQuitButton

        mov     bx, ds:[pkSelPID]
        mov     cx, ds:[pkSelThread]
        mov     si, offset pkSelName
        mov     ax, 1
        call    PeekActionRisk
        tst     ax
        mov     ax, MSG_GEN_SET_NOT_ENABLED
        jnz     setTerminate
        mov     ax, MSG_GEN_SET_ENABLED
        jmp     short setTerminate
unavailable:
        mov     ax, MSG_GEN_SET_NOT_ENABLED
        mov     dl, VUM_NOW
        PeekUI  PeekMoreButton
        mov     ax, MSG_GEN_SET_NOT_ENABLED
        mov     dl, VUM_NOW
        PeekUI  PeekAskQuitButton
        mov     ax, MSG_GEN_SET_NOT_ENABLED
setTerminate:
        mov     dl, VUM_NOW
        PeekUI  PeekTerminateButton
        ret
PeekUpdateButtons endp

; Select Applications (CX=0) or Processes (CX=1), dropping stale selection/scroll anchors.
PeekSwitchTab method PeekProcessClass, MSG_PEEK_SWITCH_TAB
        cmp     cx, 1
        ja      done
        cmp     cx, ds:[peekTab]
        je      done
        mov     ds:[peekTab], cx
        clr     ds:[pkSelPID]
        clr     ds:[pkSelThread]
        clr     ds:[pkTopPID]
        clr     ds:[peekWantedTop]
        call    PeekRefreshList
done:
        ret
PeekSwitchTab endm

; Read the actual native selection and update action eligibility after a selection message.
PeekSelectItem method PeekProcessClass, MSG_PEEK_SELECT_ITEM
        tst     ds:[peekClosing]
        jnz     done
        call    PeekCaptureSelection
        call    PeekUpdateButtons
done:
        ret
PeekSelectItem endm

; Retain the live row's identity, or clear it if there is no selected row.
; Shared by selection notifications and refreshes before a census changes.
PeekCaptureSelection proc near
        call    PeekCurrentRow
        jc      unselect
        mov     ax, ds:[si].PE_pid
        mov     ds:[pkSelPID], ax
        mov     ax, ds:[si].PE_firstThread
        mov     ds:[pkSelThread], ax
        mov     dx, offset pkSelName
        call    PeekCopyName
        ret
unselect:
        clr     ds:[pkSelPID]
        clr     ds:[pkSelThread]
        ret
PeekCaptureSelection endp

;
; Native Extended UI table asks for the fields of a visible row.
;
PeekQueryItem method PeekProcessClass, MSG_PEEK_QUERY_ITEM
        call    PeekDrawTableRow
        ret
PeekQueryItem endm

; A native double press names a row in CX. Verify it remains the
; selected identity, rather than opening a stale index after refresh.
PeekItemDoublePress method PeekProcessClass, MSG_PEEK_ITEM_DOUBLE_PRESS
        tst     ds:[peekClosing]
        jnz     done
        tst     ds:[pkInfoOpen]
        jnz     done
        push    cx
        call    PeekSelectedIdentity
        pop     dx
        jc      done
        cmp     bp, dx
        jne     done
        call    PeekOpenMoreInfo
done:
        ret
PeekItemDoublePress endm

; Open details from the default trigger using the same identity validation.
PeekMoreInfo method PeekProcessClass, MSG_PEEK_MORE_INFO
        tst     ds:[peekClosing]
        jnz     done
        tst     ds:[pkInfoOpen]
        jnz     done
        call    PeekSelectedIdentity
        jc      unavailable
        call    PeekOpenMoreInfo
done:
        ret
unavailable:
        mov     ax, MSG_GEN_INTERACTION_INITIATE
        PeekUI  PeekNoticeDialog
        ret
PeekMoreInfo endm

; Shared details opener. BX/CX and DS:SI name the verified census entry.
PeekOpenMoreInfo proc near
        mov     ds:[pkInfoPID], bx
        mov     ds:[pkInfoThread], cx
        mov     ax, ds:[si].PE_serial
        mov     ds:[pkInfoSerial], ax
        mov     ds:[pkInfoOpen], 1
        call    PeekBlockResetSelection
        call    PeekMapReset
        call    PeekGraphReset
        mov     ds:[pkInfoNewPage], 1
        clr     ds:[pkInfoEntry]
        mov     dx, offset pkInfoName
        call    PeekCopyName
        PeekLabel PeekFormatInfoTitle, PeekInfoDialog
        ; A new inspection begins on Summary, not the previous target's page.
        clr     cx
        call    PeekSetInfoTab
        clr     cx
        call    PeekSetMapView
        clr     cx
        clr     dx
        mov     ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
        PeekUI  PeekMapViewOptions
        clr     cx
        clr     dx
        mov     ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
        PeekUI  PeekInfoTabs
        call    PeekUpdateDetails
        mov     ax, MSG_GEN_INTERACTION_INITIATE
        PeekUI  PeekInfoDialog
        ret
PeekOpenMoreInfo endp

; Dismiss the detail and block dialogs and discard their snapshot identities.
PeekCloseInfo method PeekProcessClass, MSG_PEEK_CLOSE_INFO
        call    PeekBlockDismiss
        clr     ds:[pkInfoPID]
        clr     ds:[pkInfoEntry]
        clr     ds:[pkInfoOpen]
        call    PeekBlockResetSelection
        call    PeekMapReset
        clr     ds:[peekDetailsValid]
        mov     cx, IC_DISMISS
        mov     ax, MSG_GEN_GUP_INTERACTION_COMMAND
        PeekUI  PeekInfoDialog
        ret
PeekCloseInfo endm

; Switch native tab pages using the generic usable state. Defer layout
; from hiding the old page until the newly visible page is ready.
; CX = new page number. Keep the selected identity unchanged.
PeekSetInfoTab proc near
        uses ax, bx, cx, dx, si, di, bp
        .enter
        cmp     cx, 4
        ja      done
        cmp     cx, ds:[pkInfoTab]
        je      done
        push    cx
        mov     bx, ds:[pkInfoTab]
        shl     bx, 1
        mov     si, cs:[peekInfoPageChunks+bx]
        GetResourceHandleNS PeekInfoPages, bx
        mov     ax, MSG_GEN_SET_NOT_USABLE
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
        call    PeekListCall
        pop     cx
        ; Memory observations belong only to one open map session.
        call    PeekBlockResetSelection
        push    cx
        cmp     cx, 4
        mov     ax, MSG_GEN_SET_NOT_USABLE
        jne     blockButton
        mov     ax, MSG_GEN_SET_USABLE
blockButton:
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
        PeekUI  PeekBlockMoreInfo
        pop     cx
        cmp     cx, 4
        jne     changePage
        push    cx
        call    PeekMapReset
        call    PeekGraphReset
        clr     ds:[peekMapTopID]
        clr     ds:[peekMapTopIndex]
        mov     ds:[peekMapStatusValid], -1
        ; Clear old native rows before making the page usable.
        GetResourceHandleNS PeekMapList, bx
        mov     si, offset PeekMapList
        clr     cx
        call    PeekResizeList
        pop     cx
changePage:
        mov     ds:[pkInfoTab], cx
        mov     ds:[pkInfoNewPage], 1
        mov     bx, cx
        shl     bx, 1
        mov     si, cs:[peekInfoPageChunks+bx]
        GetResourceHandleNS PeekInfoPages, bx
        mov     ax, MSG_GEN_SET_USABLE
        mov     dl, VUM_NOW
        ; GraphContent runs on the process thread. Defer its realization
        ; so the UI can open/layout its view after the process returns.
        cmp     cx, 4
        jne     showPage
        tst     ds:[peekMapMode]
        jz      showPage
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
showPage:
        call    PeekListCall
done:
        .leave
        ret
PeekSetInfoTab endp

; Switch a visible detail page (CX=0..4) and refresh its data immediately.
PeekSwitchInfoTab method PeekProcessClass, MSG_PEEK_SWITCH_INFO_TAB
        tst     ds:[pkInfoOpen]
        jz      done
        cmp     cx, 4
        ja      done
        cmp     cx, ds:[pkInfoTab]
        je      done
        call    PeekSetInfoTab
        call    PeekUpdateDetails
done:
        ret
PeekSwitchInfoTab endm

; Validate the identity before supplying any cell values. The census is
; replaced each second; retain an offset only until the next refresh.
PeekUpdateDetails proc near
        clr     ds:[pkInfoEntry]
        mov     bx, ds:[pkInfoPID]
        tst     bx
        LONG jz ended
        mov     cx, ds:[pkInfoThread]
        mov     dx, offset pkInfoName
        call    PeekFindIdentity
        LONG jc ended
        mov     cx, ds:[si].PE_serial
        cmp     cx, ds:[pkInfoSerial]
        LONG jne ended
        cmp     ds:[pkInfoTab], 4
        jne     scanDetails
        tst     ds:[peekMapMode]
        jnz     beginMap
        call    PeekBlockCaptureTableSelection
        call    PeekMapCaptureTop
beginMap:
        call    PeekMapBeginSample
        call    PeekBlockBeginSample
scanDetails:
        mov     si, ds:[pkInfoThread]
        call    PeekRefreshThreads
        tst     ds:[peekDetailsValid]
        LONG jz ended
        mov     bx, ds:[pkInfoPID]
        mov     cx, ds:[pkInfoThread]
        mov     dx, offset pkInfoName
        call    PeekFindIdentity
        LONG jc ended
        mov     ax, ds:[si].PE_serial
        cmp     ax, ds:[pkInfoSerial]
        jne     ended
        mov     ds:[pkInfoEntry], si
        cmp     ds:[pkInfoTab], 4
        jne     checkSummary
        call    PeekMapEndSample
        call    PeekBlockEndSample
        call    PeekBlockReconcile
        jmp     update
checkSummary:
        tst     ds:[pkInfoTab]
        jnz     update
        ; Status strings are cached as offsets, not duplicated in rows.
        mov     bx, ds:[pkInfoPID]
        mov     cx, ds:[pkInfoThread]
        mov     si, offset pkInfoName
        clr     ax
        call    PeekActionRisk
        shl     ax, 1
        mov     bx, ax
        mov     dx, ds:[peekAskStatus+bx]
        mov     ds:[peekInfoQuitValue], dx
        mov     bx, ds:[pkInfoPID]
        mov     cx, ds:[pkInfoThread]
        mov     si, offset pkInfoName
        mov     ax, 1
        call    PeekActionRisk
        shl     ax, 1
        mov     bx, ax
        mov     dx, ds:[peekDetachStatus+bx]
        mov     ds:[peekInfoTerminateValue], dx
        jmp     short update
ended:
        call    PeekBlockInvalidate
        call    PeekMapReset
        call    PeekGraphReset
        clr     ds:[pkInfoPID]
        clr     ds:[pkInfoEntry]
        clr     ds:[peekDetailsValid]
        clr     ds:[peekThreadCount]
        clr     ds:[peekDepCount]
        mov     ds:[peekInfoQuitValue], offset peekUnavailable
        mov     ds:[peekInfoTerminateValue], offset peekUnavailable
update:
        cmp     ds:[pkInfoTab], 4
        jne     updateTree
        clr     ds:[pkInfoNewPage]
        call    PeekRefreshMap
        call    PeekRefreshBlockInfo
        ret
updateTree:
        ; A newly built tree receives an asynchronous root attach. Never
        ; reset it just for a value change: expansion and scroll survive.
        tst     ds:[pkInfoNewPage]
        jnz     saveCounts
        cmp     ds:[pkInfoTab], 2
        jne     dependencies
        mov     ax, ds:[peekThreadCount]
        cmp     ax, ds:[pkInfoLastThreads]
        jne     resetTree
        jmp     short saveCounts
dependencies:
        cmp     ds:[pkInfoTab], 3
        jne     saveCounts
        mov     ax, ds:[peekDepCount]
        cmp     ax, ds:[pkInfoLastDeps]
        jne     resetTree
saveCounts:
        call    PeekSaveTreeCounts
        call    PeekRefreshActiveTree
        ret
resetTree:
        call    PeekSaveTreeCounts
        call    PeekGetActiveTree
        mov     ax, MSG_EXTUI_TREE_INITIALIZE
        call    PeekListCall
        ret
PeekUpdateDetails endp

	;
	; Preserve the leading handle separately from the visible row index.
	; Called against the old map just before collecting the next sample.
	;
PeekMapCaptureTop proc near
        uses ax, bx, cx, dx, si, di, bp
        .enter
        clr     ds:[peekMapTopID]
        clr     ds:[peekMapTopIndex]
        GetResourceHandleNS PeekMapList, bx
        mov     si, offset PeekMapList
        call    PeekListRange
        jc      done
        cmp     ax, ds:[peekMapCount]
        jae     done
        mov     ds:[peekMapTopIndex], ax
        mov     bx, size PeekMapEntry
        mul     bx
        mov     si, ax
        mov     ax, ds:[peekMapRows][si].PM_handle
        mov     ds:[peekMapTopID], ax
done:
        .leave
        ret
PeekMapCaptureTop endp

	;
	; Resolve the old leading ID, if it still exists, before updating
	; native list visibility. Otherwise keep its previous numeric position.
	;
PeekMapRestoreTop proc near
        tst     ds:[peekMapCount]
        jz      done
        mov     cx, ds:[peekMapTopIndex]
        mov     ax, ds:[peekMapTopID]
        tst     ax
        jz      haveTarget
        clr     cx
        mov     si, offset peekMapRows
findID:
        cmp     ax, ds:[si].PM_handle
        je      haveTarget
        inc     cx
        add     si, size PeekMapEntry
        cmp     cx, ds:[peekMapCount]
        jb      findID
        mov     cx, ds:[peekMapTopIndex]
haveTarget:
        mov     bp, ds:[peekMapCount]
        GetResourceHandleNS PeekMapList, bx
        mov     si, offset PeekMapList
        jmp     PeekRestoreTop
done:
        ret
PeekMapRestoreTop endp

	;
	; Native dynamic list; update status only if the count/validity changed.
	; Refresh the instantiated rows rather than allocating all 192 monikers.
	;
PeekRefreshMap proc near
        mov     ax, ds:[peekMapCount]
        cmp     ax, ds:[peekMapStatusCount]
        jne     status
        mov     ax, ds:[peekMapTotal]
        cmp     ax, ds:[peekMapStatusTotal]
        jne     status
        mov     al, ds:[peekDetailsValid]
        cmp     al, ds:[peekMapStatusValid]
        je      mode
status:
        mov     ax, ds:[peekMapCount]
        mov     ds:[peekMapStatusCount], ax
        mov     ax, ds:[peekMapTotal]
        mov     ds:[peekMapStatusTotal], ax
        mov     al, ds:[peekDetailsValid]
        mov     ds:[peekMapStatusValid], al
        PeekLabel PeekMapFormatStatus, PeekMapStatus
mode:
        call    PeekUpdateBlockButton
        tst     ds:[peekMapMode]
        jz      resize
        call    PeekGraphRefresh
        ret
resize:
        mov     cx, ds:[peekMapCount]
        GetResourceHandleNS PeekMapList, bx
        mov     si, offset PeekMapList
        call    PeekResizeList
        call    PeekBlockSyncTableSelection
        call    PeekMapRestoreTop
        GetResourceHandleNS PeekMapList, bx
        mov     si, offset PeekMapList
        call    PeekListRange
        jc      done
        mov     bp, ax
drawRow:
        cmp     bp, ds:[peekMapCount]
        jae     done
        push    bp, dx
        GetResourceHandleNS PeekMapList, cx
        mov     dx, offset PeekMapList
        call    PeekDrawMapRow
        pop     bp, dx
        inc     bp
        dec     dx
        jnz     drawRow
done:
        ret
PeekRefreshMap endp

        ;
        ; Switch the visual presentation of the same live sample. No extra
        ; census and no reset of the prior sample. If leaving the table,
        ; preserve its leading ID so returning to it doesn't jump.
        ; CX = 0 (table) or 1 (graph).
        ;
PeekSetMapView proc near
        uses ax, bx, cx, dx, si, di, bp
        .enter
        cmp     cx, 1
        ja      done
        cmp     cx, ds:[peekMapMode]
        je      done
        tst     cx
        jz      showTable
        ; Save table anchor only while instantiated.
        cmp     ds:[pkInfoTab], 4
        jne     hideTable
        call    PeekBlockCaptureTableSelection
        call    PeekMapCaptureTop
hideTable:
        call    PeekGraphInvalidateCache
        mov     ds:[peekMapMode], 1
        mov     ax, MSG_GEN_SET_NOT_USABLE
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
        PeekUI  PeekMapTableGroup
        mov     ax, MSG_GEN_SET_USABLE
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
        PeekUI  PeekMapGraphGroup
        jmp     short done
showTable:
        clr     ds:[peekMapMode]
        mov     ax, MSG_GEN_SET_NOT_USABLE
        mov     dl, VUM_DELAYED_VIA_APP_QUEUE
        PeekUI  PeekMapGraphGroup
        mov     ax, MSG_GEN_SET_USABLE
        mov     dl, VUM_NOW
        PeekUI  PeekMapTableGroup
done:
        .leave
        ret
PeekSetMapView endp

; Handle the table/graph selection (CX=0..1) only while the Memory Display page is open.
PeekSwitchMapView method PeekProcessClass, MSG_PEEK_SWITCH_MAP_VIEW
        tst     ds:[pkInfoOpen]
        jz      done
        cmp     ds:[pkInfoTab], 4
        jne     done
        cmp     cx, 1
        ja      done
        cmp     cx, ds:[peekMapMode]
        je      done
        call    PeekSetMapView
        call    PeekRefreshMap
done:
        ret
PeekSwitchMapView endm

; Supply the native Memory Display table row: CX:DX is the table, BP the row index.
PeekQueryMap method PeekProcessClass, MSG_PEEK_QUERY_MAP
        call    PeekDrawMapRow
        ret
PeekQueryMap endm

; Cache current thread/dependency counts to detect structural changes on refresh.
PeekSaveTreeCounts proc near
        clr     ds:[pkInfoNewPage]
        mov     ax, ds:[peekThreadCount]
        mov     ds:[pkInfoLastThreads], ax
        mov     ax, ds:[peekDepCount]
        mov     ds:[pkInfoLastDeps], ax
        ret
PeekSaveTreeCounts endp

; Return BX:SI for the native tree corresponding to the active details page (0..3).
PeekGetActiveTree proc near
        mov     bx, ds:[pkInfoTab]
        shl     bx, 1
        mov     si, cs:[peekInfoTableChunks+bx]
        GetResourceHandleNS PeekInfoPages, bx
        ret
PeekGetActiveTree endp

; Redraw only the instantiated rows of the active native tree, preserving expansion.
PeekRefreshActiveTree proc near
        call    PeekGetActiveTree
        call    PeekListRange
        jc      done
        mov     bp, ax
draw:
        push    bp, dx
        call    PeekGetActiveTree
        mov     cx, bx
        mov     dx, si
        call    PeekDrawDetailRow
        pop     bp, dx
        inc     bp
        dec     dx
        jnz     draw
done:
        ret
PeekRefreshActiveTree endp

; Supply the requested native tree row; CX:DX is the table, BP the row index.
PeekQueryDetail method PeekProcessClass, MSG_PEEK_QUERY_DETAIL
        call    PeekDrawDetailRow
        ret
PeekQueryDetail endm

; Native ExtUITree starts the row's GString, draws its connector/toggle
; glyphs, and adjusts the first column for indentation. Append both cells
; using the same real ExtUI field-rendering method as the main table.
PeekDrawDetailRow proc near
        cmp     dx, offset PeekBlockInfoList
        je      blockRow
        call    PeekTreeDescribeRow
        LONG jc done
        mov     ds:[PeekDrawList].handle, cx
        mov     ds:[PeekDrawList].chunk, dx
        mov     ds:[PeekDrawIndex], bp
        mov     bx, cx
        mov     si, dx
        mov     cx, ds:[peekTreeRowChildren]
        mov     dx, bp
        mov     ax, MSG_EXTUI_TREE_INIT_LINE
        call    PeekListCall
        jmp     short getBounds
blockRow:
        cmp     bp, PEEK_BLOCK_FIELDS
        LONG jae done
        mov     ds:[PeekDrawList].handle, cx
        mov     ds:[PeekDrawList].chunk, dx
        mov     ds:[PeekDrawIndex], bp
getBounds:
        mov     ax, 2
        call    PeekGetFieldBounds
        cmp     ds:[bx].R_right, 8
        ja      haveWidths
        clr     ax
        cmp     ds:[PeekDrawList].chunk, offset PeekBlockInfoList
        je      fallbackLeft
        mov     ax, ds:[peekTreeRowLevel]
        mov     cl, 4
        shl     ax, cl
fallbackLeft:
        mov     ds:[bx].R_left, ax
        mov     ds:[bx].R_right, 249
        mov     ds:[bx+size Rectangle].R_left, 249
        mov     ds:[bx+size Rectangle].R_right, 520
haveWidths:
        ; Native tree steps are 16 pixels; the dotted connector ends
        ; 8 pixels into the indented field. Use 12 pixels of Item
        ; padding (8 here + 4 below), leaving a compact clear gap.
        cmp     ds:[PeekDrawList].chunk, offset PeekBlockInfoList
        je      columns
        add     ds:[bx].R_left, 8
columns:
        mov     cx, 2
        call    PeekPadFields

        mov     si, ds:[pkInfoEntry]
        clr     cx
        call    PeekFormatDetailCell
        mov     bx, dx
        mov     cx, offset PeekTableBounds
        clr     dx
        clr     ax
        call    PeekDrawTableField
        mov     si, ds:[pkInfoEntry]
        mov     cx, 1
        call    PeekFormatDetailCell
        mov     bx, dx
        mov     cx, offset PeekTableBounds+size Rectangle
        mov     dx, 1
        mov     ax, -1
        call    PeekDrawTableField
done:
        ret
PeekDrawDetailRow endp

; Same native renderer, different read-only value source for block rows.
PeekFormatDetailCell proc near
        cmp     ds:[PeekDrawList].chunk, offset PeekBlockInfoList
        je      block
        call    PeekTreeFormatCell
        ret
block:
        push    bp, bx
        mov     bp, ds:[PeekDrawIndex]
        tst     cx
        jnz     value
        mov     bx, bp
        shl     bx, 1
        mov     dx, cs:[PeekBlockFields+bx]
        jmp     short done
value:
        call    PeekBlockFormatField
done:
        pop     bp, bx
        ret
PeekFormatDetailCell endp

; Supply the requested block inspector field through the common detail renderer.
PeekQueryBlockInfo method PeekProcessClass, MSG_PEEK_QUERY_BLOCK_INFO
        call    PeekDrawDetailRow
        ret
PeekQueryBlockInfo endm

; Enter the common confirmation path for a normal native application quit.
PeekAskQuit method PeekProcessClass, MSG_PEEK_ASK_QUIT
        clr     ax
        call    PeekEndCommon
        ret
PeekAskQuit endm

; Enter the checked forced-detach path only if the user opted in.
PeekTerminate method PeekProcessClass, MSG_PEEK_TERMINATE
        tst     ds:[peekForceQuitEnabled]
        jz      done
        mov     ax, 1
        call    PeekEndCommon
done:
        ret
PeekTerminate endm

; Shared native confirmation route. AX = 0 ask, 1 terminate.
PeekEndCommon proc near
        tst     ds:[peekClosing]
        LONG jnz done
        tst     ds:[pkEndPID]
        LONG jnz done
        mov     ds:[pkEndMode], ax
        call    PeekSelectedIdentity
        LONG jc unavailable
        push    si
        mov     si, offset pkSelName
        mov     ax, ds:[pkEndMode]
        call    PeekActionRisk
        pop     si
        tst     ax
        LONG jnz unavailable

        ; Retain identity and action across the native modal dialog.
        mov     ds:[pkEndPID], bx
        mov     ds:[pkEndThread], cx
        mov     dx, offset pkEndName
        call    PeekCopyName
        mov     ax, ds:[pkEndMode]
        call    PeekAskEndProcess
        cmp     ax, IC_YES
        jne     cancelled
        mov     bx, ds:[pkEndPID]
        mov     cx, ds:[pkEndThread]
        mov     si, offset pkEndName
        mov     ax, ds:[pkEndMode]
        call    PeekActionRisk
        tst     ax
        jnz     unavailable
        tst     ds:[pkEndMode]
        jz      requestQuit
        call    PeekRequestTerminate
        jc      unavailable
        ; Hold the request identity until a refreshed census no longer
        ; contains it. No raw foreign-handle or thread freeing here.
        mov     ds:[pkPendingPID], bx
        mov     ds:[pkPendingThread], cx
        segmov  es, ds
        mov     di, offset pkPendingName
        mov     si, offset pkEndName
        mov     cx, 9
        cld
        rep     movsb
        jmp     short cancelled
requestQuit:
        call    PeekRequestQuit
        jc      unavailable
cancelled:
        clr     ds:[pkEndPID]
        call    PeekUpdateButtons
done:
        ret
unavailable:
        clr     ds:[pkEndPID]
        call    PeekUpdateButtons
        mov     ax, MSG_GEN_INTERACTION_INITIATE
        PeekUI  PeekNoticeDialog
        ret
PeekEndCommon endp

PeekCode ends
