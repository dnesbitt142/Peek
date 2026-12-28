;
; SPDX-License-Identifier: Apache-2.0
;
; Native memory lane row renderer for the selected application's live blocks.
; Reuse the ExtUITable row scratch and formatter; no new graphics library.

udata segment
; Every row initializes these before sending any synchronous draw calls.
PeekMapID          char 6 dup (?) ; !FFFF or FFFF, plus NUL
PeekMapSizeText    char 7 dup (?)
PeekMapTile        char 7 dup (?) ; [FFFF] or *FFFF, plus NUL
PeekMapCurrentTier byte ?
PeekMapOldTier     byte ?
udata ends

idata segment
PeekMapBlank       char 0
PeekMapRight       char "-->",0
PeekMapLeft        char "<--",0
PeekMapStatusOf    char " von ",0
PeekMapStatusEnd   char " Bl", 9Ah, "cken   Andere = unbekannt; Verworfen = nicht resident",0
PeekMapUnavailable char "Speicherabbild nicht verf", 9Fh, "gbar",0
idata ends

PeekCode segment resource

; First layout-pass fallback only; actual widths are supplied by ExtUI.
PeekMapInitialBounds word 0,46,98,155,212,264,336,393,450,520

;
; Build status in shared text buffer. Total includes blocks omitted from
; the bounded map; no claimed completeness when the count is smaller.
; DS:DX = ASCIIZ moniker copied synchronously by PeekLabel.
;
PeekMapFormatStatus proc near
        tst     ds:[peekDetailsValid]
        jnz     valid
        mov     dx, offset PeekMapUnavailable
        ret
valid:
        PeekTextBegin
        mov     ax, ds:[peekMapCount]
        call    PeekAppendWord
        mov     bx, offset PeekMapStatusOf
        call    PeekAppendText
        mov     ax, ds:[peekMapTotal]
        call    PeekAppendWord
        mov     bx, offset PeekMapStatusEnd
        call    PeekAppendText
        PeekTextEnd
PeekMapFormatStatus endp

;
; CX:DX = native table object, BP = row index. The map snapshot is
; stored sorted by handle ID. Only the occupied lane and (if observed)
; prior tier need text; the last empty cell finalises the normal ExtUI
; moniker without allocating a bitmap or a GState per block.
;
PeekDrawMapRow proc near
        uses ax,bx,cx,dx,si,di,bp,es
        .enter
        cmp     bp, ds:[peekMapCount]
        LONG jae done
        mov     ds:[PeekDrawList].handle, cx
        mov     ds:[PeekDrawList].chunk, dx
        mov     ds:[PeekDrawIndex], bp

        mov     ax, bp
        mov     bx, size PeekMapEntry
        mul     bx
        mov     si, ax
        add     si, offset peekMapRows
        mov     al, ds:[si].PM_tier
        and     al, PEEK_MAP_TIER_MASK
        cmp     al, PEEK_TIER_DISCARD
        jbe     validTier
        mov     al, PEEK_TIER_OTHER
validTier:
        mov     ds:[PeekMapCurrentTier], al
        mov     al, ds:[si].PM_previous
        mov     ds:[PeekMapOldTier], al

        segmov  es, ds
        cld
        mov     di, offset PeekMapID
        test    ds:[si].PM_tier, PEEK_MAP_FIXED
        jz      idDigits
        mov     al, '!'
        stosb
idDigits:
        mov     ax, ds:[si].PM_handle
        call    PeekAppendHex
        clr     al
        stosb
        mov     di, offset PeekMapSizeText
        mov     ax, ds:[si].PM_size
        call    PeekAppendKBNumber
        clr     al
        stosb
        ; Distinguish relocations from stable blocks with the leading
        ; asterisk. The same hex ID remains associated with its row.
        mov     di, offset PeekMapTile
        mov     al, ds:[PeekMapCurrentTier]
        cmp     al, ds:[PeekMapOldTier]
        jne     stable
        mov     al, '*'
        stosb
        mov     ax, ds:[si].PM_handle
        call    PeekAppendHex
        jmp     short endTile
stable:
        mov     al, '['
        stosb
        mov     ax, ds:[si].PM_handle
        call    PeekAppendHex
        mov     al, ']'
        stosb
endTile:
        clr     al
        stosb

        ; Ask the native library for live field rectangles, just as the
        ; main table does. The early layout pass can have zero width;
        ; use the matching 520px header geometry for that pass only.
        mov     ax, 9
        call    PeekGetFieldBounds
        cmp     ds:[bx].R_right, 8
        ja      haveBounds
        mov     si, offset PeekMapInitialBounds
        mov     cx, 9
        call    PeekFallbackFieldBounds
haveBounds:
        mov     bx, offset PeekTableBounds
        mov     cx, 9
        call    PeekPadFields

        mov     bx, offset PeekMapID
        mov     cx, offset PeekTableBounds
        clr     dx
        clr     ax
        call    PeekDrawTableField
        mov     bx, offset PeekMapSizeText
        mov     cx, offset PeekTableBounds + size Rectangle
        mov     dx, 1
        clr     ax
        call    PeekDrawTableField

        ; Draw the occupied cell; on a cross-tier move draw an arrow in
        ; the previous cell. Other lane cells are left entirely blank,
        ; including those between the previous and current position.
        mov     dx, 2
        mov     cx, offset PeekTableBounds + 2*size Rectangle
lane:
        mov     ax, dx
        sub     ax, 2
        mov     bx, offset PeekMapTile
        cmp     al, ds:[PeekMapCurrentTier]
        je      draw
        mov     bx, offset PeekMapRight
        cmp     al, ds:[PeekMapOldTier]
        jne     blank
        cmp     al, ds:[PeekMapCurrentTier]
        jb      draw
        mov     bx, offset PeekMapLeft
        jmp     short draw
blank:
        ; An empty last cell still closes the current row GString.
        cmp     dx, 8
        jne     next
        mov     bx, offset PeekMapBlank
draw:
        clr     ax
        cmp     dx, 8
        jne     notFinal
        dec     ax
notFinal:
        push    cx, dx
        call    PeekDrawTableField
        pop     cx, dx
next:
        inc     dx
        add     cx, size Rectangle
        cmp     dx, 9
        jb      lane
done:
        .leave
        ret
PeekDrawMapRow endp

PeekCode ends
