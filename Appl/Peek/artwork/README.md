# Peek native icon artwork

The approved Option 2 (Branch sockets) handle-map design replaces the old
circular-eye icon in 0.10.4.5. A handle register connects to three segmented
memory banks through a shared bus and explicit branch/connector sockets.
All four native matrices and PNGs are byte-for-byte copies of the approved
preview artwork. The two standard desktop monikers are 48x30; the two
tiny/tool monikers used by ISDESK and ISUI are 15x15. The tiny monochrome
variant uses a white edge for contrast on the selected black taskbar.

The text matrices are the source of truth: one ASCII hexadecimal nibble per
pixel, with dot (.) for transparent background pixels, one scanline per line.
Color indices 0=black, 7=light gray, 8=dark gray, A=light green, D=light violet,
E=yellow, F=white. The monochrome artwork uses 0/F and dot. The four PNGs
are native-size RGBA representations. The checkerboard in native-preview.png
illustrates transparency but is not part of the icon.

Run `python tests/make_icon_monikers.py` from the Peek directory to reproduce
UI/peekIcons.ui. Each scanline has a native GEOS BMT_MASK opacity mask, followed
by 1-bit or 4-bit pixel samples. PackBits is used when it is smaller than the
uncompacted data. The four GStrings share one movable, shared, read-only
resource. No runtime image decoder, extra resource handle or fixed memory
is introduced. No host graphics tools are required to build Peek.
