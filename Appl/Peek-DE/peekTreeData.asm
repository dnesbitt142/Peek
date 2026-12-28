;
; SPDX-License-Identifier: Apache-2.0
;
; Adapter for native Breadbox ExtUITreeClass.  It stores no flattened copy
; of the hierarchy.  The library's VM-backed cache supplies the visible
; row's parent, child index and level.  Data is formatted on demand.
;
; Cache identifiers are opaque nonzero DWORDs, scoped to one tree:
;   FFFFFFFFh = root list; 1..5 = property group;
;   100h + bounded thread index = individual thread property group.
;   Zero is the library's virtual root (not a visible row).
;
; Native Pascal C message frames are reversed, word-aligned.  For a C
; parameter frame <= 6 bytes ObjMessage uses CX, DX, BP instead of stack.

PT_KIND_GENERAL     = 0
PT_KIND_MEMORY      = 1
PT_KIND_THREAD      = 2
PT_KIND_DEPENDENCY  = 3
PT_KIND_GEN_GROUP   = 4
PT_KIND_MEM_GROUP   = 5
PT_KIND_THREADS     = 6
PT_KIND_THREAD_NODE = 7

PeekTreeCacheLine struct
    PTCL_cache  dword
    PTCL_parent dword
    PTCL_index  word
    PTCL_level  word
PeekTreeCacheLine ends

PeekTreeGroup struct
    PTG_label    word
    PTG_value    word
    PTG_count    word
    PTG_fields   word
PeekTreeGroup ends

PeekTreeAttachFrame struct
    PTA_flags word
    PTA_index word
    PTA_node  dword
    PTA_tree  optr
PeekTreeAttachFrame ends

PeekTreeAttachedFrame struct
    PTAA_count word
    PTAA_cache dword
    PTAA_index word
    PTAA_node  dword
PeekTreeAttachedFrame ends

PeekTreeDetachFrame struct
    PTD_index word
    PTD_node  dword
    PTD_tree  optr
PeekTreeDetachFrame ends

CheckHack <size PeekTreeCacheLine eq 12>
CheckHack <size PeekTreeAttachFrame eq 12>
CheckHack <size PeekTreeAttachedFrame eq 12>
CheckHack <size PeekTreeDetachFrame eq 10>
CheckHack <size PeekTreeGroup eq 8>

idata segment
peekTreeRowKind     word 0
peekTreeRowIndex    word 0
peekTreeRowThread   word 0
peekTreeRowChildren word 0
peekTreeRowLevel    word 0
peekTreeRowLabel    word 0
peekTreePageIndex   word 0
peekTreeLineData    PeekTreeCacheLine <>
PeekTGIdentity      char "Identit", 8Ah, "t",0
PeekTGVersion       char "Version",0
PeekTGActivity      char "Aktivit", 8Ah, "t",0
PeekTGClose         char "Schlie", 0A7h, "aktionen",0
PeekTGRAM           char "RAM",0
PeekTGHandles       char "Handles",0
PeekTGResources     char "Ressourcen",0
PeekTGThreads       char "Threads",0
PeekTGEmpty         char 0

; Each field index is a row in the shared property formatter.
PeekTGIdentityFields byte 0, 1, 2, 3
PeekTGVersionFields  byte 4, 5, 6, 7
PeekTGActivityFields byte 8, 9, 10
PeekTGCloseFields    byte 11, 12
PeekTGRAMFields      byte 3, 26, 1, 6, 7, 8, 9
PeekTGSwapFields     byte 4
PeekTGDiscardFields  byte 11
PeekTGHandleFields   byte 5, 13, 14, 15, 16, 17, 18, 19, 20, 21
PeekTGResFields      byte 22, 23, 24

PeekTGGeneral PeekTreeGroup <offset PeekTGIdentity,1,4,offset PeekTGIdentityFields>
              PeekTreeGroup <offset PeekTGVersion,4,4,offset PeekTGVersionFields>
              PeekTreeGroup <offset PeekTGActivity,8,3,offset PeekTGActivityFields>
              PeekTreeGroup <offset PeekTGClose,0ffffh,2,offset PeekTGCloseFields>
PeekTGMemory  PeekTreeGroup <offset PeekTGRAM,0,7,offset PeekTGRAMFields>
              PeekTreeGroup <offset PeekPCSwap,2,1,offset PeekTGSwapFields>
              PeekTreeGroup <offset PeekPCDiscarded,10,1,offset PeekTGDiscardFields>
              PeekTreeGroup <offset PeekTGHandles,12,10,offset PeekTGHandleFields>
              PeekTreeGroup <offset PeekTGResources,25,3,offset PeekTGResFields>
PeekTGPriority      char "Aktuelle/Basis-Priorit", 8Ah, "t",0
PeekTGScore         char "CPU-Wert zuletzt",0
PeekTGQueue         char "Warteschlange",0
PeekTGMessages      char "Ausstehende Ereignisse",0
PeekTGThreadFields  word offset PeekTGPriority, offset PeekTGScore
                    word offset PeekTGQueue, offset PeekTGMessages
                    word offset PeekTGActivity
PeekTGPageChunks    word offset PeekGeneralTable, offset PeekMemoryTable
                    word offset PeekThreadList, offset PeekDependencyList
PeekTGRootCounts    word 6, 5, 1, 3
idata ends

PeekCode segment resource

; CX:DX = tree optr.  AX = page, CF set for an unrecognized object.
PeekTreePage proc near
        uses bx
        .enter
        GetResourceHandleNS PeekGeneralTable, bx
        cmp     bx, cx
        jne     invalid
        clr     ax
        clr     bx
next:
        cmp     dx, ds:[PeekTGPageChunks+bx]
        je      found
        inc     ax
        add     bx, 2
        cmp     ax, 4
        jb      next
invalid:
        stc
        jmp     done
found:
        clc
done:
        .leave
        ret
PeekTreePage endp

; AX = page (0 or 1), BX = zero-based group index.
; BX = group descriptor offset on success; AX scratch; CF set if invalid.
PeekTreeGroupAddress proc near
        tst     ax
        jnz     memoryPage
        cmp     bx, 4
        jae     invalid
        mov     ax, offset PeekTGGeneral
        jmp     scaleIndex
memoryPage:
        cmp     ax, 1
        jne     invalid
        cmp     bx, 5
        jae     invalid
        mov     ax, offset PeekTGMemory
scaleIndex:
        shl     bx, 1
        shl     bx, 1
        shl     bx, 1
        add     bx, ax
        clc
        ret
invalid:
        stc
        ret
PeekTreeGroupAddress endp

; Return count only from the bounded snapshot, not the live heap.
PeekTreeThreadCount proc near
        clr     ax
        tst     ds:[peekDetailsValid]
        jz      done
        mov     ax, ds:[peekThreadCount]
        cmp     ax, PEEK_MAX_THREADS
        jbe     done
        mov     ax, PEEK_MAX_THREADS
done:
        ret
PeekTreeThreadCount endp

; Return bounded dependency count AX (zero when selected identity is invalid).
PeekTreeDepCount proc near
        clr     ax
        tst     ds:[peekDetailsValid]
        jz      done
        mov     ax, ds:[peekDepCount]
        cmp     ax, PEEK_MAX_DEPS
        jbe     done
        mov     ax, PEEK_MAX_DEPS
done:
        ret
PeekTreeDepCount endp

; Native query-line adapter.  CX:DX = tree, BP = native visible item.
; Returns CF clear and description in peekTreeRow* fields. All registers
; preserved.  Native tree code allocates/owns the per-line VM cache.
PeekTreeDescribeRow proc near
        uses ax,bx,cx,dx,si,di,bp,es
        .enter
        call    PeekTreePage
        LONG jc invalid
        mov     ds:[peekTreePageIndex], ax
        mov     bx, cx
        mov     si, dx
        push    bx,si,bp
        mov     ax, MSG_GEN_DYNAMIC_LIST_GET_NUM_ITEMS
        call    PeekListCall
        pop     bx,si,bp
        cmp     bp, cx
        LONG jae invalid

        clr     ds:[peekTreeLineData].PTCL_level
        mov     cx, offset peekTreeLineData
        mov     dx, ds
        mov     ax, MSG_EXTUI_TREE_GET_LINE_ATTRS
        call    PeekListCall
        clr     ds:[peekTreeRowChildren]
        clr     ds:[peekTreeRowThread]
        clr     ds:[peekTreeRowLabel]
        mov     ax, ds:[peekTreeLineData].PTCL_level
        mov     ds:[peekTreeRowLevel], ax
        mov     di, ds:[peekTreePageIndex]
        mov     bp, ds:[peekTreeLineData].PTCL_index
        mov     bx, ds:[peekTreeLineData].PTCL_parent.low
        cmp     ax, 1
        jne     child

        ; A root row must be a child of the virtual root list.
        cmp     bx, 0ffffh
        LONG jne invalid
        cmp     ds:[peekTreeLineData].PTCL_parent.high, 0ffffh
        LONG jne invalid
        mov     bx, di
        shl     bx, 1
        cmp     bp, ds:[PeekTGRootCounts+bx]
        LONG jae invalid
        mov     ds:[peekTreeRowIndex], bp
        cmp     di, 2
        je      threadRoot
        cmp     di, 3
        je      depRoot
        tst     di
        jnz     groupedRoot
        cmp     bp, 4
        jae     summaryUsage

groupedRoot:
        mov     ax, di
        mov     bx, bp
        call    PeekTreeGroupAddress
        LONG jc invalid
        add     di, PT_KIND_GEN_GROUP
        mov     ds:[peekTreeRowKind], di
        mov     ax, ds:[bx].PTG_label
        mov     ds:[peekTreeRowLabel], ax
        mov     ax, ds:[bx].PTG_value
        mov     ds:[peekTreeRowIndex], ax
        mov     ax, ds:[bx].PTG_count
        jmp     storeCount

summaryUsage:
        ; These two Summary leaves share the current RAM and handle
        ; counters already sampled and formatted for the Memory tab.
        mov     ds:[peekTreeRowKind], PT_KIND_MEMORY
        clr     ax                      ; Memory row 0 is resident RAM
        cmp     bp, 4
        je      summaryField
        mov     ax, 12                  ; Memory row 12 is total handles
summaryField:
        mov     ds:[peekTreeRowIndex], ax
        jmp     success

threadRoot:
        mov     ds:[peekTreeRowKind], PT_KIND_THREADS
        call    PeekTreeThreadCount
        jmp     storeCount

depRoot:
        mov     ds:[peekTreeRowKind], PT_KIND_DEPENDENCY
        cmp     bp, 2
        LONG jne success
        call    PeekTreeDepCount
storeCount:
        mov     ds:[peekTreeRowChildren], ax
        jmp     success

child:
        cmp     ds:[peekTreeLineData].PTCL_parent.high, 0
        LONG jne invalid
        cmp     ax, 2
        jne     thirdLevel
        cmp     di, 2
        je      threadNode
        cmp     di, 3
        je      depChild

        ; Child row of a static property category.
        dec     bx
        mov     ax, di
        call    PeekTreeGroupAddress
        LONG jc invalid
        cmp     bp, ds:[bx].PTG_count
        LONG jae invalid
        ; Field indices fit in a byte; promote before storing the row.
        add     bp, ds:[bx].PTG_fields
        mov     bx, bp
        clr     ah
        mov     al, ds:[bx]
        mov     ds:[peekTreeRowIndex], ax
        mov     ds:[peekTreeRowKind], di
        jmp     success

threadNode:
        cmp     bx, 1
        jne     invalid
        cmp     bp, PEEK_MAX_THREADS
        jae     invalid
        mov     ds:[peekTreeRowThread], bp
        mov     ds:[peekTreeRowKind], PT_KIND_THREAD_NODE
        call    PeekTreeThreadCount
        cmp     bp, ax
        jae     success
        mov     ds:[peekTreeRowChildren], 5
        jmp     success

depChild:
        cmp     bx, 3
        jne     invalid
        cmp     bp, PEEK_MAX_DEPS
        jae     invalid
        add     bp, PEEK_DEP_SUMMARY_ROWS
        mov     ds:[peekTreeRowIndex], bp
        mov     ds:[peekTreeRowKind], PT_KIND_DEPENDENCY
        jmp     success

thirdLevel:
        cmp     ax, 3
        jne     invalid
        cmp     di, 2
        jne     invalid
        sub     bx, 100h
        cmp     bx, PEEK_MAX_THREADS
        jae     invalid
        cmp     bp, 5
        jae     invalid
        mov     ds:[peekTreeRowThread], bx
        mov     ds:[peekTreeRowIndex], bp
        mov     ds:[peekTreeRowKind], PT_KIND_THREAD
success:
        clc
        jmp     done
invalid:
        stc
done:
        .leave
        ret
PeekTreeDescribeRow endp

; CX = column 0 or 1; DS:SI = current PeekEntry or zero.
; Row description must have been acquired before formatting the cells.
; DX = ASCIIZ offset (borrowed buffer or static label).
PeekTreeFormatCell proc near
        uses ax,bx,cx,bp
        .enter
        mov     dx, offset peekUnavailable
        cmp     cx, 1
        LONG ja done
        mov     bp, ds:[peekTreeRowIndex]
        mov     ax, ds:[peekTreeRowKind]
        cmp     ax, PT_KIND_GENERAL
        je      general
        cmp     ax, PT_KIND_MEMORY
        je      memory
        cmp     ax, PT_KIND_DEPENDENCY
        je      dependency
        cmp     ax, PT_KIND_THREAD
        je      threadField
        cmp     ax, PT_KIND_THREADS
        je      threadsRoot
        cmp     ax, PT_KIND_THREAD_NODE
        je      threadNode

        ; Static category labels and optional representative values.
        tst     cx
        jnz     groupValue
        mov     dx, ds:[peekTreeRowLabel]
        jmp     done
groupValue:
        cmp     bp, 0ffffh
        jne     groupNotEmpty
        mov     dx, offset PeekTGEmpty
        jmp     done
groupNotEmpty:
        cmp     ax, PT_KIND_GEN_GROUP
        je      general
memory:
        call    PeekFormatMemoryCell
        jmp     done
general:
        call    PeekFormatGeneralCell
        jmp     done
dependency:
        call    PeekFormatDependencyCell
        jmp     done
threadField:
        tst     cx
        jnz     threadValue
        mov     bx, bp
        shl     bx, 1
        mov     dx, ds:[PeekTGThreadFields+bx]
        jmp     done
threadValue:
        mov     cx, bp
        inc     cx
        jmp     formatThread
threadNode:
        tst     cx
        jz      formatThread
        mov     cx, 5
formatThread:
        mov     bp, ds:[peekTreeRowThread]
        call    PeekFormatThreadCell
        jmp     done

threadsRoot:
        tst     cx
        jnz     threadsValue
        mov     dx, offset PeekTGThreads
        jmp     done
threadsValue:
        tst     si
        jz      done
        call    PeekFormatThreads
done:
        .leave
        ret
PeekTreeFormatCell endp

; Check that the target node still exists in the native cache, and get
; the number of currently attached descendants.  In particular do not
; hand an unknown nonroot identifier to NODE_ATTACHED or FINALIZE_DETACH:
; FIND_NODE returns 0xffff for both a missing row and the virtual root.
; BX:SI=tree, CX=index, DX:BP=cache.lo:cache.hi.  Success CF clear, DX
; descendant count, AX=visible node or 0xffff for the virtual root.
; A not-yet-built or empty tree may receive a root open, but never a
; nonroot open/close.  COUNT_SUB_ITEMS checks cacheArray itself; FIND_NODE
; does not, so query the root count before calling FIND_NODE.
PeekTreeFindVisibleNode proc near
        uses bx,cx,si,di,bp
        .enter
        push    bx,si,cx,dx,bp
        mov     cx, 0ffffh
        mov     ax, MSG_EXTUI_TREE_COUNT_SUB_ITEMS
        call    PeekListCall
        pop     bx,si,cx,dx,bp
        mov     di, dx
        or      di, bp
        jz      virtualRoot
        tst     ax
        jz      invalid
        push    bx,si
        mov     ax, MSG_EXTUI_TREE_FIND_NODE
        call    PeekListCall
        pop     bx,si
        cmp     ax, 0ffffh
        je      invalid
        push    ax
        mov     cx, ax
        mov     ax, MSG_EXTUI_TREE_COUNT_SUB_ITEMS
        call    PeekListCall
        mov     dx, ax
        pop     ax
        clc
        jmp     done
virtualRoot:
        mov     dx, ax
        mov     ax, 0ffffh
        clc
        jmp     done
invalid:
        stc
done:
        .leave
        ret
PeekTreeFindVisibleNode endp

; Native asynchronous ATTACH callback (Pascal C parameters).  Only honour
; explicit opens; the library also emits passive cascade notifications.
PeekTreeAttach method PeekProcessClass, MSG_PEEK_TREE_ATTACH
        test    ss:[bp].PTA_flags, EUITAF_ACTIVE_OPEN
        LONG jz done
        mov     cx, ss:[bp].PTA_tree.high
        mov     dx, ss:[bp].PTA_tree.low
        call    PeekTreePage
        LONG jc done
        mov     di, ax                  ; page
        mov     bx, ss:[bp].PTA_node.low
        mov     cx, ss:[bp].PTA_node.high
        mov     si, ss:[bp].PTA_index
        clr     ax                      ; child-cache identifier (low)
        clr     dx                      ; child-cache identifier (high)
        tst     cx
        jnz     rootChild
        tst     bx
        jnz     deeperChild
        tst     si
        LONG jnz done
        mov     bx, di
        shl     bx, 1
        mov     cx, ds:[PeekTGRootCounts+bx]
        mov     ax, 0ffffh
        mov     dx, ax
        jmp     attach

rootChild:
        ; Nonroot branch events belong to the currently inspected page.
        tst     ds:[pkInfoOpen]
        LONG jz done
        cmp     di, ds:[pkInfoTab]
        LONG jne done
        cmp     cx, 0ffffh
        LONG jne done
        cmp     bx, 0ffffh
        LONG jne done
        mov     bx, si
        cmp     di, 2
        je      attachThreads
        cmp     di, 3
        je      attachDeps

        mov     ax, di
        call    PeekTreeGroupAddress
        LONG jc done
        mov     cx, ds:[bx].PTG_count
        mov     ax, si
        inc     ax
        jmp     attach

attachThreads:
        tst     si
        jnz     done
        call    PeekTreeThreadCount
        mov     cx, ax
        mov     ax, 1
        jmp     attach

attachDeps:
        cmp     si, 2
        jne     done
        call    PeekTreeDepCount
        mov     cx, ax
        mov     ax, 3
        jmp     attach

deeperChild:
        tst     ds:[pkInfoOpen]
        LONG jz done
        cmp     di, ds:[pkInfoTab]
        LONG jne done
        cmp     di, 2
        jne     done
        cmp     bx, 1
        jne     done
        call    PeekTreeThreadCount
        cmp     si, ax
        jae     done
        mov     ax, si
        add     ax, 100h
        mov     cx, 5

attach:
        tst     cx
        jz      done
        ; Reject delayed opens for vanished or already-expanded nodes.
        ; Root build is allowed before the details dialog becomes visible.
        push    ax,cx,dx,bp
        mov     bx, ss:[bp].PTA_tree.high
        mov     si, ss:[bp].PTA_tree.low
        mov     cx, ss:[bp].PTA_index
        mov     dx, ss:[bp].PTA_node.low
        mov     bp, ss:[bp].PTA_node.high
        call    PeekTreeFindVisibleNode
        jc      rejectOpen
        tst     dx
        jnz     rejectOpen
        pop     ax,cx,dx,bp
        ; Construct NODE_ATTACHED(node, index, cache, count).
        ; Save incoming object BP and obtain target before pushing args.
        mov     bx, ss:[bp].PTA_tree.high
        mov     si, ss:[bp].PTA_tree.low
        push    ss:[bp].PTA_node.high
        push    ss:[bp].PTA_node.low
        push    ss:[bp].PTA_index
        push    dx
        push    ax
        push    cx
        mov     bp, sp
        mov     dx, size PeekTreeAttachedFrame
        mov     ax, MSG_EXTUI_TREE_NODE_ATTACHED
        mov     di, mask MF_CALL or mask MF_STACK
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size PeekTreeAttachedFrame
        jmp     done
rejectOpen:
        pop     ax,cx,dx,bp
done:
        ret
PeekTreeAttach endm

; The native method removes all cached descendants from its list/VM
; array. No per-branch memory owned by Peek needs to be released.
PeekTreeDetach method PeekProcessClass, MSG_PEEK_TREE_DETACH
        mov     cx, ss:[bp].PTD_tree.high
        mov     dx, ss:[bp].PTD_tree.low
        call    PeekTreePage
        jc      done
        mov     bx, cx
        mov     si, dx
        mov     cx, ss:[bp].PTD_index
        mov     dx, ss:[bp].PTD_node.low
        mov     bp, ss:[bp].PTD_node.high
        push    bx,si,cx,dx,bp
        call    PeekTreeFindVisibleNode
        jc      rejectClose
        tst     dx
        jz      rejectClose
        pop     bx,si,cx,dx,bp
        mov     ax, MSG_EXTUI_TREE_FINALIZE_DETACH
        call    PeekListCall
        jmp     done
rejectClose:
        pop     bx,si,cx,dx,bp
done:
        ret
PeekTreeDetach endm

PeekCode ends
