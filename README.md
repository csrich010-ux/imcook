# osechi-zig

[![Open In Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/csrich010-ux/osechi-zig/blob/main/osechi.ipynb)

おせちの重箱を一段開けるたびに、次元が一つ上がっていく 25 秒のショート動画です。その動画を、シーンのデータから mp4 まで丸ごと作り直せるようにしました。

![見本](docs/sheet.jpg)

レンダリングは Blender、最後のエンコードは FFmpeg。それ以外の、準備、コマの割り振り、曲、効果音、声の位置合わせ、字幕は Zig で書いています。

## 使い方

Colab なら、上のボタンから開いて GPU を選び、セルを順に実行するだけです。

NVIDIA の GPU が載った Linux なら、こうします。

```
git clone --depth 1 https://github.com/csrich010-ux/osechi-zig
cd osechi-zig
./start.sh setup          # Zig と Blender を入れる。2 分くらい
./start.sh all --quick    # 下見。out/quick.mp4
./start.sh all            # 本番。out/osechi.mp4
```

本番は 1080x1920 の 612 コマで、L4 で 3 時間ほどかかります。途中で止めても、同じコマンドで続きから描きます。

ほかのオプションは `./start.sh` だけで表示されます。

## いじるなら

- セリフと字幕の時刻は `src/film.zon`。コマの抜けや時刻の前後は、ビルドのときにエラーになります。
- 声は `voice/voice.mp3`。通しで一回読んだものを置くと、無音のところで切って、字幕の時刻に合わせて並べます。行と行の間は少し長めに空けてください。ファイルが無ければ声なしで作ります。
- 曲と効果音は `src/score.zig`。録音素材は使っていません。琴は Karplus–Strong、残りはサイン波と雑音です。段が変わると曲も変わって、一次元では弦が 1 本になり、四次元では逆再生になります。
- 絵は `scenes/*.blend` を Blender 5.2 で開いて直します。

## 知っておいてほしいこと

- 動かしてみたのは Google Cloud の L4（Ubuntu 22.04）だけです。Colab のノートブックは、まだ通しで試せていません。
- チャンネルに出す動画とは、曲と効果音が違います。あちらは配布できない素材を使っているので、こちらは作り直しました。
- `scenes` のシーンは出来上がったデータです。組み立てに使った Blender 用のスクリプトは入っていません。
- `--quick` のときだけ、画質を下げるために Blender へ Python を 1 行渡しています。
- Zig は 0.17.1 で書いています。ほかのバージョンでは通らないと思います。

## ライセンス

コードは [MIT](LICENSE) です。

コック帽のキャラクターは [IM COOK](https://www.youtube.com/@imcookyoutube) のマスコットなので、MIT には含めません。手元で動かしたり、仕組みを調べたりするのは自由ですが、キャラクターを使った作品の公開や、データの再配布はしないでください。`voice/voice.mp3` も同じ扱いです。声は ElevenLabs の合成音声です。

字幕の書体は [BIZ UDGothic](https://github.com/googlefonts/morisawa-biz-ud-gothic)（[SIL OFL 1.1](fonts/OFL.txt)）です。
