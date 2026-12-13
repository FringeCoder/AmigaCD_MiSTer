#!/bin/sh
# Assemble rtl/sim/system/asm/<name>.s for the 68000 into build/<name>.rom
# (512 KB, the Kickstart ROM's image at $F80000) and build/<name>.bin.
set -e
cd "$(dirname "$0")"
VASM=${VASM:-$(command -v vasmm68k_mot || echo /opt/amiga-cc/vbcc/bin/vasmm68k_mot)}
VLINK=${VLINK:-$(dirname "$VASM")/vlink}
R=$(cd ../../../.. && pwd)
RTG_DRIVER=$R/extra/rtg_driver
mkdir -p build
# vasm's source is no longer published (its author sends it on request
# only), so CI has no assembler: without one, the binaries committed in
# prebuilt/ are used. Rebuild and commit them when a .s here or
# extra/rtg_driver/MiSTer.card.asm changes (PREBUILT_UPDATE=1 copies them).
if [ ! -x "$VASM" ]; then
	for t in "$@"; do
		[ -f prebuilt/$t.bin ] || { echo "no vasm and no prebuilt/$t.bin" >&2; exit 1; }
		python3 -c "
b = open('prebuilt/$t.bin','rb').read()
open('build/$t.bin','wb').write(b)
open('build/$t.rom','wb').write(b + b'\xff' * (0x80000 - len(b)))
"
		echo "build/$t.rom (prebuilt)"
	done
	exit 0
fi
for t in "$@"; do
	if [ "$t" = t_rtg_p96 ]; then
		# One flat source instead of hunk objects and vlink: the test, then the
		# card, at the ROM's address; their xref/xdef and END lines dropped.
		sed 's/\r$//; /^[[:space:]]*xref[[:space:]]/d; /^[[:space:]]*[eE][nN][dD][[:space:]]*$/d' $t.s > build/${t}_flat.s
		sed 's/\r$//; /^[[:space:]]*xdef[[:space:]]/d' $RTG_DRIVER/MiSTer.card.asm > build/card_flat.s
		printf '\torg $F80000\n\tinclude "build/%s_flat.s"\n\tinclude "build/card_flat.s"\n' $t > build/${t}_all.s
		$VASM -quiet -m68020 -I. -I$RTG_DRIVER/include -Fbin -opt-fconst -nowarn=62 \
			-L build/$t.lst -o build/$t.bin build/${t}_all.s
	else
		$VASM -quiet -Fbin -m68000 -no-opt -L build/$t.lst -o build/$t.bin $t.s
	fi
	python3 -c "
b = open('build/$t.bin','rb').read()
assert len(b) <= 0x80000, 'image too big'
open('build/$t.rom','wb').write(b + b'\xff' * (0x80000 - len(b)))
"
	echo "build/$t.rom"
	if [ "${PREBUILT_UPDATE:-}" = 1 ]; then cp build/$t.bin prebuilt/$t.bin; fi
done
