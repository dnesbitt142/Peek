;
; SPDX-License-Identifier: Apache-2.0
;
	; Peek snapshot backend for real-mode PC/GEOS.
	;
	; Uses the native GeodeForEach enumeration, as Performance Meters does,
	; and its handle-table/heap interfaces. No writes to kernel structures.
	; Include after sysstats.def, Internal/heapInt.def, Internal/geodeStr.def
	; and thread.def. Fixed buffers are bounded with explicit overflow flags.
	;
	; All memory amounts are paragraphs (16 bytes). Usage is the scheduler's
	; recent-CPU score, NOT a percentage. Shared memory charged to its owner.

include Internal/interrup.def

PEEK_MAX_ENTRIES = 96
PEEK_MAX_THREADS = 24
PEEK_HASH_MASK = 254     ; 128 word slots, power of 2
PEEK_MAX_PENDING = 64    ; bounded event links per selected thread
PEEK_PENDING_UNKNOWN = 0ffffh

PeekEntry struct
    PE_pid          word
    PE_serial       word
    PE_firstThread  word    ; ProcInfo, another identity check
    PE_attrs        word
    PE_name         char 9 dup(?)
    PE_historyMatched byte  ; cleared with snapshot, set during history pass
    PE_threads      word
    PE_memParas     word
    PE_fixedParas   word    ; resident paragraphs with HF_FIXED
    PE_lockedParas  word
    PE_swapParas    word
    PE_handles      word
    PE_files        word
    PE_usage        word    ; saturated sum, nonzero is recent activity
PeekEntry ends

PeekThread struct
    PT_handle       word
    PT_priority     byte    ; base priority
    PT_usage        byte
    PT_queue        word
    PT_curPriority  byte    ; current scheduler priority
    PT_reserved     byte    ; keep following word aligned; use PT_usage for activity
    PT_pending      word    ; pending queue events or PEEK_PENDING_UNKNOWN
PeekThread ends

; System-wide snapshot, independent of row ownership and the 96-geode cap.
; RAM counts are resident heap paragraphs; handles include all used slots.
PeekSystemSummary struct
    PSS_memUsed      word
    PSS_memFixed     word
    PSS_memAvailable word
    PSS_memTotal     word
    PSS_handleUsed   word
    PSS_handleFixed  word
    PSS_handleAvail  word
    PSS_handleTotal  word
PeekSystemSummary ends

CheckHack <size HandleMem eq 16>
CheckHack <size PeekEntry eq 34>
CheckHack <size PeekThread eq 10>
CheckHack <PEEK_MAX_ENTRIES lt 128>
; Bound the census allocation.
CheckHack <size PeekEntry * PEEK_MAX_ENTRIES + size PeekThread * PEEK_MAX_THREADS + 256 + 64 le 4096>

idata segment
peekEntryCount          word    0
peekEntriesOverflow     byte    0
peekSnapshotValid       byte    0
peekThreadCount         word    0
peekThreadsOverflow     byte    0
peekDetailsValid        byte    0
peekNextEntry           word    0
peekTableStart          word    0
peekTableEnd            word    0
peekTableSegment        word    0
peekSelectedPID         word    0
peekSelectedSerial      word    0
peekSelectedThread      word    0
peekScanCore            word    0
idata ends

; Large zero-only scratch arrays belong in dgroup BSS. The kernel
; zero-initializes udata at load; no stored zero bytes in the geode.
udata segment
peekEntries             PeekEntry PEEK_MAX_ENTRIES dup (<>)
; peekThreads shares map-prior storage declared in peekMemoryMap.asm.
	; Cache owner -> offset of PeekEntry, never kernel-owned pointers.
peekOwners              word    128 dup (?)
peekSummary             PeekSystemSummary <>
peekSummaryShown        PeekSystemSummary <>
udata ends

PeekCode segment resource

	;
	; Refresh all rows. ds = dgroup. Preserve all registers.
	; GeodeForEach keeps the geode list stable. Do the handle scan while
	; still inside its final callback so that no listed geode can vanish.
	;
PeekRefreshSnapshot proc far
	uses ax, bx, cx, dx, si, di, bp, es
	.enter
		mov	ds:[peekEntryCount], 0
		mov	ds:[peekSnapshotValid], 0
		mov	ds:[peekEntriesOverflow], 0
		mov	ds:[peekNextEntry], offset peekEntries
		segmov	es, ds, ax
		mov	di, offset peekEntries
		mov	cx, (size PeekEntry * PEEK_MAX_ENTRIES) / 2
		clr	ax
		cld
		rep	stosw
		mov	di, offset peekOwners
		mov	cx, 128
		rep	stosw
		mov	di, offset peekSummary
		mov	cx, size PeekSystemSummary / 2
		rep	stosw

		call	PeekGetTable
		jnc	done
		mov	ds:[peekSnapshotValid], 1
		call	PeekSwapMapBegin
		clr	bx
		mov	dx, ds
		mov	di, cs
		mov	si, offset PeekCollectGeode
		call	GeodeForEach
done:
	.leave
		ret
PeekRefreshSnapshot endp

	;
	; GeodeForEach callback. bx = geode, es = locked core, dx = dgroup.
	; Save Swat serial (may be zero) and initial thread. Permanent
	; geode names have eight bytes, space padded, not necessarily NUL.
	;
PeekCollectGeode proc far
		mov	ds, dx
		call	PeekSwapMapObserve
		cmp	ds:[peekEntryCount], PEEK_MAX_ENTRIES
		jae	overflow
		mov	di, ds:[peekNextEntry]
		mov	ds:[di].PE_pid, bx
		mov	ax, es:[GH_geodeSerial]
		mov	ds:[di].PE_serial, ax
		mov	ax, es:[GH_geodeAttr]
		mov	ds:[di].PE_attrs, ax
		test	ax, mask GA_PROCESS
		jz	notProcess
		push	bx
		call	ProcInfo
		mov	ds:[di].PE_firstThread, bx
		pop	bx
notProcess:
		push	cx, di
		lea	di, ds:[di].PE_name
		mov	si, offset GH_geodeName
		mov	cx, 8
copyName:
		mov	al, es:[si]
		mov	ds:[di], al
		inc	si
		inc	di
		loop	copyName
		mov	cx, 8
trimName:
		dec	di
		cmp	{byte}ds:[di], ' '
		jne	nameDone
		mov	{byte}ds:[di], 0
		loop	trimName
nameDone:
		pop	cx, di
		mov	ax, bx
		call	PeekInsertOwner
		add	ds:[peekNextEntry], size PeekEntry
		inc	ds:[peekEntryCount]
		jmp	checkLast
overflow:
		mov	ds:[peekEntriesOverflow], 1
checkLast:
		tst	es:[GH_nextGeode]
		jnz	done
	; All rows are known. The geode semaphore remains held.
		mov	ds:[peekScanCore], bx
		call	PeekScanHandles
done:
		clc
		ret
PeekCollectGeode endp

	;
	; Insert entry at DI under handle AX into the 128-slot owner table.
	;
PeekInsertOwner proc near
	uses bx, cx
	.enter
		mov	bx, ax
		mov	cl, 3
		shr	bx, cl
		and	bx, PEEK_HASH_MASK
probe:
		tst	ds:[peekOwners][bx]
		jz	put
		add	bx, 2
		and	bx, PEEK_HASH_MASK
		jmp	probe
put:
		mov	ds:[peekOwners][bx], di
	.leave
		ret
PeekInsertOwner endp

	;
	; Look up owner AX. DI = row offset or zero. At most 96 of 128 slots
	; are occupied, so the linear probe always terminates. ATTENTION: 75%
	; maximum load; more collisions at capacity than the former 256 slots.
	;
PeekFindOwner proc near
	uses bx, cx
	.enter
		mov	bx, ax
		mov	cl, 3
		shr	bx, cl
		and	bx, PEEK_HASH_MASK
probe:
		mov	di, ds:[peekOwners][bx]
		tst	di
		jz	done
		cmp	ds:[di].PE_pid, ax
		je	done
		add	bx, 2
		and	bx, PEEK_HASH_MASK
		jmp	probe
done:
	.leave
		ret
PeekFindOwner endp

	;
	; Read the real-mode internal table bounds. Carry set if usable.
	; SGIT_LAST_HANDLE is the first offset past the table.
	;
PeekGetTable proc near
	uses ax, dx
	.enter
		mov	ax, SGIT_HANDLE_TABLE_SEGMENT
		call	SysGetInfo
		mov	ds:[peekTableSegment], ax
		tst	ax
		jz	bad
		mov	ax, SGIT_HANDLE_TABLE_START
		call	SysGetInfo
		mov	ds:[peekTableStart], ax
		tst	ax
		jz	bad
		test	ax, size HandleMem - 1
		jnz	bad
		mov	ax, SGIT_LAST_HANDLE
		call	SysGetInfo
		mov	ds:[peekTableEnd], ax
		test	ax, size HandleMem - 1
		jnz	bad
		cmp	ax, ds:[peekTableStart]
		jbe	bad
		stc
		jmp	done
bad:
		clc
done:
	.leave
		ret
PeekGetTable endp

	;
	; Validate an offset in SI before following a VM/file/event reference.
	; Carry set only when aligned and within the actual table.
	;
PeekValidHandle proc near
		test	si, size HandleMem - 1
		jnz	invalid
		cmp	si, ds:[peekTableStart]
		jb	invalid
		cmp	si, ds:[peekTableEnd]
		jae	invalid
		stc
		ret
invalid:
		clc
		ret
PeekValidHandle endp

	;
	; Resolve VM handle SI to the file's owner. AX = owner, or zero.
	; ES points at handle table. Validate both links before reading.
	;
PeekVMOwner proc near
	uses si
	.enter
		clr	ax
		call	PeekValidHandle
		jnc	done
		cmp	es:[si].HG_type, SIG_VM
		jne	done
		mov	si, es:[si].HVM_fileHandle
		call	PeekValidHandle
		jnc	done
		cmp	es:[si].HG_type, SIG_FILE
		jne	done
		mov	ax, es:[si].HG_owner
done:
	.leave
		ret
PeekVMOwner endp

	;
	; Resolve actual recorded event owner from HE_next (low nibble holds
	; caller bits). For event-data handles follow a bounded chain. Pending
	; queue events have no direct geode owner and stay unattributed.
	;
PeekEventOwner proc near
	uses si, cx
	.enter
		clr	ax
		mov	si, bx
		mov	cx, 16
again:
		cmp	es:[si].HG_type, SIG_EVENT_DATA
		jne	atEvent
		mov	si, es:[si].HED_next
		call	PeekValidHandle
		jnc	done
		loop	again
		jmp	done
atEvent:
		cmp	es:[si].HG_type, SIG_EVENT_STACK
		je	recorded
		cmp	es:[si].HG_type, SIG_EVENT_REG
		jne	done
recorded:
		mov	ax, es:[si].HE_next
		and	ax, 0fff0h
done:
	.leave
		ret
PeekEventOwner endp

	;
	; Scan handle table (one pass). Heap semaphore keeps memory handles
	; consistent. Prevent thread switches in short batches (32 handles),
	; but allow hardware interrupts. A timer ISR can still update fields;
	; this is an observational snapshot, not an exact atomic census.
	; No blocking calls, allocations or UI inside the critical section.
	; ATTENTION: this is an internal, real-mode implementation, matching
	; the architecture of Performance Meters, not a protected-mode API.
	;
PeekScanHandles proc near
	uses ax, bx, cx, dx, si, di, bp, es
	.enter
		call	MemGrabHeap
		mov	es, ds:[peekTableSegment]
		mov	bx, ds:[peekTableStart]
batch:
		call	SysEnterCritical
		mov	cx, 32
next:
		call	PeekAccountHandle
		add	bx, size HandleMem
		cmp	bx, ds:[peekTableEnd]
		jae	finish
		loop	next
		call	SysExitCritical
		jmp	batch
finish:
	; Use the kernel's free-slot count, including handles used for free
	; heap blocks. Sample it before leaving the final critical batch.
		mov	ax, SGIT_NUMBER_OF_FREE_HANDLES
		call	SysGetInfo
		mov	ds:[peekSummary].PSS_handleAvail, ax
		mov	ax, ds:[peekTableEnd]
		sub	ax, ds:[peekTableStart]
		mov	cl, 4
		shr	ax, cl
		mov	ds:[peekSummary].PSS_handleTotal, ax
		sub	ax, ds:[peekSummary].PSS_handleAvail
		mov	ds:[peekSummary].PSS_handleUsed, ax
		mov	ax, ds:[peekSummary].PSS_memUsed
		add	ax, ds:[peekSummary].PSS_memAvailable
		mov	ds:[peekSummary].PSS_memTotal, ax
		call	SysExitCritical
		call	MemReleaseHeap
	.leave
		ret
PeekScanHandles endp

	;
	; Resolve the owner of a validated handle BX in ES: the same ownership
	; rules apply to the main census and the selected-geode details. Read
	; only the verified layouts and bounded VM/event links. AX = owner
	; or zero; SI scratch; preserve remaining registers.
	;
PeekResolveOwner proc near
		mov	al, es:[bx].HG_type
		cmp	al, SIG_FREE
		je	unknown
		cmp	al, SIG_NON_MEM
		jb	memory
		cmp	al, SIG_VM
		je	vmFile
		cmp	al, SIG_EVENT_DATA
		je	event
		cmp	al, SIG_EVENT_STACK
		je	event
		cmp	al, SIG_EVENT_REG
		je	event
	; Only types with a verified HG_owner layout.
		cmp	al, SIG_RESERVATION
		je	direct
		cmp	al, SIG_QUEUE
		je	direct
		cmp	al, SIG_TIMER
		je	direct
		cmp	al, SIG_SAVED_BLOCK
		je	direct
		cmp	al, SIG_SEMAPHORE
		je	direct
		cmp	al, SIG_FILE
		je	direct
		cmp	al, SIG_THREAD
		jne	unknown
direct:
		mov	ax, es:[bx].HG_owner
		ret
vmFile:
		mov	si, bx
		jmp	PeekVMOwner
event:
		jmp	PeekEventOwner
memory:
		mov	ax, es:[bx].HM_owner
		tst	ax
		jz	done
		mov	si, ax
		call	PeekValidHandle
		jnc	done            ; e.g. kernel special owner
		cmp	es:[si].HG_type, SIG_VM
		jne	done
		jmp	PeekVMOwner
unknown:
		clr	ax
done:
		ret
PeekResolveOwner endp

	;
	; Account one handle, preserving BX (entry offset in kernel table).
	; Only identified owner records receive counts.
	;
PeekAccountHandle proc near
	; Count real physical heap space even if the owner has no visible
	; census row. Ignore non-memory, nonresident and fake gap blocks.
	; Free heap blocks have an allocated handle but no memory owner.
		cmp	es:[bx].HG_type, SIG_NON_MEM
		jae	owner
		tst	es:[bx].HM_addr
		jz	owner
		cmp	es:[bx].HM_owner, handle geos
		jne	realHeap
		cmp	es:[bx].HM_otherInfo, FAKE_BLOCK_CODE
		je	owner
realHeap:
		mov	ax, es:[bx].HM_size
		tst	es:[bx].HM_owner
		jnz	used
		add	ds:[peekSummary].PSS_memAvailable, ax
		ret
used:
		add	ds:[peekSummary].PSS_memUsed, ax
		test	es:[bx].HM_flags, mask HF_FIXED
		jz	owner
		add	ds:[peekSummary].PSS_memFixed, ax
		inc	ds:[peekSummary].PSS_handleFixed
owner:
		call	PeekResolveOwner
		tst	ax
		LONG	jz      done
		call	PeekFindOwner
		tst	di
		LONG	jz      done
		inc	ds:[di].PE_handles
		mov	al, es:[bx].HG_type
		cmp	al, SIG_NON_MEM
		jb	memCount
		cmp	al, SIG_THREAD
		je	threadCount
		cmp	al, SIG_FILE
		jne	done
		inc	ds:[di].PE_files
		ret
threadCount:
		inc	ds:[di].PE_threads
		clr	ax
		mov	al, es:[bx].HT_cpuUsage
		tst	al
		jz	done
		add	ds:[di].PE_usage, ax
		jnc	done
		mov	ds:[di].PE_usage, 0ffffh
		ret
memCount:
	; Fake gap blocks consume handles but not usable physical RAM.
		cmp	es:[bx].HM_owner, handle geos
		jne	realMem
		cmp	es:[bx].HM_otherInfo, FAKE_BLOCK_CODE
		je	done
realMem:
		mov	ax, es:[bx].HM_size
		tst	es:[bx].HM_addr
		jnz	resident
		test	es:[bx].HM_flags, mask HF_SWAPPED
		jz	done
		add	ds:[di].PE_swapParas, ax
		jnc	done
		mov	ds:[di].PE_swapParas, 0ffffh
		ret
resident:
		add	ds:[di].PE_memParas, ax
		jnc	testFixed
		mov	ds:[di].PE_memParas, 0ffffh
testFixed:
	; Same definition as More Information: only resident HF_FIXED blocks.
		test	es:[bx].HM_flags, mask HF_FIXED
		jz	testLocked
		add	ds:[di].PE_fixedParas, ax
		jnc	testLocked
		mov	ds:[di].PE_fixedParas, 0ffffh
testLocked:
		tst	es:[bx].HM_lockCount
		jz	done
	; Do not count our own transient lock on the last core block.
		cmp	bx, ds:[peekScanCore]
		jne	addLocked
		cmp	es:[bx].HM_lockCount, 1
		je	done
addLocked:
		add	ds:[di].PE_lockedParas, ax
		jnc	done
		mov	ds:[di].PE_lockedParas, 0ffffh
done:
		ret
PeekAccountHandle endp

	;
	; Refresh thread rows for a selected PID. BX = PID, CX = serial,
	; SI = expected process first thread (0 for non-process).
	; ds = dgroup. All registers preserved. peekDetailsValid distinguishes
	; a still-loaded geode without threads from an expired selection.
	;
PeekRefreshThreads proc far
	uses ax, bx, cx, dx, si, di, bp, es
	.enter
		mov	ds:[peekSelectedPID], bx
		mov	ds:[peekSelectedSerial], cx
		mov	ds:[peekSelectedThread], si
		mov	ds:[peekThreadCount], 0
		mov	ds:[peekThreadsOverflow], 0
		mov	ds:[peekDetailsValid], 0
		call	PeekDetailReset
		call	PeekGetTable
		jnc	done
		clr	bx
		mov	dx, ds
		mov	di, cs
		mov	si, offset PeekCollectThreads
		call	GeodeForEach
done:
	.leave
		ret
PeekRefreshThreads endp

	;
	; Only inspect threads while the selected geode still exists and has
	; the same serial ID. A stale PID is never followed directly.
	;
PeekCollectThreads proc far
		mov	ds, dx
		cmp	bx, ds:[peekSelectedPID]
		jne	continue
		mov	ax, es:[GH_geodeSerial]
		cmp	ax, ds:[peekSelectedSerial]
		jne	stop
		test	es:[GH_geodeAttr], mask GA_PROCESS
		jz	nonProcess
		push	bx
		call	ProcInfo
		cmp	bx, ds:[peekSelectedThread]
		pop	bx
		jne	stop
		jmp	valid
nonProcess:
		tst	ds:[peekSelectedThread]
		jnz	stop
valid:
		mov	ds:[peekDetailsValid], 1
		; Map-only updates need the resource table only while the
		; block inspector is open (to resolve its resource number).
		cmp	ds:[pkInfoTab], 4
		jne	collectCore
		tst	ds:[peekBlockInfoOpen]
		jz	scan
collectCore:
		call	PeekDetailCollectCore
scan:
		call	PeekScanThreads
stop:
		stc
		ret
continue:
		clc
		ret
PeekCollectThreads endp

	;
	; Scan selected-geode handles in bounded batches and populate thread
	; rows only outside Memory Display. Preserve all registers.
	;
PeekScanThreads proc near
	uses ax, bx, cx, dx, si, di, bp, es
	.enter
		call	MemGrabHeap
		mov	es, ds:[peekTableSegment]
		mov	bx, ds:[peekTableStart]
		mov	di, offset peekThreads
batch:
		call	SysEnterCritical
		mov	cx, 32
next:
		call	PeekDetailAccountHandle
		; No thread rows or event-queue walks on Memory Display.
		cmp	ds:[pkInfoTab], 4
		je	advance
		cmp	es:[bx].HG_type, SIG_THREAD
		jne	advance
		mov	ax, es:[bx].HT_owner
		cmp	ax, ds:[peekSelectedPID]
		jne	advance
		cmp	ds:[peekThreadCount], PEEK_MAX_THREADS
		jae	full
		mov	ds:[di].PT_handle, bx
		mov	al, es:[bx].HT_basePriority
		mov	ds:[di].PT_priority, al
		mov	al, es:[bx].HT_cpuUsage
		mov	ds:[di].PT_usage, al
		mov	al, es:[bx].HT_curPriority
		mov	ds:[di].PT_curPriority, al
		mov	ax, es:[bx].HT_eventQueue
		mov	ds:[di].PT_queue, ax
		call	PeekPendingCount
		mov	ds:[di].PT_pending, ax
		add	di, size PeekThread
		inc	ds:[peekThreadCount]
		jmp	advance
full:
		mov	ds:[peekThreadsOverflow], 1
advance:
		add	bx, size HandleMem
		cmp	bx, ds:[peekTableEnd]
		jae	done
		loop	next
		call	SysExitCritical
		jmp	batch
done:
		call	SysExitCritical
		call	MemReleaseHeap
	.leave
		ret
PeekScanThreads endp

	;
	; Count a selected thread's pending events, not its scheduler state.
	; BX = validated thread handle, AX = its queue. ES = handle table,
	; DS = dgroup. Returns AX = count, or PEEK_PENDING_UNKNOWN if no
	; queue, ownership mismatches, incomplete sample or too many events.
	; The heap and thread switching are locked by our caller. Hardware
	; interrupts are still enabled, so verify HQ_counter before accepting
	; the sample. Kernel QueuePostMessage and QueueGetMessage change it
	; when linking/unlinking; HE_next's low nibble holds caller bits.
	; Kernel also uses identical HT_nextQThread links for run and wait
	; queues: unlike SWAT we don't have the private runQueue symbol, so
	; PT_usage deliberately represents recent CPU activity only.
	;
PeekPendingCount proc near
	uses bx, cx, dx, si, di, bp
	.enter
		mov	si, ax
		call	PeekValidHandle
		jnc	unknown
		cmp	es:[si].HG_type, SIG_QUEUE
		jne	unknown
		cmp	es:[si].HQ_thread, bx
		jne	unknown
		mov	dx, es:[bx].HT_owner
		cmp	es:[si].HQ_owner, dx
		jne	unknown
		mov	bp, si
		mov	dx, es:[bp].HQ_counter
		mov	di, es:[bp].HQ_backPtr
		mov	si, es:[bp].HQ_frontPtr
		clr	cx
		tst	si
		jnz	next
		tst	di
		jnz	unknown
		jmp	checkVersion
next:
		call	PeekValidHandle
		jnc	unknown
		cmp	es:[si].HG_type, SIG_EVENT_REG
		je	event
		cmp	es:[si].HG_type, SIG_EVENT_STACK
		jne	unknown
event:
		inc	cx
		mov	ax, es:[si].HE_next
		and	ax, 0fff0h
		jz	last
		cmp	cx, PEEK_MAX_PENDING
		jae	unknown
		cmp	si, di
		je	unknown
		mov	si, ax
		jmp	next
last:
		cmp	si, di
		jne	unknown
checkVersion:
		cmp	dx, es:[bp].HQ_counter
		jne	unknown
		mov	ax, cx
		jmp	done
unknown:
		mov	ax, PEEK_PENDING_UNKNOWN
done:
	.leave
		ret
PeekPendingCount endp

PeekCode ends
