#!/usr/bin/env python3
"""令牌漂移检测：防止 Layout / DS 两套令牌再次分裂。

用法：python3 tools/check-token-drift.py
退出码 0 = 无漂移；1 = 有漂移（CI 应失败）

检查项：
  1) Layout.swift 里的视觉尺度常量是否已转发到 DS（组件尺寸白名单除外）
  2) Views 下是否还有裸 Color.x.opacity（应走 DS.Palette）
  3) Views 下是否还有裸 font(.system(size:)) 且无同行注释
  4) DS 令牌是否被真正使用（除 DesignTokens 外无 .name 引用 = 死令牌）
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VIEWS = os.path.join(ROOT, 'ios', 'ios-shell', 'Views')
STORAGE = os.path.join(ROOT, 'ios', 'ios-shell', 'Storage')

# 组件尺寸 / 结构值：不是视觉尺度，允许裸数字
SIZE_WHITELIST = {
    'dockHeight', 'dockSideMargin', 'dockPlayKey', 'dockBaseline',
    'miniBarSideMargin', 'miniBarCover', 'thumbHeader', 'coverURL',
    'thumbRow', 'thumbContinue', 'thumbCard', 'hitTarget',
}


def read(path):
    try:
        with open(path, encoding='utf-8') as f:
            return f.read()
    except OSError:
        return ''


def swift_files(directory):
    for dirpath, _, filenames in os.walk(directory):
        for name in filenames:
            if name.endswith('.swift'):
                yield os.path.join(dirpath, name)


problems = []

# 1) Layout 里的裸数字（视觉尺度未转发）
layout = read(os.path.join(STORAGE, 'Layout.swift'))
for m in re.finditer(r'static let (\w+): CGFloat = ([0-9.]+)', layout):
    name, val = m.group(1), m.group(2)
    if name in SIZE_WHITELIST:
        continue
    problems.append('[尺度] Layout.%s = %s 仍是裸数字 -> 转发到 DS.*' % (name, val))

# 2) Views 下裸 Color.opacity
for path in swift_files(VIEWS):
    for i, line in enumerate(read(path).split('\n'), 1):
        if re.search(r'Color\.(white|black|gray|blue|green|orange|red|indigo|yellow|purple)\.opacity', line):
            if '//' in line.split('Color.')[0]:
                continue
            rel = os.path.relpath(path, ROOT)
            problems.append('[颜色] %s:%d 裸 Color.opacity -> DS.Palette' % (rel, i))

# 3) Views 下裸 font(.system(size:)) 且同行无注释
for path in swift_files(VIEWS):
    for i, line in enumerate(read(path).split('\n'), 1):
        if 'font(.system(size:' in line and '//' not in line:
            rel = os.path.relpath(path, ROOT)
            problems.append('[字号] %s:%d 裸字号 -> DS.Font 或加同行注释' % (rel, i))

# 4) 死令牌：只看非 DesignTokens 的文件，且 .name 后面不能紧跟标识符字符
tokens = read(os.path.join(STORAGE, 'DesignTokens.swift'))
other = ''.join(
    read(p) for p in swift_files(os.path.join(ROOT, 'ios'))
    if not p.endswith('DesignTokens.swift')
)
for m in re.finditer(r'static let (\w+)(?:: [\w.]+)? = ', tokens):
    name = m.group(1)
    if name in ('light', 'dark'):
        continue
    pattern = r'\.' + re.escape(name) + r'(?![\w])'
    if not re.search(pattern, other):
        problems.append('[死令牌] DS.%s 定义后无人使用' % name)

if problems:
    counts = {}
    for p in problems:
        kind = p.split(']')[0] + ']'
        counts[kind] = counts.get(kind, 0) + 1
    print('发现 %d 个令牌漂移：' % len(problems))
    for kind in sorted(counts):
        print('  %s %d 处' % (kind, counts[kind]))
    print()
    for p in problems:
        print('  ' + p)
    sys.exit(1)

print('PASS: 令牌无漂移')
