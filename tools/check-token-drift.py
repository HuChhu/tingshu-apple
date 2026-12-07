#!/usr/bin/env python3
"""令牌漂移检测：防止 Layout / DS 两套令牌再次分裂。

用法：python3 tools/check-token-drift.py [--fix-hint]
退出码 0 = 无漂移；1 = 有漂移（CI 应失败）

检查项：
  1) Layout.swift 里的视觉尺度常量是否已转发到 DS（组件尺寸白名单除外）
  2) Views 下是否还有裸 Color.x.opacity（应走 DS.Palette）
  3) Views 下是否还有裸 font(.system(size:)) 且无注释说明
  4) DS 令牌是否被真正使用（定义了没人用 = 死令牌）
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VIEWS = os.path.join(ROOT, 'ios/ios-shell/Views')
STORAGE = os.path.join(ROOT, 'ios/ios-shell/Storage')

# 组件尺寸 / 结构值：不是视觉尺度，允许裸数字
SIZE_WHITELIST = {
    'dockHeight', 'dockSideMargin', 'dockPlayKey', 'dockBaseline',
    'miniBarSideMargin', 'miniBarCover', 'thumbHeader', 'coverURL',
    'thumbRow', 'thumbContinue', 'thumbCard', 'hitTarget',
}

def read(p):
    try: return open(p, encoding='utf-8').read()
    except: return ''

def swift_files(d):
    for dp, _, fns in os.walk(d):
        for f in fns:
            if f.endswith('.swift'): yield os.path.join(dp, f)

problems = []

layout = read(os.path.join(STORAGE, 'Layout.swift'))
for m in re.finditer(r'static let (\w+): CGFloat = ([0-9.]+)', layout):
    name, val = m.group(1), m.group(2)
    if name in SIZE_WHITELIST: continue
    problems.append(f'[尺度] Layout.{name} = {val} 仍是裸数字 → 转发到 DS.*')

for p in swift_files(VIEWS):
    for i, line in enumerate(read(p).split('\n'), 1):
        if re.search(r'Color\.(white|black|gray|blue|green|orange|red|indigo|yellow|purple)\.opacity', line):
            if '//' in line.split('Color.')[0]: continue
            problems.append(f'[颜色] {os.path.relpath(p, ROOT)}:{i} 裸 Color.opacity → DS.Palette')

for p in swift_files(VIEWS):
    for i, line in enumerate(read(p).split('\n'), 1):
        if 'font(.system(size:' in line and '//' not in line:
            problems.append(f'[字号] {os.path.relpath(p, ROOT)}:{i} 裸字号 → DS.Font 或加注释说明')

tokens = read(os.path.join(STORAGE, 'DesignTokens.swift'))
all_swift = ''.join(read(p) for p in swift_files(os.path.join(ROOT, 'ios')))
for m in re.finditer(r'static let (\w+)(?:: [\w.]+)? = ', tokens):
    name = m.group(1)
    if name in ('light', 'dark'): continue
    if all_swift.count('.' + name) <= 1:
        problems.append(f'[死令牌] DS.{name} 定义后几乎无人使用')

if problems:
    by_kind = {}
    for p in problems:
        k = p.split(']')[0] + ']'
        by_kind[k] = by_kind.get(k, 0) + 1
    print(f'发现 {len(problems)} 个令牌漂移：')
    for k, n in sorted(by_kind.items()):
        print(f'  {k} {n} 处')
    print()
    for p in problems: print('  ' + p)
    sys.exit(1)
print('PASS: 令牌无漂移')