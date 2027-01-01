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

# zig build は、初めてのマシンだと自分の準備に 2 分かかるので、直接コンパイルする。組み合わせ方は build.zig と同じ
compile() {
  "$Z" build-exe --name "$1" -femit-bin="zig-out/bin/$1" \
    "$2" --dep imcook --dep episode --dep options -Mroot=src/main.zig \
    "$2" -Mimcook=src/imcook.zig \
    "$2" --dep imcook -Mepisode="episodes/$EP/episode.zig" \
    "$2" -Moptions=zig-out/options.zig
}
mkdir -p zig-out/bin
echo "pub const episode: []const u8 = \"$EP\";" > zig-out/options.zig

if [ ! -x "zig-out/bin/$EP" ] && [[ "$1" = setup || "$1" = all ]]; then
  # 本番用のコンパイルは 1 分以上かかる。待たずに、10 秒で出来る簡易版で準備して描きはじめる。
  # 計算の重い音と字幕だけ、本番用のほうに任せる
  compile "$EP-debug" -Odebug
  compile "$EP" -Osafe &
  "zig-out/bin/$EP-debug" setup
  if [ "$1" = setup ]; then wait $!; exit; fi
  shift
  "zig-out/bin/$EP-debug" render "$@"
  wait $!
  exec "zig-out/bin/$EP" film "$@"
fi
compile "$EP" -Osafe
exec "zig-out/bin/$EP" "$@"
