# 開発メモ

Web 版（`web/index.html`）と visionOS 版（`visionos/`）の2つのアプリがある。概要と使い方は README.md。

## 現在の状態（2026-12-31）

visionOS 版は Xcode のない環境で書いたため、**ビルド・テスト・動作のどれも未確認**。最初にやること:

1. Mac の Xcode 26 でビルドし、コンパイルエラーを直す（Swift 6、既定の隔離は MainActor）
2. 下の「確認」のテストを通す
3. シミュレータで次を見る: 部屋がボリュームに収まるか、見る向きに応じて手前の壁2枚が隠れるか、ふちの陰（`edge.png`）が透けて重なるか、「なかに入る」で等倍の部屋に立てるか、天井の照明の明るさ（`PointLightComponent` の intensity は仮の値）、壁のかどが奥に来るか、ドラッグの向き、ペットの動き、道具ボタンの位置と大きさ、カタログが部屋に重ならないか
4. 済んだら、この節と README の「開発中」の注記を消す

アプリアイコンは未作成。

## 実寸を守る

VR で中に入ったときに「本当に部屋にいる」と感じられることが最重要。

- 1単位 = 1m。天井 2.5m、目の高さ 1.5m、ドア 0.8 × 2m。家具を足すときも実物の寸法に合わせる
- ペットは形をデフォルメのまま、カタログの `s` で実物に近い大きさに縮める
- 壁紙・床・天井の模様は `makeTex` の `mx, my` で「画像1枚 = 何m」を指定する（床板は幅15cm）。部屋の広さが変わっても模様の大きさは変えない

## モデルは Web 版が正

家具・ペットの形は `web/index.html` の `BUILD` / `BUILD_WALL` だけに書く。`visionos/RoomDesigner/Resources/` は生成物なので手で編集しない。Web 側のモデル・壁紙・床・カタログを変えたら書き出し直す。

```sh
pip install usd-core playwright && playwright install chromium
python3 tools/export_assets.py
```

- ペットのしぐさ（`userData.anim`）は約21秒のループとして USDZ に焼きこむ。速さの係数は 0.1 の倍数にする（そうでないとループのつなぎ目が飛ぶ）
- 時計の針は `hourHand` / `minuteHand` という名前のノードで、Swift 側が現在時刻に合わせて回す

## visionOS 版の作り

- `Room.swift` 配置ルールと座標（表示に依存しない。テストの中心）
- `RoomStore.swift` 状態と自動保存。状態の変更は必ずここを通す
- `RoomScene.swift` 状態を RealityKit のエンティティに反映し、ドラッグを処理する
- `RoomView.swift` / `CatalogPanel.swift` ボリュームとカタログの UI
- 座標は Web 版と同じ（部屋の中心が原点、1マス = 1m、x- が左の壁、z- が奥の壁）。縮小は `RoomScene.root` の scale だけで行い、等倍表示（`mode == .inside`）では縮小しない
- ミニチュア（ボリューム）と部屋の中（イマーシブ空間）は同じ `RoomScene` を mode 違いで使う。中に入っているあいだボリュームは閉じる
- 床の家具は 0.25 マスきざみ（Web 版の `STEP`、visionOS 版の `Room.step`）。配置ルールを変えるときは両方を直す
- フォルダは Xcode の同期グループなので、ファイルを追加しても `project.pbxproj` の編集は不要

## 確認

```sh
cd visionos
xcodebuild test -project RoomDesigner.xcodeproj -scheme RoomDesigner \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro'
```

- Web 版はビルドもテストもない。変更したらブラウザで開いて確かめる
- `main` に push すると Web 版は Pages に自動公開される
