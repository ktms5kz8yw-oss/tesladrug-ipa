#!/usr/bin/env python3
"""
打一个"可直接上传到 GitHub"的仓库包：zip 的顶层就是仓库根，
.github/workflows 在正确位置，上传即触发编译。

用法：python3 tools/pack_repo.py
"""

import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(os.path.dirname(ROOT), "TeslaDrug-repo.zip")

SKIP_DIRS = {".git", "build", "out", "__pycache__", "xcuserdata", ".DS_Store"}
SKIP_FILES = {".DS_Store"}
EXECUTABLES = {"build_ipa.sh", "build_unsigned_ipa.sh", "gen_project.py",
               "check_project.py", "check_swift.py", "pack.py", "pack_repo.py"}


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
                info = zipfile.ZipInfo.from_file(full, rel)
                mode = 0o755 if name in EXECUTABLES else 0o644
                info.external_attr = (mode | 0o100000) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                with open(full, "rb") as fh:
                    zf.writestr(info, fh.read())
                count += 1

    size = os.path.getsize(OUT)
    print(f"打包 {count} 个文件 -> {OUT} ({size/1024:.1f} KB)")
    print("顶层结构（上传到 GitHub 后就是这个样子）：")
    with zipfile.ZipFile(OUT) as zf:
        tops = sorted({n.split("/")[0] for n in zf.namelist()})
        for t in tops:
            print(f"  {t}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
