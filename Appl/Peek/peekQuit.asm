;
; SPDX-License-Identifier: Apache-2.0
;
	; Peek: ordinary quit and native transparent-detach termination.
	; Never destroy threads or unload kernel, drivers, libraries or shell.
	; Transparent detach bypasses normal QUIT consent but still needs
	; dispatch. It is an internal GEOS UI mechanism and can save state.
	; Kernel/UI teardown owns resource cleanup; never free foreign handles.
	;
	; PeekQuitRisk: BX = geode, CX = initial thread, DS:SI = permanent name
	; (NUL-terminated, up to 8 characters), returns AX:
	;   0 = normal application with a live quit route
	;   1 = known system/shared component or potentially essential shell
	;   2 = stale, unsupported, or cannot verify a normal quit route
	; This is a conservative classification, not a guarantee of safety.
	;
	; PeekTerminateRisk: same inputs/results for the direct DETACH route.
	; PeekRequestQuit / PeekRequestTerminate: same inputs, CF clear on
	; successful queueing, CF set for refusal/error. Registers preserved.
	;
	; ATTENTION: ordinary GEOS handles can be reused. Matching the geode,
	; main thread and permanent name is a conservative check, not a
	; kernel-generated lifetime identifier. The confirmation identity
	; must be copied before displaying the confirmation dialog.

PeekCode segment resource

; Standard native question, created via the specific UI (no simulated
; question icon or separate dialog object). DS:SI = selected PE row.
; AX = 0 ask to quit, 1 terminate.
; Returns AX = IC_YES on explicit OK, IC_DISMISS or IC_NULL otherwise.
; Caller has already captured identity and tested the live quit route.
; Preserve other general registers.
PeekAskEndProcess proc near
        uses bx, cx, dx, si, di, bp, ds, es
        .enter
        push    ax
        call    PeekLookupName
        mov     dx, bx
        mov     cx, ds
        GetResourceHandleNS PeekDialogStrings, bx
        call    MemLock
        pop     si
        jc      noDialog
        mov     es, ax
        tst     si
        mov     si, offset PeekEndQuestion
        jz      gotQuestion
        mov     si, offset PeekTerminateQuestion
gotQuestion:
        mov     si, es:[si]
        mov     ax, (CDT_QUESTION shl offset CDBF_DIALOG_TYPE) or (GIT_MULTIPLE_RESPONSE shl offset CDBF_INTERACTION_TYPE) or mask CDBF_DESTRUCTIVE_ACTION
        call    PeekEndDialog
        jmp     short done
noDialog:
        mov     ax, IC_NULL
done:
        .leave
        ret
PeekAskEndProcess endp

; Shared native two-reply dialog. AX = dialog flags, BX = the locked
; dialog string resource, ES:SI = prompt, CX:DX = optional first arg.
; UserStandardDialog consumes its stack parameter frame. Returns AX =
; the user's reply, releasing the resource lock before return.
PeekEndDialog proc near
        sub     sp, size StandardDialogParams
        mov     bp, sp
        mov     ss:[bp].SDP_customFlags, ax
        mov     ss:[bp].SDP_customString.segment, es
        mov     ss:[bp].SDP_customString.offset, si
        mov     ss:[bp].SDP_stringArg1.segment, cx
        mov     ss:[bp].SDP_stringArg1.offset, dx
        movdw   ss:[bp].SDP_stringArg2, 0
        mov     ss:[bp].SDP_customTriggers.segment, cs
        mov     ss:[bp].SDP_customTriggers.offset, offset PeekEndReplies
        movdw   ss:[bp].SDP_helpContext, 0
        call    UserStandardDialog
        call    MemUnlock
        ret
PeekEndDialog endp

; The native specific UI adds HINT_DEFAULT_FOCUS to the second reply
; when CDBF_DESTRUCTIVE_ACTION is set and the first is IC_YES. Its
; reply-bar ordering is handled by the selected specific UI. Escape/Cancel
; and any system-induced dismissal are never permission to issue a quit.
PeekEndReplies label StandardDialogResponseTriggerTable
        word 2
        StandardDialogResponseTriggerEntry <PeekEndOKMoniker, IC_YES>
        StandardDialogResponseTriggerEntry <PeekEndCancelMoniker, IC_DISMISS>

	; Inspect whether a normal quit request may safely be queued. AX = risk.
PeekQuitRisk proc near
	uses bx, cx, dx, si, di, bp, ds, es
	.enter
		mov	di, offset PeekQuitFind
		call	PeekQuitInspect
	.leave
		ret
PeekQuitRisk endp

	; Revalidate and queue the ordinary quit request; CF on refusal/failure.
PeekRequestQuit proc near
	uses ax, bx, cx, dx, si, di, bp, ds, es
	.enter
		mov	di, offset PeekQuitSendCallback
		call	PeekQuitInspect
		tst	ax
		jz	done
		stc
done:
	.leave
		ret
PeekRequestQuit endp

	; Inspect whether the native forced-detach route is available. AX = risk.
PeekTerminateRisk proc near
	uses bx, cx, dx, si, di, bp, ds, es
	.enter
		mov	di, offset PeekTerminateFind
		call	PeekQuitInspect
	.leave
		ret
PeekTerminateRisk endp

	; Revalidate and queue native transparent detach; CF on refusal/failure.
PeekRequestTerminate proc near
	uses ax, bx, cx, dx, si, di, bp, ds, es
	.enter
		mov	di, offset PeekTerminateSendCallback
		call	PeekQuitInspect
		tst	ax
		jz	done
		stc
done:
	.leave
		ret
PeekRequestTerminate endp


	;
	; Enumerate from the live geode list, never a possibly stale handle.
	; GeodeForEach holds the geode semaphore and locks each core.
	;
PeekQuitInspect proc near
		tst	bx
		jz	invalid
		mov	ax, bx
		clr	bx
		mov	dx, ds
		push	bp
		mov	bp, si
		mov	si, di
		mov	di, cs
		call	GeodeForEach
		pop	bp
		jc	done
invalid:
		mov	ax, 2
done:
		ret
PeekQuitInspect endp

	;
	; Known candidates for essential desktop/startup roles. Also protect
	; all system, library and driver geodes, irrespective of their names.
	; "manager" is protected even when it is not currently the shell.
	; Names from FileMgrs/GeoManager, Launcher and Startup .gp files.
	;
peekQuitCriticalNames char "manager ", "launcher", "welcome "
	char "bstartup", "istartup", "jstartup", "rstart  ", "spool   "
	char "trayapps", "firstrun", "isdesk  "
peekQuitCriticalEnd label byte

	; Check the locked core in ES against the conservative protected name list.
	; Returns CF set on a matching 8-character case-insensitive name.
PeekKnownCritical proc near
	uses cx, si, di, ds
	.enter
		mov	ax, cs
		mov	ds, ax
		mov	si, offset peekQuitCriticalNames
		mov	cx, (offset peekQuitCriticalEnd - offset peekQuitCriticalNames) / 8
		cld
nextName:
		push	si, cx
		mov	di, offset GH_geodeName
		mov	cx, 8
knownCompare:
		mov	al, es:[di]
		cmp	al, 'A'
		jb	knownChar
		cmp	al, 'Z'
		ja	knownChar
		or	al, 20h
knownChar:
		cmp	al, ds:[si]
		jne	nextEntry
		inc	si
		inc	di
		loop	knownCompare
		pop	si, cx
		jmp	short known
nextEntry:
		pop	si, cx
		add	si, 8
		loop	nextName
		clc
		jmp	short done
known:
		stc
done:
	.leave
		ret
PeekKnownCritical endp


	;
	; BX geode, BP first thread, DS handle table, ES locked core,
	; CX/DX handle bounds. No context switch is possible here.
	; Return CF set unless a live, owned process event queue and a
	; resident GenProcessClass descendant can be verified.
	;
PeekCheckDetachRoute proc near
	uses ax, bx, cx, dx, si, di, bp, ds, es
	.enter
		mov	di, ds:[bp].HT_eventQueue
		test	di, 15
		LONG jnz	reject
		cmp	di, cx
		LONG jb	reject
		cmp	di, dx
		LONG jae	reject
		cmp	ds:[di].HQ_handleSig, SIG_QUEUE
		LONG jne	reject
		cmp	ds:[di].HQ_thread, bp
		LONG jne	reject
		cmp	ds:[di].HQ_owner, bx
		LONG jne	reject

	; The loader installs the process's class pointer in the TPD at
	; the start of resource 1 (dgroup). Verify this is still resident,
	; belongs to this geode and identifies the expected first thread.
		cmp	es:[GH_resCount], 2
		jb	reject
		mov	di, es:[GH_resHandleOff]
		mov	di, es:[di][2]
		test	di, 15
		jnz	reject
		cmp	di, cx
		jb	reject
		cmp	di, dx
		jae	reject
		cmp	ds:[di].HG_type, SIG_NON_MEM
		jae	reject
		cmp	ds:[di].HM_owner, bx
		jne	reject
		cmp	ds:[di].HM_size, (size ThreadPrivateData + 15) / 16
		jb	reject
		mov	ax, ds:[di].HM_addr
		tst	ax
		jz	reject
		mov	es, ax
		cmp	es:[TPD_blockHandle], di
		jne	reject
		cmp	es:[TPD_processHandle], bx
		jne	reject
		cmp	es:[TPD_threadHandle], bp
		jne	reject
		cmp	es:[TPD_classPointer].segment, 0
		je	reject
		les	di, es:[TPD_classPointer]
		mov	ax, segment GenProcessClass
		mov	ds, ax
		mov	si, offset GenProcessClass
		call	ObjIsClassADescendant
		cmc
		jmp	short done
reject:
		stc
done:
	.leave
		ret
PeekCheckDetachRoute endp

	;
	; AX: selected geode, CX: first thread, DX:BP: expected name.
	; BX: enumerated geode, ES: locked core. Preserve BX for GeodeForEach.
	; Carry set stops enumeration; AX=0/1/2 is the result.
	;
PeekQuitFind proc far
		clr	si			; inspect only
		jmp	short compare
PeekQuitSendCallback label far
		mov	si, 1			; normal quit
		jmp	short compare
PeekTerminateFind label far
		mov	si, 2			; inspect native detach route
		jmp	short compare
PeekTerminateSendCallback label far
		mov	si, 3			; direct detach
compare:
		cmp	bx, ax
		je	found
		clc
		ret

found:
		push	si			; retain mode

	; A trimmed snapshot name is NUL terminated, the core is space padded.
		mov	ds, dx
		mov	di, bp
		mov	si, offset GH_geodeName
		mov	bp, cx			; saved first thread
		mov	cx, 8
nameLoop:
		mov	al, ds:[di]
		tst	al
		jnz	nameChar
		mov	al, ' '
		jmp	short compareName
nameChar:
		inc	di
compareName:
		cmp	al, es:[si]
		LONG jne	rejected
		inc	si
		loop	nameLoop

		mov	ax, es:[GH_geodeAttr]
		test	ax, mask GA_SYSTEM or mask GA_DRIVER or mask GA_LIBRARY
		LONG jnz	knownRisk
		mov	ax, SGIT_UI_PROCESS
		call	SysGetInfo
		cmp	ax, bx
		LONG je	knownRisk
		call	PeekKnownCritical
		LONG jc	knownRisk
		push	bx
		call	GeodeGetProcessHandle
		mov	ax, bx
		pop	bx
		cmp	ax, bx
		LONG je	rejected

	; Do not assume arbitrary procedural/background threads implement
	; GenApplication quit. A background application with GA_APPLICATION
	; and a live application object can still pass these same tests.
		mov	ax, es:[GH_geodeAttr]
		and	ax, mask GA_PROCESS or mask GA_APPLICATION or mask GA_GEODE_INITIALIZED
		cmp	ax, mask GA_PROCESS or mask GA_APPLICATION or mask GA_GEODE_INITIALIZED
		LONG jne	rejected
		tst	bp
		LONG jz	rejected

	; No context switch between validating handles and queuing the
	; request. No heap locks, remote calls, resource loads or waits.
	; ObjMessage is allowed at interrupt level; the low-handle flag
	; refuses queueing if handles are running out.
		call	SysEnterCritical
		mov	ax, SGIT_HANDLE_TABLE_SEGMENT
		call	SysGetInfo
		mov	ds, ax
		mov	ax, SGIT_HANDLE_TABLE_START
		call	SysGetInfo
		mov	cx, ax
		mov	ax, SGIT_LAST_HANDLE
		call	SysGetInfo
		mov	dx, ax

	; Revalidate the initial thread and the app object's executing thread.
		cmp	ds:[bx].HM_otherInfo, bp
		LONG jne	criticalReject
		mov	di, bp
		test	di, 15
		LONG jnz	criticalReject
		cmp	di, cx
		LONG jb	criticalReject
		cmp	di, dx
		LONG jae	criticalReject
		cmp	ds:[di].HT_handleSig, SIG_THREAD
		LONG jne	criticalReject
		cmp	ds:[di].HT_owner, bx
		LONG jne	criticalReject

	; Direct termination also requires the first thread's queue and a
	; GenProcessClass descendant (whose detach handler cleans up the UI).
		pop	ax
		push	ax
		test	ax, 2
		jz	checkAppObject
		call	PeekCheckDetachRoute
		LONG jc	criticalReject
checkAppObject:
		mov	si, es:[PH_appObject].chunk
		tst	si
		LONG jz	criticalReject
		mov	di, es:[PH_appObject].handle
		test	di, 15
		LONG jnz	criticalReject
		cmp	di, cx
		LONG jb	criticalReject
		cmp	di, dx
		LONG jae	criticalReject
		cmp	di, bx
		LONG je	criticalReject
		cmp	ds:[di].HG_type, SIG_NON_MEM
		LONG jae	criticalReject
		cmp	ds:[di].HM_owner, bx
		LONG jne	criticalReject
		mov	di, ds:[di].HM_otherInfo
		test	di, 15
		jnz	criticalReject
		cmp	di, cx
		jb	criticalReject
		cmp	di, dx
		jae	criticalReject
		cmp	ds:[di].HT_handleSig, SIG_THREAD
		jne	criticalReject
		cmp	ds:[di].HT_owner, bx
		jne	criticalReject
		mov	bp, di
		mov	di, ds:[di].HT_eventQueue
		test	di, 15
		jnz	criticalReject
		cmp	di, cx
		jb	criticalReject
		cmp	di, dx
		jae	criticalReject
		cmp	ds:[di].HQ_handleSig, SIG_QUEUE
		jne	criticalReject
		cmp	ds:[di].HQ_thread, bp
		jne	criticalReject

		pop	si			; inspect/send and quit/terminate bits
		test	si, 1
		jz	verified
	; Ordinary quit is vetoable. Both routes queue to the verified app
	; object, avoiding target calls while the geode list is locked.
		mov	ax, MSG_META_QUIT
		mov	di, mask MF_FORCE_QUEUE or mask MF_CAN_DISCARD_IF_DESPERATE
		test	si, 2
		jz	sendAction

	; Queue the native transparent-detach entry point so the app thread
	; establishes AS_TRANSPARENT_DETACHING before its process receives
	; MSG_META_DETACH. This avoids the EC fatal error from a direct
	; detach outside shutdown; it skips normal quit negotiation, may
	; preserve state, and cannot act while the dispatcher is blocked.
		mov	ax, MSG_META_TRANSPARENT_DETACH
		or	di, mask MF_CHECK_DUPLICATE
sendAction:
		push	bx
		mov	bx, es:[PH_appObject].handle
		mov	si, es:[PH_appObject].chunk
		clr	cx, dx, bp
		call	ObjMessage
		pop	bx
queued:
		tst	di
		jz	verified
		mov	ax, 2			; queueing failed
		jmp	short doneCritical
verified:
		clr	ax
doneCritical:
		call	SysExitCritical
		stc
		ret

criticalReject:
		call	SysExitCritical
rejected:
		pop	si
		mov	ax, 2
		stc
		ret
knownRisk:
		pop	si
		mov	ax, 1
		stc
		ret
PeekQuitFind endp

PeekCode ends
