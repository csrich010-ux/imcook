# IM COOK

[![Open In Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/csrich010-ux/imcook/blob/main/imcook.ipynb)

[IM COOK](https://www.youtube.com/@imcookyoutube) は、コック帽のキャラクターが料理を限界までやってしまうショート動画のチャンネルです。ここには、その動画を作る道具と、話ごとのデータを置いています。

| 話 | 内容 |
|---|---|
| [osechi](episodes/osechi) | 重箱を一段開けるたびに、次元が一つ上がるおせち |
| [currypan](episodes/currypan) | 汁が飛ばないように工夫しつづけるカレーうどん |

![osechi](episodes/osechi/sheet.jpg)

レンダリングは Blender、最後のエンコードは FFmpeg。それ以外の、準備、コマの割り振り、曲、効果音、声の位置合わせ、字幕は Zig で書いています。

## 動画

作った動画は [Releases](https://github.com/csrich010-ux/imcook/releases/tag/videos) にまとめて置いています。

| | 題名 | |
|---|---|---|
| 14 | [年越しそばを1本も切らさず食べる方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP14_toshikoshi-soba.mp4) | [YouTube](https://www.youtube.com/shorts/4_m_HL8zb_Y) |
| 15 | [プリンを限界まで大きくする方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP15_purin.mp4) | [YouTube](https://www.youtube.com/shorts/urT8vt1w4Vo) |
| 16 | [回転寿司を限界まで速くする方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP16_kaiten-sushi.mp4) | [YouTube](https://www.youtube.com/shorts/tyvj7q9bp2Q) |
| 17 | [たこ焼きを限界まで増やす方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP17_takoyaki.mp4) | [YouTube](https://www.youtube.com/shorts/NsT4IVFW1fE) |
| 18 | [おせちを限界まで開ける方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP18_osechi.mp4) | |
| 19 | [夢に出る天ぷらの揚げ方](https://github.com/csrich010-ux/imcook/releases/download/videos/EP19_tempura.mp4) | |
| 20 | [お餅を限界まで伸ばす方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP20_mochi.mp4) | |
| 21 | [ピザ生地を限界まで回す方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP21_pizza.mp4) | |
| 22 | [おにぎりを絶対に転がさない方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP22_onigiri.mp4) | |
| 23 | [カレーうどんを絶対に飛ばさない方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP23_currypan.mp4) | |
| 24 | [プリンを絶対に守る最新の冷蔵庫](https://github.com/csrich010-ux/imcook/releases/download/videos/EP24_reizoko.mp4) | |
| 25 | [登録者の数だけホットケーキを積む方法](https://github.com/csrich010-ux/imcook/releases/download/videos/EP25_hotcake.mp4) | |

## 使い方

Colab なら、上のボタンから開いて GPU を選び、セルを 1 つ実行するだけです。準備から動画のダウンロードまで続けてやります。

ブラウザを開かずに、手元の PC から Colab を使うこともできます。Zig 0.17.1 と [Colab CLI](https://github.com/googlecolab/google-colab-cli) を入れて、CLI で一度ログインしておけば、あとはこれだけです。

```
git clone --depth 1 https://github.com/csrich010-ux/imcook
cd imcook
zig build colab -- osechi --quick    # 下見
zig build colab -- osechi            # 本番
```

GPU を借りて、必要なものを入れて、描いて、動画を `out/` に受け取って、GPU を返すところまでやります。空きが無ければ、借りられるまで待ちます。描くのは Colab の中で進むので、途中で線が切れても、同じコマンドで続きから受け取れます。Colab のコンピューティング ユニットを使うので、残りには気をつけてください。

NVIDIA の GPU が載った Linux なら、こうします。

```
git clone --depth 1 https://github.com/csrich010-ux/imcook
cd imcook
./start.sh osechi all --quick    # 下見。out/osechi-quick.mp4
./start.sh osechi all            # 本番。out/osechi.mp4
```

初回は Zig と Blender を自動で入れて、小さい絵を 1 枚描いて GPU が使えるかを確かめてから、本番に入ります。

`osechi` のところが話の名前で、`episodes/` のフォルダ名と同じです。途中で止めても、同じコマンドで続きから描きます。ほかのオプションは `./start.sh osechi` で表示されます。

## 中身

```
src/                 どの話でも使うもの
  colab.zig          手元の PC から Colab を動かす
  setup.zig          Blender の用意と、GPU の確認
  render.zig         コマを数個の Blender に割り振る
  synth.zig          楽器と効果音
  mixer.zig          声・曲・効果音をまとめる
  voice.zig          録った声をカットに合わせて並べる
  flow.zig           同じことを、行を切らずにやる
  loudness.zig       音量を測って -14 LUFS に揃える
  text.zig           題字と字幕
  channel.zig        チャンネルの画面。黒い帯の題字と、数字の札
  check.zig          できた動画の確認。コマの数、黒、止まり、声の埋もれ
episodes/osechi/     この話だけのもの
  film.zon           台本。セリフ、読み、時刻、カット割り
  episode.zig        曲と効果音の譜面
  scenes/*.blend     絵
  voice.mp3          声
```

## 新しい話を作る

1. `episodes/osechi` をコピーして名前を変える
2. Blender でシーンを作り、`scenes/` に入れる。24 fps、縦 1080x1920。コマの番号は動画全体の通し番号にする
3. `film.zon` にセリフと時刻、どのコマをどのシーンで描くかを書く。コマの抜けや時刻の前後は、ビルドのときにエラーになる
4. `episode.zig` の `score` に曲と効果音を書く
5. 声は通しで一回読んで `voice.mp3` に置く。無音のところで切って、字幕の時刻に合わせて並べるので、行と行の間は少し長めに空ける。ファイルが無ければ声なしで作る

`film.zon` に `.layout = .channel` と書くと、上に黒い題字の帯が付いた、いまのチャンネルの形になります。絵は 1080x1200 で描きます。文ごとに `rec`（録音の中での時刻）を書いておくと、声を細かく切らずに並べて、字幕のほうを声に合わせます。どちらも `currypan` で使っています。

字幕は、ショートの画面で右のボタンと下の説明文に重ならない位置に出ます。

## 知っておいてほしいこと

- 動かしてみた GPU は L4 だけです。Google Cloud（Ubuntu 22.04）と、Windows から `zig build colab` で借りた Colab で試しました。ブラウザのノートブックは同じことをするだけですが、まだ通しで試せていません。描くのは Windows と Mac ではできません。
- Colab で `currypan` の下見を作ったときは、借りてから動画を受け取るまで 7 分でした。うち準備が 69 秒です。空きが無くて、借りるまでに 15 分待ちました。
- チャンネルに出す動画とは、曲が違います（osechi は効果音も）。あちらは配布できない素材を使っているので、こちらは作り直しました。
- `scenes` のシーンは出来上がったデータです。組み立てに使った Blender 用のスクリプトは入っていません。
- Python を使うのは、Blender に GPU と画質を伝える 1 行と、`colab.zig` が Colab にコマンドを渡すための 3 行だけです。どちらも Python しか受け付けないためです。
- Zig は 0.17.1 で書いています。ほかのバージョンでは通らないと思います。

## ライセンス

コードは [MIT](LICENSE) です。

キャラクターはチャンネルのマスコットなので、MIT には含めません。手元で動かしたり、仕組みを調べたりするのは自由ですが、キャラクターを使った作品の公開や、データの再配布はしないでください。声と、Releases に置いた動画も同じ扱いです。声は ElevenLabs の合成音声です。

字幕の書体は [BIZ UDGothic](https://github.com/googlefonts/morisawa-biz-ud-gothic)（[SIL OFL 1.1](fonts/OFL.txt)）です。
