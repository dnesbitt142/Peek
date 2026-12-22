;
; SPDX-License-Identifier: Apache-2.0
;
;
; Selected-geode details. Included after peekStats.asm, in PeekCode.
; One fixed record plus a short dependency list, not one per geode.
; No GEOS object messages, allocations, locks on individual resource blocks
; or blocking operations inside any critical section.
;
; The resource table counts resources referenced by this geode, including
; shared resources owned by another geode. Memory category totals, on the
; other hand, use the same ownership rules as the main snapshot.
;

PEEK_MAX_DEPS = 24
PEEK_MAX_RESOURCE_SCAN = 4096

PeekDetail struct
    PD_type             word            ; raw GeodeAttrs
    PD_release          ReleaseNumber <>
    PD_protocol         ProtocolNumber <>
    PD_token            GeodeToken <>
    PD_parent           word
    PD_refs             word
    PD_imports          word            ; number of direct imports
    PD_resTotal         word
    PD_resResident      word
    PD_resSwapped       word
    PD_resDiscarded     word
    PD_fixed            word            ; resident paragraphs
    PD_movable          word            ; resident paragraphs
    PD_shared           word            ; resident and HF_SHARABLE
    PD_discardable      word            ; resident and HF_DISCARDABLE
    PD_discarded        word            ; discarded owned memory handles
    PD_discardedParas   word            ; their recorded logical paragraphs
    PD_memHandles       word
    PD_fileHandles      word
    PD_vmHandles        word
    PD_threadHandles    word
    PD_queueHandles     word
    PD_timerHandles     word
    PD_semHandles       word
    PD_eventHandles     word
    PD_otherHandles     word
    PD_overflow         word            ; bounded, invalid or saturated data
PeekDetail ends

CheckHack <size PeekDetail eq 66>
CheckHack <offset GH_geodeProtocol eq offset GH_geodeRelease + size ReleaseNumber>
CheckHack <offset PD_protocol eq offset PD_release + size ReleaseNumber>
CheckHack <(size GeodeToken and 1) eq 0>
CheckHack <size PeekDetail + 2 + PEEK_MAX_DEPS * 2 lt 128>

udata segment
peekDetail              PeekDetail <>
peekDepCount            word ?
peekDeps                word PEEK_MAX_DEPS dup (?)
udata ends

PeekCode segment resource

; One byte per non-memory signature F0..FF. Invalid/free signatures map
; to the other counter defensively, but PeekResolveOwner rejects them.
; Keep these slots tied to the native handle type enumeration.
CheckHack <SIG_RESERVATION eq 0f2h>
CheckHack <SIG_FREE eq 0f3h>
CheckHack <SIG_QUEUE eq 0f4h>
CheckHack <SIG_TIMER eq 0f6h>
CheckHack <SIG_EVENT_DATA eq 0f7h>
CheckHack <SIG_EVENT_STACK eq 0f8h>
CheckHack <SIG_EVENT_REG eq 0f9h>
CheckHack <SIG_SAVED_BLOCK eq 0fah>
CheckHack <SIG_SEMAPHORE eq 0fbh>
CheckHack <SIG_VM eq 0fch>
CheckHack <SIG_FILE eq 0fdh>
CheckHack <SIG_THREAD eq 0feh>
CheckHack <offset PD_otherHandles lt 256>
PeekDetailCounters label byte
        byte offset PD_otherHandles, offset PD_otherHandles
        byte offset PD_otherHandles, offset PD_otherHandles
        byte offset PD_queueHandles, offset PD_otherHandles
        byte offset PD_timerHandles, offset PD_eventHandles
        byte offset PD_eventHandles, offset PD_eventHandles
        byte offset PD_otherHandles, offset PD_semHandles
        byte offset PD_vmHandles, offset PD_fileHandles
        byte offset PD_threadHandles, offset PD_otherHandles

;
; DS = dgroup. Preserve all registers. Use even-sized structure storage.
;
; Clear counters and invalidate dependency rows before refreshing selection.
PeekDetailReset proc near
    uses ax, cx, di, es
    .enter
        segmov  es, ds, ax
        clr     ax
        cld
        mov     di, offset peekDetail
        mov     cx, (size PeekDetail) / 2
        rep     stosw
        mov     ds:[peekDepCount], ax
        ; Dependency entries past peekDepCount are never read; overwrite
        ; only the visible entries when collecting the next detail.
    .leave
        ret
PeekDetailReset endp

;
; BX = selected geode handle, ES = its locked core, DS = dgroup.
; GeodeForEach owns the geode semaphore; the locked core cannot move.
; The actual handle size bounds table reads. Handles may point to shared
; resources, so do not reject them simply because HM_owner differs.
; Release heap semaphore before the caller's subsequent thread scan.
;
PeekDetailCollectCore proc near
    uses ax, bx, cx, dx, si, di, bp, es
    .enter
        mov     ax, es:[GH_geodeAttr]
        mov     ds:[peekDetail].PD_type, ax
        mov     ax, es:[GH_geodeRefCount]
        mov     ds:[peekDetail].PD_refs, ax
        mov     ax, es:[GH_parentProcess]
        mov     ds:[peekDetail].PD_parent, ax
        mov     ax, es:[GH_libCount]
        mov     ds:[peekDetail].PD_imports, ax
        mov     ax, es:[GH_resCount]
        mov     ds:[peekDetail].PD_resTotal, ax

        ; Both source spans are checked at assembly time; temporarily
        ; exchange source/destination segment registers for REP MOVSW.
        push    ds,es
        mov     ax, ds
        segmov  ds, es
        mov     es, ax
        cld
        mov     si, offset GH_geodeRelease
        mov     di, offset peekDetail + PD_release
        mov     cx, (size ReleaseNumber + size ProtocolNumber) / 2
        rep     movsw
        mov     si, offset GH_geodeToken
        mov     di, offset peekDetail + PD_token
        mov     cx, (size GeodeToken) / 2
        rep     movsw
        pop     ds,es

        ; SWAT's pcore likewise treats the resource table as sizes, not
        ; handles, until the geode has initialized. Never follow those
        ; sizes as though they were handles.
        test    ds:[peekDetail].PD_type, mask GA_GEODE_INITIALIZED
        jnz     lockHeap
        mov     ds:[peekDetail].PD_overflow, 1
        jmp     done
lockHeap:
        call    MemGrabHeap
        mov     dx, es                  ; original core segment
        mov     es, ds:[peekTableSegment]
        mov     si, bx
        call    PeekValidHandle
        LONG jnc badCore
        cmp     es:[si].HG_type, SIG_NON_MEM
        LONG jae badCore
        cmp     es:[si].HM_addr, dx
        LONG jne badCore
        mov     bp, es:[si].HM_size
        cmp     bp, 1000h
        LONG ja badCore
        jb      convertSize
        ; Core blocks must fit in a segment. Conservatively bound the
        ; largest possible byte span without 16-bit size wrap.
        mov     bp, 0ffffh
        jmp     haveSize
convertSize:
        mov     cl, 4
        shl     bp, cl
haveSize:
        cmp     bp, size GeodeHeader
        LONG jb badCore
        mov     es, dx

    ; Direct dependency table (not extra/transitive imports).
        mov     cx, ds:[peekDetail].PD_imports
        jcxz    resources
        mov     di, es:[GH_libOffset]
        call    PeekDetailCheckTable
        jnc     badDeps
        cmp     cx, PEEK_MAX_DEPS
        jbe     depsFit
        mov     ds:[peekDetail].PD_overflow, 1
        mov     cx, PEEK_MAX_DEPS
depsFit:
        mov     ds:[peekDepCount], cx
        mov     bx, offset peekDeps
copyDeps:
        mov     ax, es:[di]
        ; Keep the recorded ID for display. It is never dereferenced
        ; by the UI; the current snapshot is used to resolve its name.
        mov     ds:[bx], ax
        mov     si, ax
        call    PeekValidHandle
        jnc     badDep
        mov     es, ds:[peekTableSegment]
        cmp     es:[si].HG_type, SIG_NON_MEM
        jae     badDep
        cmp     es:[si].HM_owner, si
        jne     badDep
        jmp     nextDep
badDep:
        mov     ds:[peekDetail].PD_overflow, 1
nextDep:
        mov     es, dx
        add     di, 2
        add     bx, 2
        loop    copyDeps
        jmp     resources
badDeps:
        mov     ds:[peekDetail].PD_overflow, 1

resources:
        mov     cx, ds:[peekDetail].PD_resTotal
        LONG jcxz unlockHeap
        mov     di, es:[GH_resHandleOff]
        call    PeekDetailCheckTable
        LONG jnc badCore
        cmp     cx, PEEK_MAX_RESOURCE_SCAN
        jbe     startResources
        mov     ds:[peekDetail].PD_overflow, 1
        mov     cx, PEEK_MAX_RESOURCE_SCAN
startResources:
        ; Keep contexts switchable between small batches, as in the
        ; existing handle-table scan. The heap semaphore holds residency
        ; stable and the geode semaphore keeps the resource table live.
batch:
        call    SysEnterCritical
        mov     bp, 32
oneResource:
        mov     es, dx
        mov     si, es:[di]
        call    PeekBlockObserveResource
        add     di, 2
        call    PeekValidHandle
        jnc     badResource
        mov     es, ds:[peekTableSegment]
        cmp     es:[si].HG_type, SIG_NON_MEM
        jae     badResource
        tst     es:[si].HM_owner
        jz      badResource
        tst     es:[si].HM_addr
        jnz     resident
        test    es:[si].HM_flags, mask HF_SWAPPED
        jnz     swapped
        test    es:[si].HM_flags, mask HF_DISCARDED
        jz      badResource
        inc     ds:[peekDetail].PD_resDiscarded
        jmp     nextResource
swapped:
        inc     ds:[peekDetail].PD_resSwapped
        jmp     nextResource
resident:
        inc     ds:[peekDetail].PD_resResident
        jmp     nextResource
badResource:
        ; Do not fabricate a residency state for a missing/invalid handle.
        mov     ds:[peekDetail].PD_overflow, 1
nextResource:
        dec     cx
        jz      finishBatch
        dec     bp
        jnz     oneResource
        call    SysExitCritical
        jmp     batch
finishBatch:
        call    SysExitCritical
        jmp     unlockHeap
badCore:
        mov     ds:[peekDetail].PD_overflow, 1
unlockHeap:
        call    MemReleaseHeap
done:
    .leave
        ret
PeekDetailCollectCore endp

;
; Validate a word table at DI of CX words, with core byte bound BP.
; Carry set iff the table fits entirely after the core's common header.
; Count/offset additions checked explicitly, without multiplying past FFFF.
; AX is scratch; DI, CX and BP unchanged.
;
PeekDetailCheckTable proc near
        ; Process core tables are beyond their larger process header.
        cmp     di, size GeodeHeader
        jb      bad
        test    ds:[peekDetail].PD_type, mask GA_PROCESS
        jz      afterHeader
        cmp     di, size ProcessHeader
        jb      bad
afterHeader:
        cmp     di, bp
        ja      bad
        mov     ax, bp
        sub     ax, di
        shr     ax, 1
        cmp     cx, ax
        ja      bad
        stc
        ret
bad:
        clc
        ret
PeekDetailCheckTable endp

;
; Account current handle from the existing selected-geode thread scan.
; ES = handle table, BX = handle, DS = dgroup, heap semaphore held
; and context switches inhibited by caller. No register result.
; Only handle types with a verified owner layout are attributable.
; Event records use the same bounded owner resolution as main view.
;
PeekDetailAccountHandle proc near
    uses ax, si, di
    .enter
        mov     al, es:[bx].HG_type
        cmp     al, SIG_NON_MEM
        jb      memory
        ; Memory Display does not use non-memory handle totals.
        cmp     ds:[pkInfoTab], 4
        LONG je done
        jmp     resolve
memory:
        ; Common hot path: an ordinary selected-owned memory block.
        mov     ax, es:[bx].HM_owner
        tst     ax
        LONG jz done
        cmp     ax, ds:[peekSelectedPID]
        je      memCount
resolve:
        call    PeekResolveOwner
        tst     ax
        LONG jz done
        cmp     ax, ds:[peekSelectedPID]
        LONG jne done
        mov     al, es:[bx].HG_type
        cmp     al, SIG_NON_MEM
        jb      memCount
        ; Only verified signatures survive the ownership resolver.
        ; Translate a non-memory signature into its detail counter.
        clr     ah
        mov     si, ax
        mov     al, cs:[PeekDetailCounters + si - SIG_NON_MEM]
        mov     di, ax
        inc     {word} ds:[peekDetail][di]
        jmp     done
memCount:
        inc     ds:[peekDetail].PD_memHandles
        ; Fake physical-address gaps are not usable memory.
        cmp     es:[bx].HM_owner, handle geos
        jne     realMem
        cmp     es:[bx].HM_otherInfo, FAKE_BLOCK_CODE
        je      done
realMem:
        ; Collect only while the Memory Display tab is being inspected.
        ; The existing owner-filtered handle sweep already holds the heap.
        cmp     ds:[pkInfoTab], 4
        jne     accountSize
        call    PeekMapRecord
        jmp     done
accountSize:
        mov     ax, es:[bx].HM_size
        tst     es:[bx].HM_addr
        jnz     resident
        ; A discarded block retains its last/allocated logical HM_size
        ; in paragraphs (Kernel Heap FreeBlockData and AllocateBlock).
        ; This is not resident RAM or swap usage.
        test    es:[bx].HM_flags, mask HF_DISCARDED
        jz      done
        inc     ds:[peekDetail].PD_discarded
        mov     di, offset peekDetail + PD_discardedParas
        call    PeekDetailAddParas
        jmp     done
resident:
        mov     di, offset peekDetail + PD_fixed
        test    es:[bx].HM_flags, mask HF_FIXED
        jnz     fixedOrMovable
        mov     di, offset peekDetail + PD_movable
fixedOrMovable:
        call    PeekDetailAddParas
        test    es:[bx].HM_flags, mask HF_SHARABLE
        jz      discardable
        mov     di, offset peekDetail + PD_shared
        call    PeekDetailAddParas
discardable:
        test    es:[bx].HM_flags, mask HF_DISCARDABLE
        jz      done
        mov     di, offset peekDetail + PD_discardable
        call    PeekDetailAddParas
done:
    .leave
        ret
PeekDetailAccountHandle endp

;
; Add paragraphs AX to word at DS:DI; saturate and record overflow.
;
PeekDetailAddParas proc near
        add     ds:[di], ax
        jnc     done
        mov     {word} ds:[di], 0ffffh
        mov     ds:[peekDetail].PD_overflow, 1
done:
        ret
PeekDetailAddParas endp

PeekCode ends
