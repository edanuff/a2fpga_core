#!/bin/sh
# Build U2TEST.SYSTEM and its disk images. Needs cc65 (ca65, ld65) and python3.
#
#   ./build.sh                               program-only images u2test.po / u2test.dsk
#   PRODOS_IMAGE=/path/to/prodos.dsk ./build.sh
#                                            also build/u2test_boot.po / .dsk, which boot
#                                            straight into the test (PRODOS is copied from
#                                            the image named; it is not kept in this repo)
set -e
cd "$(dirname "$0")"
mkdir -p build

ca65 -t none -l build/u2test.lst -o build/u2test.o u2test.s
ld65 -C u2test.cfg -m build/u2test.map -o build/U2TEST.SYSTEM build/u2test.o
echo "build/U2TEST.SYSTEM: $(wc -c < build/U2TEST.SYSTEM | tr -d ' ') bytes"

python3 mkdisk.py build/U2TEST.SYSTEM u2test.po u2test.dsk
echo "u2test.po, u2test.dsk: volume /U2TEST with U2TEST.SYSTEM (not bootable: prints how to start it)"

if [ -n "$PRODOS_IMAGE" ]; then
    python3 mkdisk.py build/U2TEST.SYSTEM build/u2test_boot.po build/u2test_boot.dsk \
        --boot-from "$PRODOS_IMAGE"
    echo "build/u2test_boot.po, build/u2test_boot.dsk: bootable"
fi
