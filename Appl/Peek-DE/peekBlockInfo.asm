;
; SPDX-License-Identifier: Apache-2.0
;
; Read-only single-block inspector. Borrow the selected-owner scan's heap
; semaphore and short critical section. Do not lock, allocate, swap in, or
; dereference nonresident blocks. One record/history, never per-map rows.

ifndef __LOCALMEM
include lmem.def
endif

PEEK_BLOCK_FIELDS = 27
PEEK_BLOCK_NO_RESOURCE = 0ffffh
PEEK_BLOCK_NO_LMEM = 0ffffh
; Kernel kernelConstant.def LOCK_COUNT_MOVABLE_PERMANENTLY_FIXED.
PEEK_BLOCK_PSEUDOFIXED = 255

; Reset at selection/inspection transitions; the census explicitly
; initializes sentinels before publishing peekBlockValid.
udata segment
peekBlockDataStart label byte
peekBlockValid      byte ?       ; set only after a completed valid census
peekBlockSeen       byte ?       ; one matching handle observed this pass
peekBlockHistory    byte ?
peekBlockFlags      byte ?
peekBlockLocks      byte ?
peekBlockTier       byte ?
peekBlockInfoSize   word ?       ; current verified logical paragraphs
peekBlockLocation   word ?       ; segment or opaque swap ID
peekBlockSwapDriver word ?       ; opaque driver registry ID
peekBlockUsage      word ?
peekBlockPrevHeap   word ?
peekBlockNextHeap   word ?
peekBlockResource   word ?
peekBlockVMFile     word ?
peekBlockVMExec     word ?       ; candidate thread for verified VM objects
peekBlockExec       word ?
peekBlockLMemType   word ?
peekBlockLMemSize   word ?
peekBlockLMemFree   word ?
peekBlockLMemSlots  word ?
; The following history only covers consecutive samples of this inspected
; identity. GEOS can reuse a handle with matching owner between samples.
peekBlockLastTier   byte ?
peekBlockLastFlags  byte ?
peekBlockLastSize   word ?
peekBlockLastLoc    word ?
peekBlockLastDriver word ?
peekBlockPastTier   byte ?
peekBlockPastFlags  byte ?
peekBlockPastLoc    word ?
peekBlockMoves      word ?
peekBlockIns        word ?
peekBlockOuts       word ?
peekBlockResizes    word ?
peekBlockMin        word ?
peekBlockMax        word ?
peekBlockNowLow     word ?
peekBlockNowHigh    word ?
peekBlockFirstLow   word ?
peekBlockFirstHigh  word ?
peekBlockMoveLow    word ?
peekBlockMoveHigh   word ?
peekBlockDataEnd label byte
CheckHack <offset peekBlockLocks eq offset peekBlockFlags+1>
CheckHack <offset peekBlockLastFlags eq offset peekBlockLastTier+1>
CheckHack <offset peekBlockPastFlags eq offset peekBlockPastTier+1>
udata ends

idata segment

PeekBLHandle   char "Handle",0
PeekBLOwner    char "Besitzer (Geode / ID)",0
PeekBLSize     char "Belegte Gr", 9Ah, 0A7h, "e",0
PeekBLType     char "Typ",0
PeekBLTier     char "Aktuelle Stufe",0
PeekBLLoc      char "Adresse / Swap-ID",0
PeekBLSwap     char "Swap-Treiber-ID",0
PeekBLMob      char "Beweglichkeit",0
PeekBLShare    char "Teilbar",0
PeekBLSwappable char "Auslagerbar",0
PeekBLDiscardable char "Verwerfbar",0
PeekBLLocks    char "Sperrz", 8Ah, "hler",0
PeekBLUsage    char "Nutzungsalter (ca.)",0
PeekBLAdjacent char "Nachbar-Heap-IDs",0
PeekBLResource char "Ressourcennummer",0
PeekBLVMFile   char "VM-Datei-Handle",0
PeekBLLMem     char "LMem belegt / frei",0
PeekBLSlots    char "LMem-Handle-Pl", 8Ah, "tze",0
PeekBLExec     char "Ausf", 9Fh, "hrender Thread",0
PeekBLMoves    char "Beobachtete Verschiebungen",0
PeekBLSwapIO   char "Swap ein / aus",0
PeekBLResize   char "Beobachtete Gr", 9Ah, 0A7h, "en", 8Ah, "nderungen",0
PeekBLMin      char "Kleinste gemessene Gr", 9Ah, 0A7h, "e",0
PeekBLMax      char "Gr", 9Ah, 0A7h, "te gemessene Gr", 9Ah, 0A7h, "e",0
PeekBLFirst    char "Zuerst gesehen vor",0
PeekBLLast     char "Letzte Verschiebung vor",0
PeekBLPast     char "Vorheriger Ort",0

; Strings are offsets in fixed dgroup; all formatters share PeekTextBuffer.
PeekBTTitle     char "Informationen zum Speicherblock - ",0
PeekBTNA        char "Nicht zutreffend",0
PeekBTBytes     char " Byte",0
PeekBTParasEnd  char " Abs", 8Ah, "tze)",0
PeekBTYes       char "Ja",0
PeekBTNo        char "Nein",0
PeekBTMovable   char "Beweglich",0
PeekBTFixed     char "Fest",0
PeekBTPseudo    char "Fest (Pseudo)",0
PeekBTCore      char "Geode-Kern",0
PeekBTVM        char "VM-Speicherblock",0
PeekBTRes       char "Geode-Ressource",0
PeekBTMemory    char "Speicher (Typ unbekannt)",0
PeekBTLocal     char "LMem (Typ unbekannt)",0
PeekBTGeneral   char "LMem-Heap",0
PeekBTWindow    char "Fenster-LMem",0
PeekBTObject    char "Objektblock",0
PeekBTGState    char "Grafikstatus",0
PeekBTFont      char "Schriftblock",0
PeekBTGString   char "Grafikstring",0
PeekBTDBItems   char "Datenbankeintr", 8Ah, "ge",0
PeekBTConventional char "Konventionell",0
PeekBTUpper     char "Oberer / eingeblendet",0
PeekBTEMS       char "EMS",0
PeekBTExt       char "XMS / erweitert",0
PeekBTDisk      char "Swap auf Platte",0
PeekBTOther     char "Andere / unbekannt",0
PeekBTDiscard   char "Verworfen",0
PeekBTSegment   char "Segment ",0
PeekBTSwapID    char "Swap-ID ",0
PeekBTSecMod    char " Ticks (", 86h, "berlauf bei 65536)",0
PeekBTAgeUnavailable char "Gesperrt/fest; nicht verf", 9Fh, "gbar",0
PeekBTNotMoved  char "Keine Verschiebung gemessen",0
PeekBTNoTable   char "Keine Handle-Tabelle",0
PeekBTSlash     char " / ",0
idata ends

PeekCode segment resource

; Explicit selection/inspector-session change or invalid selected geode.
PeekBlockReset proc far
    uses ax,cx,di,es
    .enter
        segmov es, ds, ax
        xor    ax, ax
        cld
        mov    di, offset peekBlockDataStart
        mov    cx, peekBlockDataEnd-peekBlockDataStart
        rep    stosb
    .leave
    ret
PeekBlockReset endp

; Before any resource or handle pass, including the first sample.
PeekBlockBeginSample proc far
        mov    ds:[peekBlockSeen], 0
        mov    ds:[peekBlockResource], PEEK_BLOCK_NO_RESOURCE
        ret
PeekBlockBeginSample endp

; ES:DI points to a validated resource-table slot, SI = its heap handle.
; Called during existing bounded core-resource enumeration.
PeekBlockObserveResource proc near
    uses ax
    .enter
        tst    ds:[peekBlockInfoOpen]
        jz     done
        tst    ds:[peekBlockGone]
        jnz    done
        cmp    si, ds:[peekBlockSelID]
        jne    done
        cmp    ds:[peekBlockResource], PEEK_BLOCK_NO_RESOURCE
        jne    done
        mov    ax, di
        sub    ax, es:[GH_resHandleOff]
        shr    ax, 1
        mov    ds:[peekBlockResource], ax
done:
    .leave
    ret
PeekBlockObserveResource endp

; ES:BX is already selected-owned, allocated and valid in handle table.
; Called under heap semaphore and short critical from PeekMapRecord.
; Only the one selected identity is examined; no extra enumeration.
PeekBlockObserve proc near
    uses ax,cx,dx,si,di,es
    .enter
        tst    ds:[peekBlockInfoOpen]
        LONG jz done
        tst    ds:[peekBlockGone]
        LONG jnz done
        cmp    bx, ds:[peekBlockSelID]
        LONG jne done
        mov    ax, es:[bx].HM_owner
        cmp    ax, ds:[peekBlockSelOwner]
        LONG jne done
        mov    ax, es:[bx].HM_size
        tst    ds:[peekBlockHistory]
        jnz    haveIdentity
        ; The inspector is opened from a current, validated map snapshot.
        ; A size change before its *first* census may mean a recycled ID.
        cmp    ax, ds:[peekBlockSelSize]
        LONG jne done
haveIdentity:
        mov    ds:[peekBlockSeen], 1
        mov    ds:[peekBlockInfoSize], ax
        mov    al, es:[bx].HM_flags
        mov    ah, es:[bx].HM_lockCount
        mov    word ptr ds:[peekBlockFlags], ax ; flags then lock count
        mov    ax, es:[bx].HM_usageValue
        mov    ds:[peekBlockUsage], ax
        clr    ax
        mov    ds:[peekBlockPrevHeap], ax
        mov    ds:[peekBlockNextHeap], ax
        mov    ds:[peekBlockSwapDriver], ax
        mov    ds:[peekBlockVMFile], ax
        mov    ds:[peekBlockVMExec], ax
        mov    ds:[peekBlockExec], ax
        mov    ds:[peekBlockLMemType], PEEK_BLOCK_NO_LMEM
        mov    ds:[peekBlockLMemSlots], 0ffffh
        mov    ax, es:[bx].HM_addr
        mov    ds:[peekBlockLocation], ax
        tst    ax
        jnz    resident
        mov    ds:[peekBlockTier], PEEK_TIER_OTHER
        test   ds:[peekBlockFlags], mask HF_SWAPPED
        jz     absent
        mov    ax, es:[bx].HSM_swapID
        mov    ds:[peekBlockLocation], ax
        mov    ax, es:[bx].HSM_swapDriver
        mov    ds:[peekBlockSwapDriver], ax
        call   PeekSwapTier
        mov    ds:[peekBlockTier], al
        jmp    owner
absent:
        test   ds:[peekBlockFlags], mask HF_DISCARDED
        jz     owner
        mov    ds:[peekBlockTier], PEEK_TIER_DISCARD
        jmp    owner
resident:
        mov    ds:[peekBlockTier], PEEK_TIER_CONV
        cmp    ax, 0a000h
        jb     neighbours
        mov    ds:[peekBlockTier], PEEK_TIER_UPPER
neighbours:
        ; HM_prev/next are meaningful only for resident memory blocks.
        ; Display IDs without following those neighbour handles.
        mov    ax, es:[bx].HM_prev
        mov    ds:[peekBlockPrevHeap], ax
        mov    ax, es:[bx].HM_next
        mov    ds:[peekBlockNextHeap], ax
owner:
        ; VM owner and file chain are independently validated *before*
        ; reading any fields. Never lock the VM file or fetch its header.
        mov    si, es:[bx].HM_owner
        call   PeekValidHandle
        jnc    localMem
        cmp    es:[si].HG_type, SIG_VM
        jne    localMem
        mov    dx, es:[si].HVM_execThread
        mov    si, es:[si].HVM_fileHandle
        call   PeekValidHandle
        jnc    localMem
        cmp    es:[si].HG_type, SIG_FILE
        jne    localMem
        mov    ds:[peekBlockVMFile], si
        mov    ds:[peekBlockVMExec], dx
localMem:
        ; Only read a resident LMem header, within the allocated extent,
        ; under the caller's heap/critical lock. Verify self-handle, heap
        ; size, free size and supported type before exposing its fields.
        test   ds:[peekBlockFlags], mask HF_LMEM
        LONG jz done
        mov    dx, es:[bx].HM_addr
        tst    dx
        LONG jz done
        mov    ax, es:[bx].HM_size
        cmp    ax, 1000h
        jb     headerSize
        mov    ax, 0ffffh
        jmp    sizeReady
headerSize:
        mov    cl, 4
        shl    ax, cl
sizeReady:
        cmp    ax, size LMemBlockHeader
        jb     done
        mov    si, es:[bx].HM_otherInfo
        push   es
        mov    es, dx
        cmp    es:[LMBH_handle], bx
        jne    badHeader
        cmp    es:[LMBH_blockSize], size LMemBlockHeader
        jb     badHeader
        cmp    es:[LMBH_blockSize], ax
        ja     badHeader
        test   es:[LMBH_flags], mask LMF_IN_LMEM_ALLOC
        jnz    badHeader
        mov    ax, es:[LMBH_lmemType]
        cmp    ax, LMEM_TYPE_DB_ITEMS
        ja     badHeader
        mov    cx, es:[LMBH_blockSize]
        mov    dx, es:[LMBH_totalFree]
        cmp    dx, cx
        ja     badHeader
        mov    ds:[peekBlockLMemType], ax
        mov    ds:[peekBlockLMemSize], cx
        mov    ds:[peekBlockLMemFree], dx
        test   es:[LMBH_flags], mask LMF_NO_HANDLES
        jz     checkSlots
        mov    ds:[peekBlockLMemSlots], 0fffeh
        jmp    short validHeader
checkSlots:
        ; The allocated handle table must fit in the LMem block; the
        ; number of slots is not a count of allocated/live chunks.
        mov    dx, es:[LMBH_offset]
        cmp    dx, size LMemBlockHeader
        jb     validHeader
        sub    cx, dx
        jc     validHeader
        shr    cx, 1
        cmp    es:[LMBH_nHandles], cx
        ja     validHeader
        mov    dx, es:[LMBH_nHandles]
        mov    ds:[peekBlockLMemSlots], dx
validHeader:
        pop    es
        cmp    ax, LMEM_TYPE_OBJ_BLOCK
        jne    done
        ; HM_otherInfo is an executing thread for object blocks only
        ; (a VM block instead uses validated HVM_execThread).
        tst    ds:[peekBlockVMFile]
        jz     verifyThread
        mov    si, ds:[peekBlockVMExec]
verifyThread:
        call   PeekBlockVerifyThread
        jmp    done
badHeader:
        pop    es
done:
    .leave
    ret
PeekBlockObserve endp

; Handle table ES, SI = candidate thread. Store only a verified thread ID.
PeekBlockVerifyThread proc near
        call    PeekValidHandle
        jnc     done
        cmp     es:[si].HG_type, SIG_THREAD
        jne     done
        mov     ds:[peekBlockExec], si
done:
        ret
PeekBlockVerifyThread endp

PeekBlockSatInc macro value
local full
        cmp     value, 0ffffh
        je      full
        inc     value
full:
endm

; Successful selected-owner census completed outside heap/critical lock.
; Capture tick timestamps, accumulate sampled observations, never equate
; a missing/reassigned handle to this inspection's earlier identity.
PeekBlockEndSample proc far
    uses ax,bx,cx,dx
    .enter
        tst    ds:[peekBlockInfoOpen]
        LONG jz unavailable
        tst    ds:[peekBlockGone]
        LONG jnz unavailable
        tst    ds:[peekBlockSeen]
        LONG jz unavailable
        mov    ds:[peekBlockValid], 1
        call   TimerGetCount
        mov    ds:[peekBlockNowLow], ax
        mov    ds:[peekBlockNowHigh], bx
        tst    ds:[peekBlockHistory]
        jnz    more
        mov    ds:[peekBlockFirstLow], ax
        mov    ds:[peekBlockFirstHigh], bx
        mov    ds:[peekBlockHistory], 1
        mov    ds:[peekBlockPastTier], PEEK_TIER_NONE
        mov    ax, ds:[peekBlockInfoSize]
        mov    ds:[peekBlockMin], ax
        mov    ds:[peekBlockMax], ax
        jmp    saveSample
more:
        mov    ax, ds:[peekBlockInfoSize]
        cmp    ax, ds:[peekBlockMin]
        jae    checkMax
        mov    ds:[peekBlockMin], ax
checkMax:
        cmp    ax, ds:[peekBlockMax]
        jbe    checkResize
        mov    ds:[peekBlockMax], ax
checkResize:
        cmp    ax, ds:[peekBlockLastSize]
        je     checkMove
        ; Same ID/owner resized (or reused); count this observation but
        ; never attribute a simultaneous move to a changed-size handle.
        PeekBlockSatInc ds:[peekBlockResizes]
        jmp    saveSample
checkMove:
        mov    al, ds:[peekBlockTier]
        cmp    al, ds:[peekBlockLastTier]
        jne    moved
        mov    ax, ds:[peekBlockLocation]
        cmp    ax, ds:[peekBlockLastLoc]
        jne    moved
        mov    ax, ds:[peekBlockSwapDriver]
        cmp    ax, ds:[peekBlockLastDriver]
        je     saveSample
moved:
        PeekBlockSatInc ds:[peekBlockMoves]
        mov    ax, word ptr ds:[peekBlockLastTier]
        mov    word ptr ds:[peekBlockPastTier], ax ; copy tier and flags
        mov    ax, ds:[peekBlockLastLoc]
        mov    ds:[peekBlockPastLoc], ax
        mov    ax, ds:[peekBlockNowLow]
        mov    ds:[peekBlockMoveLow], ax
        mov    ax, ds:[peekBlockNowHigh]
        mov    ds:[peekBlockMoveHigh], ax
        ; Swap-ins/outs count only observed resident<->swapped changes.
        test   ds:[peekBlockLastFlags], mask HF_SWAPPED
        jz     checkOut
        cmp    ds:[peekBlockTier], PEEK_TIER_UPPER
        ja     saveSample
        PeekBlockSatInc ds:[peekBlockIns]
        jmp    saveSample
checkOut:
        test   ds:[peekBlockFlags], mask HF_SWAPPED
        jz     saveSample
        cmp    ds:[peekBlockLastTier], PEEK_TIER_UPPER
        ja     saveSample
        PeekBlockSatInc ds:[peekBlockOuts]
saveSample:
        mov    al, ds:[peekBlockTier]
        mov    ds:[peekBlockLastTier], al
        mov    al, ds:[peekBlockFlags]
        mov    ds:[peekBlockLastFlags], al
        mov    ax, ds:[peekBlockInfoSize]
        mov    ds:[peekBlockLastSize], ax
        mov    ax, ds:[peekBlockLocation]
        mov    ds:[peekBlockLastLoc], ax
        mov    ax, ds:[peekBlockSwapDriver]
        mov    ds:[peekBlockLastDriver], ax
        jmp    short done
unavailable:
        ; Do not resume history into a handle which disappeared. Root
        ; invalidates the selection; reopening starts a new observation.
        call   PeekBlockReset
done:
    .leave
    ret
PeekBlockEndSample endp

PeekCode ends

PeekCode segment resource

PeekBlockFields word offset PeekBLHandle, offset PeekBLOwner
                word offset PeekBLSize, offset PeekBLType
                word offset PeekBLTier, offset PeekBLLoc
                word offset PeekBLSwap, offset PeekBLMob
                word offset PeekBLShare, offset PeekBLSwappable
                word offset PeekBLDiscardable, offset PeekBLLocks
                word offset PeekBLUsage, offset PeekBLAdjacent
                word offset PeekBLResource, offset PeekBLVMFile
                word offset PeekBLLMem, offset PeekBLSlots
                word offset PeekBLExec, offset PeekBLMoves
                word offset PeekBLSwapIO, offset PeekBLResize
                word offset PeekBLMin, offset PeekBLMax
                word offset PeekBLFirst, offset PeekBLLast
                word offset PeekBLPast
CheckHack <$ - PeekBlockFields eq PEEK_BLOCK_FIELDS * 2>

PeekBTTierNames word offset PeekBTConventional, offset PeekBTUpper
                word offset PeekBTEMS, offset PeekBTExt
                word offset PeekBTDisk, offset PeekBTOther
                word offset PeekBTDiscard
; SDK LMemType enum sequence, validated before indexing.
PeekBTLMemNames word offset PeekBTGeneral, offset PeekBTWindow
                word offset PeekBTObject, offset PeekBTGState
                word offset PeekBTFont, offset PeekBTGString
                word offset PeekBTDBItems


; Field values are copied synchronously by the native table query callback.
; BP=row (0-based), DS:DX=ASCIIZ value; other regs preserved.
PeekBlockFieldFns nptr PeekBlockFmtHandle, PeekBlockFmtOwner
                  nptr PeekBlockFmtSize, PeekBlockFmtType
                  nptr PeekBlockFmtTier, PeekBlockFmtLoc
                  nptr PeekBlockFmtSwap, PeekBlockFmtMob
                  nptr PeekBlockFmtShare, PeekBlockFmtSwappable
                  nptr PeekBlockFmtDiscardable, PeekBlockFmtLocks
                  nptr PeekBlockFmtUsage, PeekBlockFmtAdjacent
                  nptr PeekBlockFmtResource, PeekBlockFmtVMFile
                  nptr PeekBlockFmtLMem, PeekBlockFmtSlots
                  nptr PeekBlockFmtExec, PeekBlockFmtMoves
                  nptr PeekBlockFmtSwapIO, PeekBlockFmtResize
                  nptr PeekBlockFmtMin, PeekBlockFmtMax
                  nptr PeekBlockFmtFirst, PeekBlockFmtLast, PeekBlockFmtPast
CheckHack <$ - PeekBlockFieldFns eq PEEK_BLOCK_FIELDS * 2>

PBText macro sym
        mov     bx, offset sym
        call    PeekAppendText
endm

; Hex with the customary handle-ID suffix.
PBHex macro value
        mov     ax, value
        call    PeekBlockAppendHex
endm

PBWord macro value
        mov     ax, value
        call    PeekAppendWord
endm

; All field handlers append text at ES:DI from verified DS metadata.
; Common text appenders used by the 27 field handlers.
; AX = handle ID, ES:DI = output; AL is consumed by the suffix.
PeekBlockAppendHex proc near
        call    PeekAppendHex
        mov     al, 'h'
        stosb
        ret
PeekBlockAppendHex endp

; AL = flag mask, ES:DI = output; print Yes/No without duplicating code.
PeekBlockAppendFlag proc near
        mov     bx, offset PeekBTNo
        test    ds:[peekBlockFlags], al
        jz      format
        mov     bx, offset PeekBTYes
format:
        jmp     PeekAppendText
PeekBlockAppendFlag endp

; ES:DI = output. Append the common non-applicable status.
PeekBlockAppendNA proc near
        mov     bx, offset PeekBTNA
        jmp     PeekAppendText
PeekBlockAppendNA endp

; ES:DI = output. Append the common unavailable status.
PeekBlockAppendUnknown proc near
        mov     bx, offset peekUnavailable
        jmp     PeekAppendText
PeekBlockAppendUnknown endp

; BP = inspector row; format into shared DS:DX string, retaining ID when stale.
PeekBlockFormatField proc near
        PeekTextBegin
        tst     bp
        jz      formatField
        tst     ds:[peekBlockValid]
        jz      noData
        cmp     bp, PEEK_BLOCK_FIELDS
        jae     noData
formatField:
        mov     bx, bp
        shl     bx, 1
        call    cs:[PeekBlockFieldFns][bx]
        jmp     short done
noData:
        PBText  peekUnavailable
done:
        PeekTextEnd
PeekBlockFormatField endp

; Return DS:DX = inspector title containing the selected handle ID.
PeekBlockFormatTitle proc near
        PeekTextBegin
        PBText  PeekBTTitle
        PBHex   ds:[peekBlockSelID]
        PeekTextEnd
PeekBlockFormatTitle endp

; Append selected handle ID even if the underlying block has disappeared.
PeekBlockFmtHandle proc near
        PBHex   ds:[peekBlockSelID]
        ret
PeekBlockFmtHandle endp

; Append selected geode name (when known) and raw owner handle.
PeekBlockFmtOwner proc near
        mov     si, ds:[pkInfoEntry]
        tst     si
        jz      ownerID
        call    PeekLookupName
        call    PeekAppendText
        PBText  PeekBTSlash
ownerID:
        PBHex   ds:[peekBlockSelOwner]
        ret
PeekBlockFmtOwner endp

; Append verified allocated logical size in bytes and paragraphs.
PeekBlockFmtSize proc near
        mov     ax, ds:[peekBlockInfoSize]
        jmp     PeekBlockAppendSize
PeekBlockFmtSize endp

; Append validated LMem type, VM/resource/core kind, or unknown memory.
PeekBlockFmtType proc near
        mov     bx, ds:[peekBlockLMemType]
        cmp     bx, PEEK_BLOCK_NO_LMEM
        je      core
        shl     bx, 1
        mov     bx, cs:[PeekBTLMemNames][bx]
        jmp     typeReady
core:
        mov     bx, offset PeekBTCore
        mov     ax, ds:[peekBlockSelID]
        cmp     ax, ds:[peekBlockSelOwner]
        je      typeReady
        mov     bx, offset PeekBTVM
        tst     ds:[peekBlockVMFile]
        jnz     typeReady
        mov     bx, offset PeekBTLocal
        test    ds:[peekBlockFlags], mask HF_LMEM
        jnz     typeReady
        mov     bx, offset PeekBTRes
        cmp     ds:[peekBlockResource], PEEK_BLOCK_NO_RESOURCE
        jne     typeReady
        mov     bx, offset PeekBTMemory
typeReady:
        jmp     PeekAppendText
PeekBlockFmtType endp

; Append the current resolved storage tier.
PeekBlockFmtTier proc near
        mov     al, ds:[peekBlockTier]
        jmp     PeekBlockAppendTier
PeekBlockFmtTier endp

; Append segment or swap ID according to resident/swapped status.
PeekBlockFmtLoc proc near
        mov     al, ds:[peekBlockFlags]
        mov     ah, ds:[peekBlockTier]
        mov     dx, ds:[peekBlockLocation]
        jmp     PeekBlockAppendLoc
PeekBlockFmtLoc endp

; Append swap-driver ID only for a swapped block; absent otherwise.
PeekBlockFmtSwap proc near
        test    ds:[peekBlockFlags], mask HF_SWAPPED
        jz      na
        PBHex   ds:[peekBlockSwapDriver]
        ret
na:
        jmp     PeekBlockAppendNA
PeekBlockFmtSwap endp

; Distinguish genuinely fixed, pseudo-fixed and movable blocks.
PeekBlockFmtMob proc near
        mov     bx, offset PeekBTFixed
        test    ds:[peekBlockFlags], mask HF_FIXED
        jnz     write
        mov     bx, offset PeekBTPseudo
        cmp     ds:[peekBlockLocks], PEEK_BLOCK_PSEUDOFIXED
        je      write
        mov     bx, offset PeekBTMovable
write:
        jmp     PeekAppendText
PeekBlockFmtMob endp

; Append whether the block is shareable.
PeekBlockFmtShare proc near
        mov     al, mask HF_SHARABLE
        jmp     PeekBlockAppendFlag
PeekBlockFmtShare endp

; Append whether the block is swappable.
PeekBlockFmtSwappable proc near
        mov     al, mask HF_SWAPABLE
        jmp     PeekBlockAppendFlag
PeekBlockFmtSwappable endp

; Append whether the block is discardable.
PeekBlockFmtDiscardable proc near
        mov     al, mask HF_DISCARDABLE
        jmp     PeekBlockAppendFlag
PeekBlockFmtDiscardable endp

; Append the numeric lock count or pseudo-fixed sentinel.
PeekBlockFmtLocks proc near
        clr     ax
        mov     al, ds:[peekBlockLocks]
        cmp     al, PEEK_BLOCK_PSEUDOFIXED
        je      pseudo
        jmp     PeekAppendWord
pseudo:
        PBText  PeekBTPseudo
        ret
PeekBlockFmtLocks endp

; Append elapsed low-word usage ticks for an unlocked resident block.
PeekBlockFmtUsage proc near
        cmp     ds:[peekBlockTier], PEEK_TIER_UPPER
        ja      na
        tst     ds:[peekBlockLocks]
        jnz     locked
        test    ds:[peekBlockFlags], mask HF_FIXED
        jnz     locked
        mov     ax, ds:[peekBlockNowLow]
        sub     ax, ds:[peekBlockUsage]
        call    PeekAppendWord
        PBText  PeekBTSecMod
        ret
locked:
        PBText  PeekBTAgeUnavailable
        ret
na:
        jmp     PeekBlockAppendNA
PeekBlockFmtUsage endp

; Append previous/next resident heap handles, never dereferencing them.
PeekBlockFmtAdjacent proc near
        cmp     ds:[peekBlockTier], PEEK_TIER_UPPER
        ja      na
        PBHex   ds:[peekBlockPrevHeap]
        PBText  PeekBTSlash
        PBHex   ds:[peekBlockNextHeap]
        ret
na:
        jmp     PeekBlockAppendNA
PeekBlockFmtAdjacent endp

; Append the validated resource table index, if applicable.
PeekBlockFmtResource proc near
        mov     ax, ds:[peekBlockResource]
        cmp     ax, PEEK_BLOCK_NO_RESOURCE
        je      na
        jmp     PeekAppendWord
na:
        jmp     PeekBlockAppendNA
PeekBlockFmtResource endp

; Append the validated VM backing file handle, if applicable.
PeekBlockFmtVMFile proc near
        tst     ds:[peekBlockVMFile]
        jz      na
        PBHex   ds:[peekBlockVMFile]
        ret
na:
        jmp     PeekBlockAppendNA
PeekBlockFmtVMFile endp

; Append used/free local memory bytes from a validated resident heap.
PeekBlockFmtLMem proc near
        cmp     ds:[peekBlockLMemType], PEEK_BLOCK_NO_LMEM
        je      na
        mov     ax, ds:[peekBlockLMemSize]
        sub     ax, ds:[peekBlockLMemFree]
        call    PeekAppendWord
        PBText  PeekBTSlash
        PBWord  ds:[peekBlockLMemFree]
        PBText  PeekBTBytes
        ret
na:
        jmp     PeekBlockAppendUnknown
PeekBlockFmtLMem endp

; Append LMem table slot count or the no-table/unavailable status.
PeekBlockFmtSlots proc near
        mov     ax, ds:[peekBlockLMemSlots]
        cmp     ax, 0ffffh
        je      na
        cmp     ax, 0fffeh
        je      noTable
        jmp     PeekAppendWord
noTable:
        PBText  PeekBTNoTable
        ret
na:
        jmp     PeekBlockAppendUnknown
PeekBlockFmtSlots endp

; Append only a verified executing thread ID for an object block.
PeekBlockFmtExec proc near
        tst     ds:[peekBlockExec]
        jz      na
        PBHex   ds:[peekBlockExec]
        ret
na:
        jmp     PeekBlockAppendUnknown
PeekBlockFmtExec endp

; Append saturated count of observed relocations.
PeekBlockFmtMoves proc near
        mov     ax, ds:[peekBlockMoves]
        jmp     PeekBlockAppendCounter
PeekBlockFmtMoves endp

; Append saturated observed swap-ins and swap-outs.
PeekBlockFmtSwapIO proc near
        mov     ax, ds:[peekBlockIns]
        call    PeekBlockAppendCounter
        PBText  PeekBTSlash
        mov     ax, ds:[peekBlockOuts]
        jmp     PeekBlockAppendCounter
PeekBlockFmtSwapIO endp

; Append saturated count of observed in-place size changes.
PeekBlockFmtResize proc near
        mov     ax, ds:[peekBlockResizes]
        jmp     PeekBlockAppendCounter
PeekBlockFmtResize endp

; Append minimum observed logical size.
PeekBlockFmtMin proc near
        mov     ax, ds:[peekBlockMin]
        jmp     PeekBlockAppendSize
PeekBlockFmtMin endp

; Append peak observed logical size.
PeekBlockFmtMax proc near
        mov     ax, ds:[peekBlockMax]
        jmp     PeekBlockAppendSize
PeekBlockFmtMax endp

; Append elapsed time since the first verified observation.
PeekBlockFmtFirst proc near
        mov     ax, ds:[peekBlockFirstLow]
        mov     dx, ds:[peekBlockFirstHigh]
        jmp     PeekBlockAppendAge
PeekBlockFmtFirst endp

; Append elapsed time since last relocation, or no-move status.
PeekBlockFmtLast proc near
        tst     ds:[peekBlockMoves]
        jz      na
        mov     ax, ds:[peekBlockMoveLow]
        mov     dx, ds:[peekBlockMoveHigh]
        jmp     PeekBlockAppendAge
na:
        PBText  PeekBTNotMoved
        ret
PeekBlockFmtLast endp

; Append previous tier/location from the last observed relocation.
PeekBlockFmtPast proc near
        tst     ds:[peekBlockMoves]
        jz      na
        mov     al, ds:[peekBlockPastTier]
        call    PeekBlockAppendTier
        PBText  PeekBTSlash
        mov     al, ds:[peekBlockPastFlags]
        mov     ah, ds:[peekBlockPastTier]
        mov     dx, ds:[peekBlockPastLoc]
        jmp     PeekBlockAppendLoc
na:
        PBText  PeekBTNotMoved
        ret
PeekBlockFmtPast endp

; AX = paragraphs, ES:DI append buffer.
PeekBlockAppendSize proc near
        push    ax
        clr     dx
        mov     cx, 4
shiftSize:
        shl     ax, 1
        rcl     dx, 1
        loop    shiftSize
        call    PeekBlockAppendDWord
        PBText  PeekBTBytes
        PBText  PeekSuffixOpen
        pop     ax
        call    PeekAppendWord
        PBText  PeekBTParasEnd
        ret
PeekBlockAppendSize endp

; Print DX:AX as unsigned (no 386 instructions).
PeekBlockAppendDWord proc near
    uses ax,bx,cx,dx,si
    .enter
        clr     si
        mov     bx, 10
divide:
        mov     cx, ax
        mov     ax, dx
        clr     dx
        div     bx                  ; high quotient, remainder
        xchg    ax, cx              ; original low word, high quotient
        div     bx                  ; low quotient, final remainder
        push    dx
        inc     si
        mov     dx, cx
        or      cx, ax
        jnz     divide
copyDigit:
        pop     ax
        add     al, '0'
        stosb
        dec     si
        jnz     copyDigit
    .leave
    ret
PeekBlockAppendDWord endp

; DX:AX = original tick stamp; display elapsed seconds, modulo 32bit ticks.
PeekBlockAppendAge proc near
        mov     bx, ds:[peekBlockNowLow]
        mov     cx, ds:[peekBlockNowHigh]
        sub     bx, ax
        sbb     cx, dx
        mov     ax, cx
        mov     cx, 60
        clr     dx
        div     cx
        xchg    ax, bx
        div     cx
        mov     dx, bx
        call    PeekBlockAppendDWord
        mov     al, ' '
        stosb
        mov     al, 's'
        stosb
        ret
PeekBlockAppendAge endp

; AX saturated observational counter.
PeekBlockAppendCounter proc near
        call    PeekAppendWord
        cmp     ax, 0ffffh
        jne     done
        mov     al, '+'
        stosb
done:
        ret
PeekBlockAppendCounter endp

; AL tier enum; never index past the defined names.
PeekBlockAppendTier proc near
        mov     bx, offset peekUnavailable
        cmp     al, PEEK_TIER_DISCARD
        ja      format
        clr     ah
        shl     ax, 1
        mov     bx, ax
        mov     bx, cs:[PeekBTTierNames][bx]
format:
        jmp     PeekAppendText
PeekBlockAppendTier endp

; AL flags, AH tier, DX resident segment/opaque swap ID.
PeekBlockAppendLoc proc near
        mov     bx, offset PeekBTSwapID
        test    al, mask HF_SWAPPED
        jnz     format
        cmp     ah, PEEK_TIER_UPPER
        ja      na
        mov     bx, offset PeekBTSegment
format:
        call    PeekAppendText
        PBHex   dx
        ret
na:
        jmp     PeekBlockAppendNA
PeekBlockAppendLoc endp

PeekCode ends
