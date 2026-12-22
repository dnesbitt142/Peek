;
; SPDX-License-Identifier: Apache-2.0
;
	; Registered swap-driver lookup for the Memory Display.
	; MemGetSwapDriverInfo gives opaque IDs equal to HSM_swapDriver.
	; Driver strategy pointers identify the driver; speed/order do not.
	; Never call a strategy or access a driver's private swap map.

include Internal/swapDr.def

PEEK_TIER_CONV = 0
PEEK_TIER_UPPER = 1
PEEK_TIER_EMS = 2
PEEK_TIER_EXT = 3
PEEK_TIER_DISK = 4
PEEK_TIER_OTHER = 5
PEEK_TIER_DISCARD = 6
PEEK_TIER_NONE = 255

	; ATTENTION: stock kernel MAX_SWAP_DRIVERS is four. Unknown drivers
	; or unavailable registry entries remain Other, never assumed Disk.
PEEK_MAX_SWAP_DRIVERS = 4
PeekSwapEntry struct
    PS_id	word
    PS_strategy	fptr.far
    PS_tier	word
PeekSwapEntry ends

udata segment
peekSwapCount	word	?
peekSwapMap	PeekSwapEntry PEEK_MAX_SWAP_DRIVERS dup(<>)
udata ends

PeekCode segment resource

	;
	; Begin a fresh lookup table. DS = dgroup; all registers preserved.
	; Invoke outside heap/critical sections, before enumerating geodes.
	;
PeekSwapMapBegin proc near
	uses ax, bx, cx, dx, si, di
	.enter
		clr	ds:[peekSwapCount]
		clr	cx
		mov	si, offset peekSwapMap
nextDriver:
		call	MemGetSwapDriverInfo
		jc	done
		mov	ds:[si].PS_id, di
		mov	ds:[si].PS_strategy.offset, dx
		mov	ds:[si].PS_strategy.segment, bx
		mov	ds:[si].PS_tier, PEEK_TIER_OTHER
		inc	cx
		add	si, size PeekSwapEntry
		cmp	cx, PEEK_MAX_SWAP_DRIVERS
		jb	nextDriver
done:
		mov	ds:[peekSwapCount], cx
	.leave
		ret
PeekSwapMapBegin endp

	; Canonical lowercase, space-padded GEOS permanent names.
PeekSwapNames label byte
		byte "emm     ", PEEK_TIER_EMS
		byte "hwems   ", PEEK_TIER_EMS
		byte "xms     ", PEEK_TIER_EXT
		byte "extmem  ", PEEK_TIER_EXT
		byte "disk    ", PEEK_TIER_DISK
PeekSwapNamesEnd label byte

	;
	; Observe a loaded geode during the existing GeodeForEach callback.
	; BX = geode, ES = its locked core, DS = dgroup. Preserve registers.
	; Validate the driver before resolving its fixed DriverInfoStruct.
	; Do not enter this routine with heap/critical sections held.
	;
PeekSwapMapObserve proc near
	uses ax, bx, cx, dx, si, di, bp, ds, es
	.enter
		tst	ds:[peekSwapCount]
		jz	done
		test	es:[GH_geodeAttr], mask GA_DRIVER
		jz	done
		test	es:[GH_geodeAttr], mask GA_GEODE_INITIALIZED
		jz	done
		cmp	{word}es:[GH_geodeToken].GT_chars, 'M' or ('E' shl 8)
		jne	done
		cmp	{word}es:[GH_geodeToken].GT_chars+2, 'M' or ('D' shl 8)
		jne	done
		tst	es:[GH_driverTabSegment]
		jz	done
		mov	si, offset PeekSwapNames
tryName:
		mov	di, offset GH_geodeName
		mov	cx, GEODE_NAME_SIZE
nextChar:
		mov	al, es:[di]
		or	al, 20h
		cmp	al, cs:[si]
		jne	notName
		inc	si
		inc	di
		loop	nextChar
		clr	ax
		mov	al, cs:[si]
		mov	bp, ax
		jmp	short haveTier
notName:
		add	si, cx
		inc	si
		cmp	si, offset PeekSwapNamesEnd
		jb	tryName
		jmp	short done
haveTier:
	; Same GeodeInfoDriver call as Performance Meters. Strategy stays
	; resident; the callback's existing geode lock prevents unloading.
		push	ds
		call	GeodeInfoDriver
		cmp	ds:[si].DIS_driverType, DRIVER_TYPE_SWAP
		jne	notSwap
		mov	dx, ds:[si].DIS_strategy.offset
		mov	bx, ds:[si].DIS_strategy.segment
		pop	ds
		mov	si, offset peekSwapMap
		mov	cx, ds:[peekSwapCount]
findDriver:
		cmp	ds:[si].PS_strategy.offset, dx
		jne	nextEntry
		cmp	ds:[si].PS_strategy.segment, bx
		jne	nextEntry
		mov	ds:[si].PS_tier, bp
		jmp	short done
nextEntry:
		add	si, size PeekSwapEntry
		loop	findDriver
		jmp	short done
notSwap:
		pop	ds
done:
	.leave
		ret
PeekSwapMapObserve endp

	;
	; AX = HSM_swapDriver, DS = dgroup. Return AX = tier (AH=0).
	; No lock, allocation, or kernel call. Safe during handle census.
	;
PeekSwapTier proc near
	uses cx, si
	.enter
		mov	si, offset peekSwapMap
		mov	cx, ds:[peekSwapCount]
		jcxz	unknown
nextEntry:
		cmp	ds:[si].PS_id, ax
		je	found
		add	si, size PeekSwapEntry
		loop	nextEntry
unknown:
		mov	ax, PEEK_TIER_OTHER
		jmp	short done
found:
		mov	ax, ds:[si].PS_tier
done:
	.leave
		ret
PeekSwapTier endp

PeekCode ends
