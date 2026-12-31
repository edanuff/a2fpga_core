#!/bin/sh
# Build U2TEST.SYSTEM and its disk images. Needs cc65 (ca65, ld65) and python3.
#
#   ./build.sh                               program-only images u2test.po / u2test.dsk
#   PRODOS_IMAGE=/path/to/prodos.dsk ./build.sh
#                                            also u2test_boot.po / .dsk, which boot straight
#                                            into the test (boot blocks and PRODOS are copied
#                                            from the image named). Without it the committed
#                                            u2test_boot.* are left as they are: rebuild them
#                                            whenever u2test.s changes.
set -e
cd "$(dirname "$0")"
mkdir -p build

ca65 -t none -l build/u2test.lst -o build/u2test.o u2test.s
ld65 -C u2test.cfg -m build/u2test.map -o build/U2TEST.SYSTEM build/u2test.o
echo "build/U2TEST.SYSTEM: $(wc -c < build/U2TEST.SYSTEM | tr -d ' ') bytes"

python3 mkdisk.py build/U2TEST.SYSTEM u2test.po u2test.dsk
echo "u2test.po, u2test.dsk: volume /U2TEST with U2TEST.SYSTEM (not bootable: prints how to start it)"

if [ -n "$PRODOS_IMAGE" ]; then
    python3 mkdisk.py build/U2TEST.SYSTEM u2test_boot.po u2test_boot.dsk \
        --boot-from "$PRODOS_IMAGE"
    echo "u2test_boot.po, u2test_boot.dsk: bootable"
else
    echo "PRODOS_IMAGE not set: u2test_boot.po / .dsk NOT rebuilt"
fi
