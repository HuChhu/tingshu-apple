#!/bin/bash
# Swift 静态预检：在 push 前跑，抓 CI 才会暴露的低级错误。
# 用法：./ios/precheck-swift.sh
set -u
FAIL=0

# [复查J R1] 以前在错误目录（例如 cd ios 后）跑，find 找不到文件、循环 0 次，
# 脚本照样打印 PASS 并 exit 0 —— 把"没检查"当成"检查通过"，比不跑更危险。
# 这里强制先定位仓库根并校验找到文件。
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || { echo "FAIL: 进不去仓库根 $ROOT"; exit 1; }
SWIFT_FILES=$(find ios -name '*.swift' 2>/dev/null)
SWIFT_COUNT=$(printf '%s
' "$SWIFT_FILES" | grep -c '\.swift$' || true)
if [ "$SWIFT_COUNT" -lt 10 ]; then
  echo "FAIL: 只找到 $SWIFT_COUNT 个 .swift（期望 40+），当前目录 $(pwd) 不对？"
  exit 1
fi
echo "扫描 $SWIFT_COUNT 个 Swift 文件"

# [复查J R4] 磁盘 .swift 必须在 pbxproj 的编译列表里。
# AudioEffects 曾经漏注册，本地看不出来、CI 直接 "Build input file cannot be found"。
PBX="ios/Tingshu.xcodeproj/project.pbxproj"
if [ -f "$PBX" ]; then
  MISSING=""
  for f in $SWIFT_FILES; do
    # ios/PlaybackTests 是独立 SwiftPM 包，不进 App target，跳过
    case "$f" in ios/PlaybackTests/*) continue;; esac
    base=$(basename "$f")
    grep -q "$base" "$PBX" || MISSING="$MISSING $f"
  done
  if [ -n "$MISSING" ]; then
    echo "FAIL: 以下文件不在 pbxproj 里:$MISSING"
    FAIL=1
  fi
else
  echo "FAIL: 找不到 $PBX"
  FAIL=1
fi

# [1.5.59 遗留 R3] PlaybackTests/Sources/UILogic/Layout.swift 是**手工副本**（不是 symlink）：
# 它测的是自己那份公式，app 侧改了公式而副本没跟，测试照样绿 = 假绿。
# 这里直接比「算底部留白的那几行」；副本哪天真改成 symlink 了，这段自动跳过。
LAYOUT_APP="ios/ios-shell/Storage/Layout.swift"
LAYOUT_COPY="ios/PlaybackTests/Sources/UILogic/Layout.swift"
if [ -L "$LAYOUT_COPY" ]; then
  echo "跳过 Layout 副本比对（已是 symlink）"
elif [ -f "$LAYOUT_APP" ] && [ -f "$LAYOUT_COPY" ]; then
  layout_formula() {
    awk '/dockHeight: CGFloat =/ || /dockBaseline: CGFloat =/ || /customBottomBar \?/ {
           gsub(/[ \t]+/, ""); print
         }' "$1" | sort
  }
  LA=$(layout_formula "$LAYOUT_APP")
  LB=$(layout_formula "$LAYOUT_COPY")
  if [ -z "$LA" ] || [ -z "$LB" ]; then
    echo "FAIL: Layout 公式提取为空（app/copy 有一边没匹配到）—— 改了写法就同步改这条检查"
    FAIL=1
  elif [ "$LA" != "$LB" ]; then
    echo "FAIL: PlaybackTests 的 Layout 副本与 app 公式不一致（改一边要同步另一边）"
    printf '%s\n' "$LA" > /tmp/layout_app.txt
    printf '%s\n' "$LB" > /tmp/layout_copy.txt
    diff /tmp/layout_app.txt /tmp/layout_copy.txt || true
    FAIL=1
  else
    echo "Layout 副本公式一致"
  fi
fi

for f in $SWIFT_FILES; do
  # 1. #if / #endif 配对
  IF=$(grep -c '^\s*#if' "$f" 2>/dev/null || echo 0)
  END=$(grep -c '^\s*#endif' "$f" 2>/dev/null || echo 0)
  if [ "$IF" != "$END" ]; then
    echo "FAIL: $f  #if=$IF #endif=$END 不配对"
    FAIL=1
  fi

  # 2. 括号配对（粗检，字符串内的会误报但能抓大错）
  python3 - "$f" <<'PY' || FAIL=1
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8', errors='ignore').read()
# {} 是结构性括号，必须严格配对
if s.count('{') != s.count('}'):
    print(f"FAIL: {p}  braces {s.count('{')}/{s.count('}')} 不配对")
    sys.exit(1)
# () [] 常出现在字符串/正则里，只报警差值 > 3 的情况
if abs(s.count('(') - s.count(')')) > 3:
    print(f"WARN: {p}  parens {s.count('(')}/{s.count(')')} 差值较大（可能是字符串内容）")
PY

  # 3. 禁用语法（Swift 5.0 模式）
  # 排除注释行（以 // 或 /// 开头）
  if grep -v '^\s*//' "$f" 2>/dev/null | grep -q 'nonisolated(unsafe)'; then
    echo "FAIL: $f  用了 nonisolated(unsafe)，Swift 5.0 不支持"
    FAIL=1
  fi
done

if [ $FAIL -eq 0 ]; then
  echo "PASS: Swift 静态预检全绿"
else
  exit 1
fi
