#!/bin/bash
# Zig を用意して、選んだ話のプログラムをビルドし、そのまま実行する
#   ./start.sh osechi setup
#   ./start.sh osechi all --quick
set -e
cd "$(dirname "$0")"
EP="$1"
if [ -z "$EP" ] || [ ! -f "episodes/$EP/episode.zig" ]; then
  echo "使い方: ./start.sh <話> <setup|render|film|all> [オプション]"
  echo "話:" $(ls episodes)
  exit 1
fi
shift
V=0.17.1
if [ "$(zig version 2>/dev/null)" = "$V" ]; then
  Z=zig
else
  Z="$PWD/tools/zig/ziglang/zig"
  if [ ! -x "$Z" ]; then
    echo "Zig $V を入れています"
    # 公式サイトより PyPI のほうがずっと速い。中身は同じ zig コマンド
    PIP_DISABLE_PIP_VERSION_CHECK=1 python3 -m pip install -q --no-deps --target tools/zig "ziglang==$V"
  fi
fi
"$Z" build -Depisode="$EP"
exec "zig-out/bin/$EP" "$@"
