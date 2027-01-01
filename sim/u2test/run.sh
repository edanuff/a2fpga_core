#!/bin/sh
# U2TEST bench: the Apple II test program (apple2/u2test) on an emulated 6502
# against a model of the Uthernet II card and tools/u2test_server.py.
# Requires cc65 (ca65, ld65) and python3 with py65.
set -e
cd "$(dirname "$0")"
../../apple2/u2test/build.sh
python3 test_u2test.py | tee u2test_run.log
grep -q "all u2test bench checks passed" u2test_run.log
