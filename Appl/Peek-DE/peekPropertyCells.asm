;
; SPDX-License-Identifier: Apache-2.0
;
; Property and value formatters for the native detail tables.
; DS:SI = selected PeekEntry (zero if absent), BP = row, CX = column.
; DS:DX = borrowed ASCIIZ string; other registers preserved.
; No allocations and no separate buffers for the table cells.

PeekPCGeneralRow struct
    PCG_label word
    PCG_value word
PeekPCGeneralRow ends

PeekPCMemoryRow struct
    PCM_label word
    PCM_field byte                     ; structure member offsets < 256
    PCM_kind byte                      ; format/source flags in low byte
PeekPCMemoryRow ends

PEEK_PCM_KB      = 1
PEEK_PCM_DETAIL  = 2
PEEK_PCM_HISTORY = 4
PEEK_PCM_TOTAL   = 8

PEEK_GENERAL_ROWS = 13
PEEK_MEMORY_ROWS  = 27

idata segment
PeekPCPID           byte "PID",0
PeekPCName          byte "Name",0
PeekPCStatus        byte "Status",0
PeekPCType          byte "Geode-Typ",0
PeekPCRelease       byte "Version",0
PeekPCProtocol      byte "Protokoll",0
PeekPCToken         byte "Token",0
PeekPCManufacturer  byte "Hersteller",0
PeekPCAge           byte "Beobachtetes Alter",0
PeekPCCPU           byte "CPU-Wert zuletzt",0
PeekPCFiles         byte "Offene Dateien",0
PeekPCQuit          byte "Beenden",0
PeekPCTerminate     byte "Zwangsbeenden",0
PeekPCAbsent        byte "(nicht mehr geladen)",0

PeekPCRAM           byte "Residentes RAM",0
PeekPCLocked        byte "Gesperrtes RAM",0
PeekPCSwap          byte "Swap",0
PeekPCPeakRAM       byte "RAM-Spitze",0
PeekPCPeakTotal     byte "Spitze RAM + Swap",0
PeekPCPeakHandles   byte "Handle-Spitze",0
PeekPCFixed         byte "Fester RAM",0
PeekPCMovable       byte "Bewegliches RAM",0
PeekPCSharable      byte "Teilbares RAM",0
PeekPCDiscardable   byte "Verwerfbares RAM",0
PeekPCDiscarded     byte "Verworfene Bl", 9Ah, "cke",0
PeekPCLogical       byte "Logische Gr", 9Ah, 0A7h, "e verworfen",0
PeekPCHandles       byte "Handles gesamt",0
PeekPCMemHandles    byte "Speicher-Handles",0
PeekPCFileHandles   byte "Datei-Handles",0
PeekPCVMHandles     byte "VM-Handles",0
PeekPCThreadHandles byte "Thread-Handles",0
PeekPCQueueHandles  byte "Warteschlangen-Handles",0
PeekPCTimerHandles  byte "Timer-Handles",0
PeekPCSemHandles    byte "Semaphor-Handles",0
PeekPCEventHandles  byte "Ereignis-Handles",0
PeekPCOtherHandles  byte "Andere Handles",0
PeekPCResRAM        byte "Residente Ressourcen",0
PeekPCResSwap       byte "Ausgelagerte Ressourcen",0
PeekPCResDiscarded  byte "Verworfene Ressourcen",0
PeekPCResTotal      byte "Ressourcen gesamt",0
PeekPCLowestRAM     byte "Niedrigstes RAM",0

idata ends

PeekCode segment resource

; Immutable descriptors share already-loaded code instead of consuming
; 160 bytes of fixed dgroup RAM. Labels themselves remain DS offsets;
; formatter addresses are near offsets in the current code segment.
PeekPCGeneralRows PeekPCGeneralRow <offset PeekPCPID, offset PeekFormatPID>
    PeekPCGeneralRow <offset PeekPCName, offset PeekFormatName>
    PeekPCGeneralRow <offset PeekPCStatus, offset PeekFormatState>
    PeekPCGeneralRow <offset PeekPCType, offset PeekFormatType>
    PeekPCGeneralRow <offset PeekPCRelease, offset PeekPCValueRelease>
    PeekPCGeneralRow <offset PeekPCProtocol, offset PeekPCValueProtocol>
    PeekPCGeneralRow <offset PeekPCToken, offset PeekPCValueToken>
    PeekPCGeneralRow <offset PeekPCManufacturer, offset PeekPCValueManufacturer>
    PeekPCGeneralRow <offset PeekPCAge, offset PeekFormatAge>
    PeekPCGeneralRow <offset PeekPCCPU, offset PeekFormatCPU>
    PeekPCGeneralRow <offset PeekPCFiles, offset PeekFormatDisk>
    PeekPCGeneralRow <offset PeekPCQuit, offset PeekPCValueQuit>
    PeekPCGeneralRow <offset PeekPCTerminate, offset PeekPCValueTerminate>
PeekPCGeneralEnd label byte

; Label, field offset, and source/format flags in the required row order.
PeekPCMemoryRows PeekPCMemoryRow <offset PeekPCRAM, offset PE_memParas, PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCLocked, offset PE_lockedParas, PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCSwap, offset PE_swapParas, PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCPeakRAM, offset PH_ram, PEEK_PCM_HISTORY or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCPeakTotal, offset PH_total, PEEK_PCM_HISTORY or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCPeakHandles, offset PH_handles, PEEK_PCM_HISTORY>
    PeekPCMemoryRow <offset PeekPCFixed, offset PD_fixed, PEEK_PCM_DETAIL or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCMovable, offset PD_movable, PEEK_PCM_DETAIL or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCSharable, offset PD_shared, PEEK_PCM_DETAIL or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCDiscardable, offset PD_discardable, PEEK_PCM_DETAIL or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCDiscarded, offset PD_discarded, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCLogical, offset PD_discardedParas, PEEK_PCM_DETAIL or PEEK_PCM_KB>
    PeekPCMemoryRow <offset PeekPCHandles, offset PE_handles, 0>
    PeekPCMemoryRow <offset PeekPCMemHandles, offset PD_memHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCFileHandles, offset PD_fileHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCVMHandles, offset PD_vmHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCThreadHandles, offset PD_threadHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCQueueHandles, offset PD_queueHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCTimerHandles, offset PD_timerHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCSemHandles, offset PD_semHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCEventHandles, offset PD_eventHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCOtherHandles, offset PD_otherHandles, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCResRAM, offset PD_resResident, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCResSwap, offset PD_resSwapped, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCResDiscarded, offset PD_resDiscarded, PEEK_PCM_DETAIL>
    PeekPCMemoryRow <offset PeekPCResTotal, offset PD_resTotal, PEEK_PCM_DETAIL or PEEK_PCM_TOTAL>
    PeekPCMemoryRow <offset PeekPCLowestRAM, offset PH_lowRAM, PEEK_PCM_HISTORY or PEEK_PCM_KB>
PeekPCMemoryEnd label byte

CheckHack <size PeekPCGeneralRow eq 4>
CheckHack <size PeekPCMemoryRow eq 4>
CheckHack <size PeekEntry lt 256>
CheckHack <size PeekDetail lt 256>
CheckHack <size PeekHistoryRecord lt 256>
CheckHack <(PEEK_PCM_KB or PEEK_PCM_DETAIL or PEEK_PCM_HISTORY or PEEK_PCM_TOTAL) lt 256>
CheckHack <(offset PeekPCGeneralEnd-offset PeekPCGeneralRows) eq PEEK_GENERAL_ROWS * size PeekPCGeneralRow>
CheckHack <(offset PeekPCMemoryEnd-offset PeekPCMemoryRows) eq PEEK_MEMORY_ROWS * size PeekPCMemoryRow>

; Select a Summary property or value by row BP and column CX. Return DS:DX.
PeekFormatGeneralCell proc near
	uses bx
	.enter
		mov	dx, offset peekUnavailable
		cmp	bp, PEEK_GENERAL_ROWS
		jae	done
		mov	bx, bp
		shl	bx, 1
		shl	bx, 1
		tst	cx
		jnz	value
		mov	dx, cs:[PeekPCGeneralRows+bx].PCG_label
		jmp	done
value:
		cmp	cx, 1
		jne	done
		tst	si
		jnz	available
		cmp	bp, 1
		jne	done
		mov	dx, offset PeekPCAbsent
		jmp	done
available:
		mov	bx, cs:[PeekPCGeneralRows+bx].PCG_value
		call	bx
done:
	.leave
		ret
PeekFormatGeneralCell endp

; Format values directly; the native table supplies property names.
; Format the four release-number components as dotted decimal (DS:DX).
PeekPCValueRelease proc near
		PeekTextBegin
		PeekDTWord ds:[peekDetail].PD_release.RN_major
		PeekDTChar '.'
		PeekDTWord ds:[peekDetail].PD_release.RN_minor
		PeekDTChar '.'
		PeekDTWord ds:[peekDetail].PD_release.RN_change
		PeekDTChar '.'
		PeekDTWord ds:[peekDetail].PD_release.RN_engineering
		PeekTextEnd
PeekPCValueRelease endp

; Format the protocol major/minor components as dotted decimal (DS:DX).
PeekPCValueProtocol proc near
		PeekTextBegin
		PeekDTWord ds:[peekDetail].PD_protocol.PN_major
		PeekDTChar '.'
		PeekDTWord ds:[peekDetail].PD_protocol.PN_minor
		PeekTextEnd
PeekPCValueProtocol endp

; Format printable token characters; replace control characters. Return DS:DX.
PeekPCValueToken proc near
		PeekTextBegin
		mov	si, offset peekDetail + offset PD_token + offset GT_chars
		mov	cx, TOKEN_CHARS_LENGTH
nextByte:
		lodsb
		cmp	al, 32
		jb	unknown
		cmp	al, 126
		jbe	writeByte
unknown:
		mov	al, '?'
writeByte:
		stosb
		loop	nextByte
		PeekTextEnd
PeekPCValueToken endp

; Format the selected geode token manufacturer ID. Return DS:DX.
PeekPCValueManufacturer proc near
		PeekTextBegin
		PeekDTWord ds:[peekDetail].PD_token.GT_manufID
		PeekTextEnd
PeekPCValueManufacturer endp

; Return the current cached orderly-quit eligibility text in DS:DX.
PeekPCValueQuit proc near
		mov	dx, ds:[peekInfoQuitValue]
		tst	dx
		jnz	done
		mov	dx, offset peekUnavailable
done:
		ret
PeekPCValueQuit endp

; Return the current cached Force Quit eligibility text in DS:DX.
PeekPCValueTerminate proc near
		mov	dx, ds:[peekInfoTerminateValue]
		tst	dx
		jnz	done
		mov	dx, offset peekUnavailable
done:
		ret
PeekPCValueTerminate endp

; Resolve a Memory property to its snapshot, detail or history value. Return DS:DX.
PeekFormatMemoryCell proc near
	uses ax,bx,cx,si
	.enter
		mov	dx, offset peekUnavailable
		cmp	bp, PEEK_MEMORY_ROWS
		jae	done
		; Four-byte packed descriptors, two shifts without multiplication.
		mov	bx, bp
		shl	bx, 1
		shl	bx, 1
		tst	cx
		jnz	value
		mov	dx, cs:[PeekPCMemoryRows+bx].PCM_label
		jmp	done
value:
		cmp	cx, 1
		jne	done
		tst	si
		jz	done
		clr	ch
		mov	cl, cs:[PeekPCMemoryRows+bx].PCM_kind
		test	cx, PEEK_PCM_DETAIL
		jz	notDetail
		mov	si, offset peekDetail
		jmp	getField
notDetail:
		test	cx, PEEK_PCM_HISTORY
		jz	getField
		push	bx
		call	PeekHistoryFind
		mov	si, bx
		pop	bx
		tst	si
		jz	done
getField:
		clr	ah
		mov	al, cs:[PeekPCMemoryRows+bx].PCM_field
		add	si, ax
		mov	ax, ds:[si]
		call	PeekPCMemoryValue
done:
	.leave
		ret
PeekFormatMemoryCell endp

; AX = observed number, CX = format flags. A resource classification may
; be incomplete or the counters saturated; retain the existing disclosure.
PeekPCMemoryValue proc near
		PeekTextBegin
		test	cx, PEEK_PCM_KB
		jz	wordValue
		call	PeekAppendKB
		jmp	done
wordValue:
		call	PeekAppendWord
		test	cx, PEEK_PCM_TOTAL
		jz	done
		tst	ds:[peekDetail].PD_overflow
		jnz	partial
		mov	ax, ds:[peekDetail].PD_resResident
		add	ax, ds:[peekDetail].PD_resSwapped
		jc	partial
		add	ax, ds:[peekDetail].PD_resDiscarded
		jc	partial
		cmp	ax, ds:[peekDetail].PD_resTotal
		je	done
partial:
		PeekDTText PeekDTLimited
done:
		PeekTextEnd
PeekPCMemoryValue endp

PeekCode ends
