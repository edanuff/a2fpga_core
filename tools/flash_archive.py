#!/usr/bin/env python3
"""flash_archive.py — keep a copy of every bitstream that goes onto a card.

Called by tools/fpga_stream.py and tools/flash.sh before they write.  A
fault seen on a card can only be chased if the exact file that was on it
still exists: scratch folders are purged and impl/pnr is overwritten by
the next build.

  python3 tools/flash_archive.py <file> <target> [tool]

Copies <file> and its siblings of the same stem (.fs, .bin, .rpt.txt) to
  $A2FPGA_FLASH_ARCHIVE (default ~/a2fpga-flash-archive)/<sha12>_<stem>/
once per distinct file, and appends one line per flash to flashes.log
there: time, target, tool, sha256, source path, git head.  Never fails
the flash: any error is printed and ignored.  A2FPGA_FLASH_ARCHIVE=off
disables it.
"""
import hashlib
import os
import pathlib
import shutil
import subprocess
import sys
import time


def _git(args, cwd):
    try:
        return subprocess.run(["git"] + args, cwd=cwd, capture_output=True,
                              text=True, timeout=10).stdout.strip()
    except Exception:
        return ""


def archive(path, target, tool="?"):
    """Archive `path`; returns the archive folder or None."""
    try:
        root = os.environ.get("A2FPGA_FLASH_ARCHIVE", "")
        if root.lower() == "off":
            return None
        root = pathlib.Path(root or "~/a2fpga-flash-archive").expanduser()
        path = pathlib.Path(path).resolve()
        sha = hashlib.sha256(path.read_bytes()).hexdigest()
        dest = root / f"{sha[:12]}_{path.stem}"
        new = not dest.exists()
        dest.mkdir(parents=True, exist_ok=True)
        if new:
            for sib in sorted(path.parent.glob(path.stem + ".*")):
                if sib.suffix in (".fs", ".bin") or sib.name.endswith(".rpt.txt"):
                    shutil.copy2(sib, dest / sib.name)
            meta = path.parent.parent.parent / "meta.txt"   # roll_farm results
            if meta.is_file():
                shutil.copy2(meta, dest / "meta.txt")
        here = pathlib.Path(__file__).resolve().parent
        head = _git(["rev-parse", "--short", "HEAD"], here)
        dirty = "+dirty" if _git(["status", "--porcelain", "-uno"], here) else ""
        line = (f"{time.strftime('%Y-%m-%d %H:%M:%S')}\t{target}\t{tool}\t"
                f"{sha}\t{path}\tcheckout={head}{dirty}\n")
        with open(root / "flashes.log", "a") as f:
            f.write(line)
        with open(dest / "flashes.log", "a") as f:
            f.write(line)
        print(f"archived {path.name} ({sha[:12]}) -> {dest}")
        return dest
    except Exception as e:  # never block a flash
        print(f"flash archive skipped: {e}")
        return None


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    archive(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "?")
