;
; SPDX-License-Identifier: Apache-2.0
;
; Graph view of the same sampled memory map as the table.
; One native VisContent, no bitmap or visual object per block. The content
; is process-owned, so the renderer and the map census are serialized.
; Geometry is repeated for measurement and drawing; only exposed tiles
; issue graphics calls. The horizontal layout wraps size-aware widths;
; the vertical layout stacks size-aware heights in one column per tier.
; Both keep a minimum readable label area, and cap the size contribution.
;
; The red double outline lasts one sample for any observed relocation;
; the stripe along the bottom of a cross-tier tile is its previous tier
; color. The tile itself is now in its actual current tier.

PEEK_GRAPH_WIDTH     = 496
PEEK_GRAPH_LEFT      = 96
PEEK_GRAPH_RIGHT     = PEEK_GRAPH_WIDTH-4
PEEK_GRAPH_TILE_MIN  = 86
PEEK_GRAPH_FIXED_EXTRA = 4    ; width of ! in Berkeley 12
PEEK_GRAPH_TILE_MAX  = 122
PEEK_GRAPH_ROW       = 23
PEEK_GRAPH_LANE_MIN  = 32
PEEK_GRAPH_TIER_COUNT = PEEK_TIER_DISCARD+1
PEEK_GRAPH_COL_PITCH = PEEK_GRAPH_TILE_MAX+4
PEEK_GRAPH_COL_TOP   = 35
PEEK_GRAPH_COL_MAX   = 59
PEEK_GRAPH_VERT_WIDTH = 3+PEEK_GRAPH_COL_PITCH*PEEK_GRAPH_TIER_COUNT
PEEK_GRAPH_HIT       = -1       ; no graphics: test pointer coordinates

idata segment
peekGraphHeight      word 0     ; cached scrollable document height
peekGraphResetOrigin byte 1
peekGraphValid       byte -1
idata ends

; Set only during a serialized layout, redraw or hit-test.
udata segment
peekGraphTier        word ?
peekGraphLane        word ?
peekGraphY           word ?
peekGraphX           word ?
peekGraphWidth       word ?
peekGraphTileHeight  word ?
peekGraphDocHeight   word ?     ; tallest vertical column during layout
peekGraphLabelX      word ?
peekGraphLabelY      word ?
peekGraphClipLeft    word ?
peekGraphClipRight   word ?
peekGraphClipTop     word ?
peekGraphClipBottom  word ?
peekGraphClickX      word ?
peekGraphClickY      word ?
peekGraphHitRow      word ?     ; only used if hit-test returned ID
peekGraphParasLow    word ?
peekGraphParasHigh   word ?
peekGraphText        char 13 dup (?) ; max !0000 1023.9K (explicit length)

udata ends

idata segment
peekGraphConv        char "Konv.",0
peekGraphUpper       char "Oberer",0
peekGraphXMS         char "XMS/Ext",0
peekGraphDisk        char "Platte",0
peekGraphOther       char "Andere",0
peekGraphDiscard     char "Verworfen",0
idata ends

PeekCode segment resource

; The name swatch and current tile use the same palette index.
peekGraphColors      byte C_LIGHT_GREEN, C_LIGHT_CYAN, C_LIGHT_BLUE, C_LIGHT_VIOLET
                     byte C_YELLOW, C_LIGHT_GRAY, C_DARK_GRAY
peekGraphNames       word offset peekGraphConv, offset peekGraphUpper
                     word offset PeekBTEMS, offset peekGraphXMS
                     word offset peekGraphDisk, offset peekGraphOther
                     word offset peekGraphDiscard


; A new map session starts at the beginning. Toggling the presentation
; instead invalidates only cached geometry and preserves the scroll origin.
PeekGraphReset proc near
        mov     ds:[peekGraphResetOrigin], 1
        jmp     PeekGraphInvalidateCache
PeekGraphReset endp

; Invalidate measurements; the next refresh recomputes the native view bounds.
PeekGraphInvalidateCache proc near
        mov     ds:[peekGraphHeight], 0
        mov     ds:[peekGraphValid], -1
        ret
PeekGraphInvalidateCache endp

; Selection changes do not alter the geometry. Force a native redraw
; even when the two map samples have identical contents. The UI thread
; owns the view and its live window; do not invalidate the content's
; cached window handle while a queued open/close notification is pending.
; Queue behind geometry changes, coalescing only adjacent redraws.
PeekGraphForceRedraw proc near
    uses ax,bx,cx,dx,si,di,bp,es
    .enter
        tst     ds:[pkInfoOpen]
        jz      done
        cmp     ds:[pkInfoTab], 4
        jne     done
        tst     ds:[peekMapMode]
        jz      done
        GetResourceHandleNS PeekMapGraphView, bx
        mov     si, offset PeekMapGraphView
        mov     ax, MSG_GEN_VIEW_REDRAW_CONTENT
        mov     di, mask MF_FORCE_QUEUE or mask MF_CHECK_DUPLICATE or mask MF_CHECK_LAST_ONLY
        push    ds
        call    ObjMessage
        pop     ds
done:
    .leave
    ret
PeekGraphForceRedraw endp

;
; DS = dgroup, graph visible. Measure on changed snapshots and invalidate
; the native content. Send a queued view-bounds message only when height
; changes (including the initial view); never synchronously call the UI
; thread's view and wait for a potential callback into our content.
;
PeekGraphRefresh proc near
    uses ax,bx,cx,dx,si,di,bp,es
    .enter
        tst     ds:[peekGraphHeight]
        jz      update
        mov     al, ds:[peekDetailsValid]
        cmp     al, ds:[peekGraphValid]
        jne     update
        mov     ax, ds:[peekMapCount]
        cmp     ax, ds:[peekMapPriorCount]
        jne     update
        ; All displayed fields, including the one-sample marker, are
        ; unchanged. Avoid needless full-view redraw on slow systems.
        mov     cx, ax
        tst     cx
        LONG jz done
        shl     cx, 1
        shl     cx, 1
        add     cx, ax                  ; five words per entry
        segmov  es, ds
        mov     si, offset peekMapRows
        mov     di, offset peekMapPriorRows
        cld
        repe    cmpsw
        LONG je done
update:
        mov     al, ds:[peekDetailsValid]
        mov     ds:[peekGraphValid], al
        clr     di                      ; measure, no drawing
        call    PeekGraphLayout
        cmp     ax, ds:[peekGraphHeight]
        LONG je invalidate
        mov     ds:[peekGraphHeight], ax

        call    PeekGraphGetWidth
        mov     dx, ax
        mov     ax, MSG_VIS_SET_SIZE
        PeekUI  PeekMapGraphContent

        sub     sp, size RectDWord
        mov     bp, sp
        clr     ax
        mov     ss:[bp].RD_left.low, ax
        mov     ss:[bp].RD_left.high, ax
        mov     ss:[bp].RD_top.low, ax
        mov     ss:[bp].RD_top.high, ax
        mov     ss:[bp].RD_right.high, ax
        mov     ss:[bp].RD_bottom.high, ax
        call    PeekGraphGetWidth
        mov     ss:[bp].RD_right.low, cx
        mov     ax, ds:[peekGraphHeight]
        mov     ss:[bp].RD_bottom.low, ax
        GetResourceHandleNS PeekMapGraphView, bx
        mov     si, offset PeekMapGraphView
        mov     ax, MSG_GEN_VIEW_SET_DOC_BOUNDS
        mov     dx, size RectDWord
        mov     di, mask MF_STACK or mask MF_FORCE_QUEUE
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size RectDWord

        tst     ds:[peekGraphResetOrigin]
        jz      invalidate
        mov     ds:[peekGraphResetOrigin], 0
        ; Queue after document bounds; the view may not yet be realized.
        sub     sp, size PointDWord
        mov     bp, sp
        clr     ax
        mov     ss:[bp].PD_x.low, ax
        mov     ss:[bp].PD_x.high, ax
        mov     ss:[bp].PD_y.low, ax
        mov     ss:[bp].PD_y.high, ax
        GetResourceHandleNS PeekMapGraphView, bx
        mov     si, offset PeekMapGraphView
        mov     ax, MSG_GEN_VIEW_SET_ORIGIN
        mov     dx, size PointDWord
        mov     di, mask MF_STACK or mask MF_FORCE_QUEUE
        push    ds
        call    ObjMessage
        pop     ds
        add     sp, size PointDWord
invalidate:
        ; One full viewport redraw, ordered after new bounds/origin.
        ; The exposed handler clears any part beyond a shrinking map.
        call    PeekGraphForceRedraw
done:
    .leave
    ret
PeekGraphRefresh endp

; Set CX to the native document width for the chosen graph orientation.
PeekGraphGetWidth proc near
        mov     cx, PEEK_GRAPH_WIDTH
        tst     ds:[peekGraphVertical]
        jz      done
        mov     cx, PEEK_GRAPH_VERT_WIDTH
done:
        ret
PeekGraphGetWidth endp

;
; Native exposed/redraw handler. GState is supplied by the VisContent;
; neither retain nor destroy it. All direct drawing is clipped and uses
; the default VGA palette. Clear the full update region before drawing,
; unlike painting just populated rectangles (which would leave trails).
;
PeekGraphDraw method dynamic PeekMemoryGraphClass, MSG_VIS_DRAW
    uses ax,bx,cx,dx,si,di,bp,ds,es
    .enter
        mov     di, bp
        mov     bx, ds:[LMBH_handle]
        call    GeodeGetDGroupDS
        call    GrGetMaskBounds
        jc      done
        mov     ds:[peekGraphClipLeft], ax
        mov     ds:[peekGraphClipRight], cx
        mov     ds:[peekGraphClipTop], bx
        mov     ds:[peekGraphClipBottom], dx

        ; This childless VisContent is drawn using the temporary GState
        ; supplied by native view exposure. Avoid duplicating that state
        ; with a no-error heap allocation while RAM is under pressure.
        push    ax
        mov     ax, CF_INDEX shl 8 or C_WHITE
        call    GrSetAreaColor
        pop     ax
        call    GrFillRect

        tst     ds:[pkInfoOpen]
        jz      done
        cmp     ds:[pkInfoTab], 4
        jne     done
        tst     ds:[peekMapMode]
        jz      done
        tst     ds:[peekDetailsValid]
        jz      done
        mov     cx, FID_BERKELEY
        mov     dx, 12
        clr     ah
        call    GrSetFont
        call    PeekGraphLayout
done:
    .leave
    ret
PeekGraphDraw endm

;
; Pressing a tile selects its stable identity. Hit-test document
; coordinates against the same wrapping geometry as the renderer.
; Open the inspector on a native double press only if it still hits
; the previously selected handle, owner and size (the map may
; reflow or exchange handles between the two presses).
;
PeekGraphStartSelect method dynamic PeekMemoryGraphClass, MSG_META_START_SELECT
    uses bx,cx,dx,si,di,bp,ds,es
    .enter
        mov     bx, ds:[LMBH_handle]
        call    GeodeGetDGroupDS
        tst     ds:[pkInfoOpen]
        jz      done
        tst     ds:[peekBlockInfoOpen]
        jnz     done
        cmp     ds:[pkInfoTab], 4
        jne     done
        tst     ds:[peekMapMode]
        jz      done
        tst     ds:[peekDetailsValid]
        jz      done
        mov     ds:[peekGraphClickX], cx
        mov     ds:[peekGraphClickY], dx
        mov     di, PEEK_GRAPH_HIT
        call    PeekGraphLayout
        ; AX is zero if no tile was hit (clear any selection).
        tst     ax
        jz      singlePress
        test    bp, mask BI_DOUBLE_PRESS
        jz      singlePress
        tst     ds:[peekBlockGone]
        jnz     singlePress
        cmp     ax, ds:[peekBlockSelID]
        jne     singlePress
        mov     si, ds:[peekGraphHitRow]
        mov     bx, ds:[si].PM_owner
        cmp     bx, ds:[peekBlockSelOwner]
        jne     singlePress
        mov     bx, ds:[si].PM_size
        cmp     bx, ds:[peekBlockSelSize]
        jne     singlePress
        call    PeekBlockSelectByID
        jc      done
        call    PeekBlockOpenSelected
        jmp     short done
singlePress:
        call    PeekBlockSelectByID
done:
        mov     ax, mask MRF_PROCESSED
    .leave
    ret
PeekGraphStartSelect endm

;
; DS = dgroup, DI = GState to draw, or 0 to measure. AX = total height.
; DI = PEEK_GRAPH_HIT tests peekGraphClickX/Y and returns AX = hit ID
; (0 for none); peekGraphHitRow then gives the row offset for that ID.
; Wrap each tier's horizontal stack to the next line, or stack the tiles
; vertically within a fixed-width tier column. Headers sum logical size of the
; visible/tracked set, and do not claim physical allocated storage.
;
PeekGraphLayout proc near
    uses bx,cx,dx,si
    .enter
        clr     ds:[peekGraphTier]
        clr     ds:[peekGraphDocHeight]
        mov     ds:[peekGraphLane], 3
nextTier:
        mov     ax, ds:[peekGraphLane]
        tst     ds:[peekGraphVertical]
        jz      horizontal
        mov     ds:[peekGraphX], ax
        mov     ds:[peekGraphY], PEEK_GRAPH_COL_TOP
        jmp     short sum
horizontal:
        mov     ds:[peekGraphY], ax
        mov     ds:[peekGraphX], PEEK_GRAPH_LEFT
sum:
        clr     ds:[peekGraphParasLow]
        clr     ds:[peekGraphParasHigh]
        mov     si, offset peekMapRows
        mov     cx, ds:[peekMapCount]
        tst     cx
        LONG jz finishTier
nextBlock:
        mov     al, ds:[si].PM_tier
        and     al, PEEK_MAP_TIER_MASK
        cmp     al, {byte} ds:[peekGraphTier]
        LONG jne skipBlock

        mov     ax, ds:[si].PM_size
        add     ds:[peekGraphParasLow], ax
        adc     ds:[peekGraphParasHigh], 0
        ; In horizontal mode approximate size by width; in vertical
        ; mode by height. Preserve a minimum label area in either case.
        push    cx
        mov     cl, 5                   ; 2 px per KB (32 paras)
        shr     ax, cl
        pop     cx
        tst     ds:[peekGraphVertical]
        jz      sizeWidth
        add     ax, PEEK_GRAPH_ROW
        cmp     ax, PEEK_GRAPH_COL_MAX
        jbe     haveHeight
        mov     ax, PEEK_GRAPH_COL_MAX
haveHeight:
        mov     ds:[peekGraphTileHeight], ax
        mov     ds:[peekGraphWidth], PEEK_GRAPH_TILE_MAX
        jmp     short havePosition
sizeWidth:
        mov     ds:[peekGraphTileHeight], PEEK_GRAPH_ROW
        ; Only the 1008-byte block needs four decimal digits below 1 KB.
        add     ax, PEEK_GRAPH_TILE_MIN
        cmp     ds:[si].PM_size, 63
        jne     fixedWidth
        add     ax, 7
fixedWidth:
        test    ds:[si].PM_tier, PEEK_MAP_FIXED
        jz      boundWidth
        add     ax, PEEK_GRAPH_FIXED_EXTRA
boundWidth:
        cmp     ax, PEEK_GRAPH_TILE_MAX
        jbe     haveWidth
        mov     ax, PEEK_GRAPH_TILE_MAX
haveWidth:
        mov     ds:[peekGraphWidth], ax
        add     ax, ds:[peekGraphX]
        cmp     ax, PEEK_GRAPH_RIGHT
        jbe     havePosition
        mov     ds:[peekGraphX], PEEK_GRAPH_LEFT
        add     ds:[peekGraphY], PEEK_GRAPH_ROW
havePosition:
        tst     di
        jz      advance
        cmp     di, PEEK_GRAPH_HIT
        jne     drawTile
        ; Compare inclusive outline bounds, excluding inter-tile gaps.
        call    PeekGraphTestTile
        jnc     advance
        mov     ax, ds:[si].PM_handle
        mov     ds:[peekGraphHitRow], si
        jmp     hitDone
drawTile:
        mov     ax, ds:[peekGraphX]
        cmp     ax, ds:[peekGraphClipRight]
        jg      advance
        add     ax, ds:[peekGraphWidth]
        cmp     ax, ds:[peekGraphClipLeft]
        jl      advance
        mov     ax, ds:[peekGraphY]
        cmp     ax, ds:[peekGraphClipBottom]
        jg      advance
        add     ax, ds:[peekGraphTileHeight]
        cmp     ax, ds:[peekGraphClipTop]
        jl      advance
        call    PeekGraphTile
advance:
        tst     ds:[peekGraphVertical]
        jz      advanceHorizontal
        mov     ax, ds:[peekGraphTileHeight]
        add     ds:[peekGraphY], ax
        jmp     short skipBlock
advanceHorizontal:
        mov     ax, ds:[peekGraphWidth]
        add     ds:[peekGraphX], ax
        inc     ds:[peekGraphX]
skipBlock:
        add     si, size PeekMapEntry
        dec     cx
        LONG jnz nextBlock
finishTier:
        mov     ax, ds:[peekGraphY]
        tst     ds:[peekGraphVertical]
        jz      finishHorizontal
        add     ax, 2
        cmp     ax, ds:[peekGraphDocHeight]
        jbe     columnLabel
        mov     ds:[peekGraphDocHeight], ax
columnLabel:
        tst     di
        jz      nextColumn
        cmp     di, PEEK_GRAPH_HIT
        je      nextColumn
        call    PeekGraphLabel
nextColumn:
        mov     ax, ds:[peekGraphLane]
        add     ax, PEEK_GRAPH_COL_PITCH
        jmp     short nextLane
finishHorizontal:
        add     ax, PEEK_GRAPH_ROW+2
        mov     bx, ds:[peekGraphLane]
        add     bx, PEEK_GRAPH_LANE_MIN
        cmp     ax, bx
        jae     laneHeight
        mov     ax, bx
laneHeight:
        mov     ds:[peekGraphY], ax     ; next lane start
        tst     di
        jz      next
        cmp     di, PEEK_GRAPH_HIT
        je      next
        call    PeekGraphLabel
next:
        mov     ax, ds:[peekGraphY]
nextLane:
        mov     ds:[peekGraphLane], ax
        inc     ds:[peekGraphTier]
        cmp     ds:[peekGraphTier], PEEK_GRAPH_TIER_COUNT
        LONG jb nextTier
        cmp     di, PEEK_GRAPH_HIT
        je      missedAll
        tst     ds:[peekGraphVertical]
        jz      hitDone
        mov     ax, ds:[peekGraphDocHeight]
        jmp     short hitDone
missedAll:
        clr     ax
hitDone:
    .leave
    ret
PeekGraphLayout endp

; Return CF set if the document point is within the current tile's
; drawn rectangle (inclusive). Do not include the row/lane gaps.
PeekGraphTestTile proc near
    uses ax,bx,cx,dx
    .enter
        call    PeekGraphTileRect
        cmp     ds:[peekGraphClickX], ax
        jb      missed
        cmp     ds:[peekGraphClickX], cx
        ja      missed
        cmp     ds:[peekGraphClickY], bx
        jb      missed
        cmp     ds:[peekGraphClickY], dx
        ja      missed
        stc
        jmp     short done
missed:
        clc
done:
    .leave
    ret
PeekGraphTestTile endp

;
; Draw one tile at the measured position, and print its ID and size.
; Create no per-tile GState or graphics string. All callers' registers,
; including the scan pointer and count, remain intact.
;
PeekGraphTile proc near
    uses ax,bx,cx,dx,si,es
    .enter
        mov     bx, ds:[peekGraphTier]
        mov     al, cs:[peekGraphColors+bx]
        mov     ah, CF_INDEX
        call    GrSetAreaColor
        call    PeekGraphTileRect
        call    GrFillRect

        mov     ax, CF_INDEX shl 8 or C_BLACK
        cmp     ds:[si].PM_previous, PEEK_TIER_NONE
        je      outline
        mov     al, C_RED
outline:
        call    GrSetLineColor
        call    PeekGraphTileRect
        call    GrDrawRect
        cmp     ds:[si].PM_previous, PEEK_TIER_NONE
        je      idText
        inc     ax
        inc     bx
        dec     cx
        dec     dx
        call    GrDrawRect              ; movement remains clear in mono
        mov     al, ds:[si].PM_previous
        cmp     al, PEEK_TIER_DISCARD
        ja      idText
        cmp     al, {byte} ds:[peekGraphTier]
        je      idText                  ; relocated within current tier
        clr     ah
        mov     bx, ax
        mov     al, cs:[peekGraphColors+bx]
        mov     ah, CF_INDEX
        call    GrSetAreaColor
        call    PeekGraphTileRect
        add     ax, 2
        sub     cx, 2
        sub     dx, 2
        mov     bx, dx
        sub     bx, 2
        call    GrFillRect              ; lower stripe = former tier

idText:
        ; Give a selected tile a dark blue interior and white label.
        ; Leave the colored outer edge, red move outline and lower
        ; previous-tier stripe intact. On monochrome this still has
        ; the same high-contrast inverse label as a selected row.
        tst     ds:[peekBlockGone]
        jnz     normalText
        mov     ax, ds:[si].PM_handle
        cmp     ax, ds:[peekBlockSelID]
        jne     normalText
        mov     ax, ds:[si].PM_owner
        cmp     ax, ds:[peekBlockSelOwner]
        jne     normalText
        mov     ax, ds:[si].PM_size
        cmp     ax, ds:[peekBlockSelSize]
        jne     normalText
        mov     ax, CF_INDEX shl 8 or C_BLUE
        call    GrSetAreaColor
        call    PeekGraphTileRect
        add     ax, 2
        add     bx, 2
        sub     cx, 2
        sub     dx, 5
        call    GrFillRect
        mov     ax, CF_INDEX shl 8 or C_WHITE
        jmp     short textColor
normalText:
        mov     ax, CF_INDEX shl 8 or C_BLACK
        cmp     ds:[peekGraphTier], PEEK_TIER_DISCARD
        jne     textColor
        mov     al, C_WHITE
textColor:
        call    GrSetTextColor
        push    di
        segmov  es, ds
        mov     di, offset peekGraphText
        cld
        test    ds:[si].PM_tier, PEEK_MAP_FIXED
        jz      idDigits
        mov     al, '!'
        stosb
idDigits:
        mov     ax, ds:[si].PM_handle
        call    PeekAppendHex
        mov     al, ' '
        stosb
        mov     ax, ds:[si].PM_size
        cmp     ax, 64
        jae     sizeKB
        mov     cl, 4
        shl     ax, cl
        call    PeekAppendWord
        mov     al, 'B'
        jmp     short sizeUnit
sizeKB:
        ; Logical size in KB, truncated to one decimal place.
        ; Print exact bytes below one KB; omit a zero decimal digit.
        mov     bx, ax
        mov     cl, 6
        shr     ax, cl
        call    PeekAppendWord
        mov     ax, bx
        and     al, 3fh
        mov     bl, 10
        mul     bl
        shr     ax, cl
        tst     al
        jz      wholeKB
        mov     ah, al
        mov     al, '.'
        stosb
        mov     al, ah
        add     al, '0'
        stosb
wholeKB:
        mov     al, 'K'
sizeUnit:
        stosb
        ; GrDrawText accepts a counted string, so no terminator or
        ; larger buffer is needed for even the longest tile label.
        mov     cx, di
        sub     cx, offset peekGraphText
        pop     di

        mov     ax, ds:[peekGraphX]
        add     ax, 4
        mov     bx, ds:[peekGraphY]
        add     bx, 2
        mov     si, offset peekGraphText
        call    GrDrawText
    .leave
    ret
PeekGraphTile endp

; Return AX/BX/CX/DX = tile rectangle.
PeekGraphTileRect proc near
        mov     ax, ds:[peekGraphX]
        mov     bx, ds:[peekGraphY]
        mov     cx, ax
        add     cx, ds:[peekGraphWidth]
        dec     cx
        mov     dx, bx
        add     dx, ds:[peekGraphTileHeight]
        sub     dx, 2
        ret
PeekGraphTileRect endp

;
; Label each lane even if it contains no represented blocks. The colored
; key beside the title uses the same color as the tile and previous-tier stripe.
; Summation is 32-bit to avoid overflow at the 192-record limit.
;
PeekGraphLabel proc near
    uses ax,bx,cx,dx,si,es
    .enter
        mov     ax, 4
        mov     bx, ds:[peekGraphLane]
        tst     ds:[peekGraphVertical]
        jz      labelPosition
        mov     ax, bx
        mov     bx, 3
        cmp     ax, ds:[peekGraphClipRight]
        LONG jg done
        mov     cx, ax
        add     cx, PEEK_GRAPH_COL_PITCH
        cmp     cx, ds:[peekGraphClipLeft]
        LONG jl done
labelPosition:
        mov     ds:[peekGraphLabelX], ax
        mov     ds:[peekGraphLabelY], bx
        cmp     bx, ds:[peekGraphClipBottom]
        LONG jg done
        add     bx, PEEK_GRAPH_LANE_MIN
        cmp     bx, ds:[peekGraphClipTop]
        LONG jl divider

        mov     bx, ds:[peekGraphTier]
        mov     al, cs:[peekGraphColors+bx]
        mov     ah, CF_INDEX
        call    GrSetAreaColor
        mov     ax, ds:[peekGraphLabelX]
        mov     cx, ax
        add     cx, 7
        mov     bx, ds:[peekGraphLabelY]
        add     bx, 3
        mov     dx, bx
        add     dx, 9
        call    GrFillRect
        mov     ax, CF_INDEX shl 8 or C_BLACK
        call    GrSetLineColor
        mov     ax, ds:[peekGraphLabelX]
        mov     cx, ax
        add     cx, 7
        call    GrDrawRect

        mov     ax, CF_INDEX shl 8 or C_BLACK
        call    GrSetTextColor
        mov     bx, ds:[peekGraphTier]
        shl     bx, 1
        mov     si, cs:[peekGraphNames+bx]
        mov     ax, ds:[peekGraphLabelX]
        add     ax, 11
        mov     bx, ds:[peekGraphLabelY]
        clr     cx
        call    GrDrawText

        ; 32-bit paragraph sum converted to rounded-down KB. If above
        ; 65535 KB show the saturation explicitly, not a wrapped total.
        push    di
        segmov  es, ds
        mov     di, offset peekGraphText
        cld
        mov     ax, ds:[peekGraphParasLow]
        mov     dx, ds:[peekGraphParasHigh]
        tst     dx
        jnz     large
        cmp     ax, 64
        jae     convert
        tst     ax
        jz      decimal
        mov     al, '<'
        stosb
        mov     ax, 1
        jmp     short decimal
large:
convert:
        mov     cx, 6
shift:
        shr     dx, 1
        rcr     ax, 1
        loop    shift
        tst     dx
        jz      decimal
        mov     ax, 65535
        call    PeekAppendWord
        mov     al, '+'
        stosb
        jmp     short unit
decimal:
        call    PeekAppendWord
unit:
        mov     al, ' '
        stosb
        mov     al, 'K'
        stosb
        mov     al, 'B'
        stosb
        clr     al
        stosb
        pop     di
        mov     ax, ds:[peekGraphLabelX]
        add     ax, 11
        mov     bx, ds:[peekGraphLabelY]
        add     bx, 15
        mov     si, offset peekGraphText
        clr     cx
        call    GrDrawText
divider:
        ; Vertical columns have a fixed header and their own whitespace.
        tst     ds:[peekGraphVertical]
        jnz     done
        ; The end-of-lane separator can be visible while its label is
        ; above the viewport, so test the separator separately.
        mov     bx, ds:[peekGraphY]
        dec     bx
        cmp     bx, ds:[peekGraphClipTop]
        jl      done
        cmp     bx, ds:[peekGraphClipBottom]
        jg      done
        mov     ax, CF_INDEX shl 8 or C_LIGHT_GRAY
        call    GrSetLineColor
        mov     ax, 3
        mov     cx, PEEK_GRAPH_WIDTH-3
        mov     dx, bx
        call    GrDrawLine
done:
    .leave
    ret
PeekGraphLabel endp

PeekCode ends
