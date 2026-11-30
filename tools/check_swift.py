#!/usr/bin/env python3
"""
Swift 源码轻量自检：括号平衡、字符串未闭合、常见 ViewBuilder 误用。

不做真正的语法分析，只抓最常把工程卡在编译第一步的那几类错。

用法：python3 tools/check_swift.py
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "TeslaDrug")


def strip_literals(text):
    """去掉字符串字面量与注释，只留下结构字符，便于数括号。"""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == '"':
            # 可能是三引号
            if text[i:i + 3] == '"""':
                i += 3
                while i < n and text[i:i + 3] != '"""':
                    i += 1
                i += 3
                continue
            i += 1
            while i < n:
                if text[i] == '\\':
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                if text[i] == '\n':
                    break
                i += 1
            continue
        if text[i:i + 2] == '//':
            while i < n and text[i] != '\n':
                i += 1
            continue
        if text[i:i + 2] == '/*':
            i += 2
            while i < n and text[i:i + 2] != '*/':
                i += 1
            i += 2
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def check_file(path):
    problems = []
    text = open(path, encoding="utf-8").read()
    stripped = strip_literals(text)

    for open_ch, close_ch, label in [("{", "}", "花括号"), ("(", ")", "圆括号"), ("[", "]", "方括号")]:
        if stripped.count(open_ch) != stripped.count(close_ch):
            problems.append(
                f"{label}不平衡：{open_ch} {stripped.count(open_ch)} vs "
                f"{close_ch} {stripped.count(close_ch)}")

    # ViewBuilder 里不能用 guard ... else { return <View 表达式> }
    for m in re.finditer(
            r"guard\b[^\n]*\belse\s*\{[^}]*\breturn\s+(?:AnyView|EmptyView|Text|VStack|HStack|ZStack|Group)\b",
            text):
        line = text[:m.start()].count("\n") + 1
        problems.append(f"第 {line} 行：guard ... else 里 return 了 View 表达式，ViewBuilder 会报错")

    # 同一文件里 AnyView 与普通 View 混用属于设计问题，提醒一下
    if "AnyView(" in text:
        line = text[:text.index("AnyView(")].count("\n") + 1
        problems.append(f"第 {line} 行：出现 AnyView，检查是否把 some View 分支类型擦掉了")

    return problems


def main():
    files = []
    for base, _, names in os.walk(SRC):
        for name in names:
            if name.endswith(".swift"):
                files.append(os.path.join(base, name))
    files.sort()

    total = 0
    for path in files:
        rel = os.path.relpath(path, ROOT)
        issues = check_file(path)
        if issues:
            print(f"\n{rel}")
            for i in issues:
                print("  - " + i)
            total += len(issues)

    print(f"\n扫描 {len(files)} 个 Swift 文件。")
    if total:
        print(f"发现 {total} 处可疑。")
        return 1
    print("未发现结构性问题。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
