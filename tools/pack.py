#!/usr/bin/env python3
"""
打包交付用 zip。保留脚本的可执行位，解开就能跑。

用法：python3 tools/pack.py
"""

import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(os.path.dirname(ROOT), "TeslaDrug-1.0.0.zip")
TOP = "TeslaDrug"

SKIP_DIRS = {".git", "build", "__pycache__", ".DS_Store", "xcuserdata"}
SKIP_FILES = {".DS_Store"}
EXECUTABLES = {"build_ipa.sh", "build_unsigned_ipa.sh", "gen_project.py",
               "check_project.py", "check_swift.py", "pack.py"}


def main():
    count = 0
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for base, dirs, files in os.walk(ROOT):
            dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
            for name in sorted(files):
                if name in SKIP_FILES:
                    continue
                full = os.path.join(base, name)
                rel = os.path.relpath(full, ROOT).replace("\\", "/")
                arc = f"{TOP}/{rel}"
                info = zipfile.ZipInfo.from_file(full, arc)
                mode = 0o755 if name in EXECUTABLES else 0o644
                info.external_attr = (mode | 0o100000) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                with open(full, "rb") as fh:
                    zf.writestr(info, fh.read())
                count += 1

    size = os.path.getsize(OUT)
    print(f"打包 {count} 个文件 -> {OUT}  ({size / 1024:.1f} KB)")

    # 顺手列一下顶层结构，方便核对
    print()
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        depth = os.path.relpath(base, ROOT).count(os.sep)
        if os.path.relpath(base, ROOT) == ".":
            depth = -1
        if depth > 1:
            continue
        indent = "  " * (depth + 1)
        print(f"{indent}{os.path.basename(base) or TOP}/")
        for name in sorted(files):
            if name in SKIP_FILES:
                continue
            print(f"{indent}  {name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
