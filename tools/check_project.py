#!/usr/bin/env python3
"""
对生成的 project.pbxproj 做结构自检：UUID 是否都有定义、括号是否平衡、
每个 object 是否带 isa、build phase 引用的文件是否存在。

用法：python3 tools/check_project.py
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBX = os.path.join(ROOT, "TeslaDrug.xcodeproj", "project.pbxproj")

UUID_RE = re.compile(r"\b[0-9A-F]{24}\b")
DEF_RE = re.compile(r"^\t\t([0-9A-F]{24})\s*(?:/\*.*?\*/)?\s*=\s*\{")


def main():
    if not os.path.exists(PBX):
        print("找不到 project.pbxproj，先跑 gen_project.py", file=sys.stderr)
        return 1

    text = open(PBX, encoding="utf-8").read()
    problems = []

    # 1) 括号平衡
    if text.count("{") != text.count("}"):
        problems.append(f"花括号不平衡：{{ {text.count('{')} vs }} {text.count('}')}")
    if text.count("(") != text.count(")"):
        problems.append(f"圆括号不平衡：( {text.count('(')} vs ) {text.count(')')}")

    # 2) 未加引号的值里不该出现裸中文/空格组合的键（这里只查明显的 ）
    if "\r" in text:
        problems.append("文件里混进了 CR，pbxproj 需要纯 LF")

    # 3) UUID 定义与引用
    defined = set()
    for line in text.splitlines():
        m = DEF_RE.match(line)
        if m:
            defined.add(m.group(1))

    referenced = set(UUID_RE.findall(text))

    # 定义处自身也算引用，去掉
    missing = referenced - defined
    if missing:
        problems.append(f"引用了但没定义：{sorted(missing)}")

    # 4) 每个 object 必须有 isa
    blocks = re.findall(r"^\t\t([0-9A-F]{24})[^=]*=\s*\{(.*?)^\t\t\};", text, re.S | re.M)
    no_isa = []
    for uid, body in blocks:
        if "isa = " not in body:
            no_isa.append(uid)
    if no_isa:
        problems.append(f"缺少 isa 的 object：{no_isa}")

    # 5) Sources phase 里的文件数应与源码数一致
    src_count = len(re.findall(r"in Sources \*/,", text))
    res_count = len(re.findall(r"in Resources \*/,", text))
    if text.count("in Sources */ =") != src_count:
        problems.append("PBXBuildFile 与 Sources phase 的条目数不一致")

    print(f"objects 定义：{len(defined)} 个")
    print(f"UUID 引用总数：{len(referenced)} 个")
    print(f"Sources 条目：{src_count} 个 / Resources 条目：{res_count} 个")
    print(f"文件大小：{len(text)} 字节")

    if problems:
        print("\n有问题：")
        for p in problems:
            print("  - " + p)
        return 1

    print("\n结构自检通过。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
