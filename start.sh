#!/bin/bash
# Zig を用意して osechi をビルドし、そのまま実行する
#   ./start.sh setup
#   ./start.sh all --quick
set -e
cd "$(dirname "$0")"
V=0.17.1
if [ "$(zig version 2>/dev/null)" = "$V" ]; then
  Z=zig
else
  Z="$PWD/tools/zig/ziglang/zig"
  if [ ! -x "$Z" ]; then
    echo "Zig $V を入れています"
    # 公式サイトより PyPI のほうがずっと速い。中身は同じ zig コマンド
    python3 -m pip install -q --no-deps --target tools/zig "ziglang==$V"
  fi
fi
"$Z" build
exec zig-out/bin/osechi "$@"
