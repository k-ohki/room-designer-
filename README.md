# ぽかぽかルームデザイナー 3D

**▶ ブラウザで遊ぶ: https://k-ohki.github.io/room-designer-/**

家具・ペット・壁かざりを置いて、自分だけの部屋を作る3Dアプリです。部屋はブラウザに自動保存されます。

Apple Vision Pro 用のアプリもあります（[`visionos/`](visionos/)）。部屋のミニチュアを目の前に置き、家具をつまんで動かせます。

- 家具15種、動くペット12種、壁かざり6種
- 壁紙8種、床8種

## 操作（Web）

| 操作 | タッチ | マウス |
| --- | --- | --- |
| 置く | カタログで選んで床（壁かざりは壁）をタップ | 同じ場所をクリック |
| 選ぶ（回転・しまう） | 置いたものをタップ | クリック |
| 移動 | 選んだ家具をドラッグ、または行き先をタップ（壁かざりはタップのみ） | 同じ操作をマウスで |
| 視点を回す | 選んだ家具以外を1本指でドラッグ | ドラッグ |
| ズーム | ピンチ | ホイール |
| 視点を移動 | 2本指でドラッグ | — |

## Vision Pro アプリ

> **開発中:** コードは一通り書いてありますが、ビルドと動作はまだ確認していません。

必要なもの: Xcode 26、visionOS 2.0 以降（シミュレータでも動きます）

1. `visionos/RoomDesigner.xcodeproj` を開く
2. 実機で動かす場合は、RoomDesigner ターゲットの Signing & Capabilities で自分の Team を選ぶ
3. 実行先に Apple Vision Pro を選んで実行する

| 操作 | やり方 |
| --- | --- |
| 置く | 手前のカタログでタップ（空いている場所に出ます） |
| 移動 | つまんで動かす（家具は25cm、壁かざりは1mきざみ） |
| 回転・しまう | タップして選び、上に出るボタンを押す |

部屋は自動保存されます。Web 版とのデータの共有はありません。

## 構成

```
web/index.html               Web アプリ本体（単一HTML、ビルド不要）
visionos/                    Vision Pro アプリ（SwiftUI + RealityKit）
tools/export_assets.py       Web 版のモデルを USDZ などに書き出す
.github/workflows/pages.yml     main への push で web/ を GitHub Pages に公開
.github/workflows/visionos.yml  visionOS アプリのビルドとテスト（手動実行）
```

Web 版の描画は [Three.js](https://threejs.org/) r128 です。Three.js とフォント（Google Fonts）はCDNから読み込むため、初回の表示には通信が必要です。
