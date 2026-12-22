;
; SPDX-License-Identifier: Apache-2.0
;
;
; Native menu preferences. The INI is authoritative, not saved UI state.
; A missing or malformed boolean defaults to false (horizontal / safe).
;

idata segment
peekGraphVertical     byte 0
peekForceQuitEnabled  byte 0
idata ends

PeekCode segment resource

peekIniCategory char "peek",0
peekVerticalKey char "verticalMemoryGraphs",0
peekForceQuitKey char "enableForceQuit",0

; DX = key string in CS. Return 0 or 1, CF on missing/invalid value.
PeekReadPreference proc near
		push	ds
		segmov	ds, cs, cx
		mov	si, offset peekIniCategory
		call	InitFileReadBoolean
		pop	ds
		jc	missing
		and	ax, 1
		ret
missing:
		clr	ax
		stc
		ret
PeekReadPreference endp

; Write both settings together, including defaults on first launch.
PeekSaveSettings proc near
		push	ds
		clr	ax
		mov	al, ds:[peekForceQuitEnabled]
		push	ax
		mov	al, ds:[peekGraphVertical]
		segmov	ds, cs, cx
		mov	si, offset peekIniCategory
		mov	dx, offset peekVerticalKey
		call	InitFileWriteBoolean
		pop	ax
		mov	dx, offset peekForceQuitKey
		call	InitFileWriteBoolean
		call	InitFileCommit
		pop	ds
		ret
PeekSaveSettings endp

; Read both preferences, persist missing defaults, and synchronise UI.
PeekSettingsInit proc near
		mov	dx, offset peekVerticalKey
		call	PeekReadPreference
		mov	ds:[peekGraphVertical], al
		pushf
		mov	dx, offset peekForceQuitKey
		call	PeekReadPreference
		mov	ds:[peekForceQuitEnabled], al
		pop	bx
		jc	saveDefaults
		test	bl, 1		; carry from first read
		jz	sync
saveDefaults:
		call	PeekSaveSettings
sync:
		clr	cx, dx
		mov	cl, ds:[peekGraphVertical]
		mov	ax, MSG_GEN_ITEM_GROUP_SET_SINGLE_SELECTION
		PeekUI	PeekGraphOrientationChoices
		call	PeekSyncForceQuitCheck
		call	PeekSyncForceQuitButton
		ret
PeekSettingsInit endp

; Reflect the saved Force Quit permission in the native Options checkbox.
PeekSyncForceQuitCheck proc near
		clr	cx, dx
		mov	cl, ds:[peekForceQuitEnabled]
		mov	ax, MSG_GEN_BOOLEAN_GROUP_SET_GROUP_STATE
		PeekUI	PeekForceQuitChoices
		ret
PeekSyncForceQuitCheck endp

; Show or hide the Force Quit button to match the persisted permission.
PeekSyncForceQuitButton proc near
		tst	ds:[peekForceQuitEnabled]
		mov	ax, MSG_GEN_SET_NOT_USABLE
		jz	setState
		mov	ax, MSG_GEN_SET_USABLE
setState:
		mov	dl, VUM_NOW
		PeekUI	PeekTerminateButton
		ret
PeekSyncForceQuitButton endp

; Handle exclusive graph-orientation selection (CX = 0 horizontal or
; 1 vertical), persist it, and redraw the active graph if visible.
PeekGraphOrientation method PeekProcessClass, MSG_PEEK_GRAPH_ORIENTATION
		tst	ds:[peekClosing]
		jnz	done
		cmp	cx, 1
		ja	done
		cmp	cl, ds:[peekGraphVertical]
		je	done
		mov	ds:[peekGraphVertical], cl
		call	PeekSaveSettings
		call	PeekGraphReset
		tst	ds:[pkInfoOpen]
		jz	done
		cmp	ds:[pkInfoTab], 4
		jne	done
		tst	ds:[peekMapMode]
		jz	done
		call	PeekRefreshMap
done:
		ret
PeekGraphOrientation endm

; Handle Options checkbox state (CX bit 0). Enable only after explicit
; warning confirmation; persist and restore actual UI state otherwise.
PeekForceQuitOption method PeekProcessClass, MSG_PEEK_FORCE_QUIT_OPTION
		tst	ds:[peekClosing]
		jnz	done
		and	cx, 1
		cmp	cl, ds:[peekForceQuitEnabled]
		je	sync
		tst	cl
		jz	changed

	; Only explicit OK can grant permission. Escape, Enter on the
	; default Cancel, closing the dialog and allocation failure deny it.
		call	PeekWarnForceQuit
		tst	ds:[peekClosing]
		jnz	done
		cmp	ax, IC_YES
		jne	sync
		mov	cl, 1
changed:
		mov	ds:[peekForceQuitEnabled], cl
		call	PeekSaveSettings
		call	PeekUpdateButtons
		call	PeekSyncForceQuitButton
sync:
		call	PeekSyncForceQuitCheck
done:
		ret
PeekForceQuitOption endm

; Standard native warning, sharing the target-confirmation reply table.
; Its destructive-action flag makes the Cancel reply the default.
; Returns AX = IC_YES, IC_DISMISS, or IC_NULL on failure. Uses the same
; PeekEndDialog helper and reply table as target-specific confirmation.
PeekWarnForceQuit proc near
	uses bx, si, bp, es
	.enter
		GetResourceHandleNS PeekDialogStrings, bx
		call	MemLock
		jc	failed
		mov	es, ax
		mov	si, offset PeekEnableForceQuitWarning
		mov	si, es:[si]
		mov	ax, (CDT_WARNING shl offset CDBF_DIALOG_TYPE) or (GIT_MULTIPLE_RESPONSE shl offset CDBF_INTERACTION_TYPE) or mask CDBF_DESTRUCTIVE_ACTION
		clr	cx, dx
		call	PeekEndDialog
		jmp	short done
failed:
		mov	ax, IC_NULL
done:
	.leave
		ret
PeekWarnForceQuit endp

PeekCode ends
