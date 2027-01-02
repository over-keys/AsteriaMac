# Asteria Mac 0.3.1 Preview

Apple Silicon 向けの非公式試験版です。[本家の macOS 対応 PR #537](https://github.com/aruiki/Asteria-Japanese-IME/pull/537) の Mozc 入力部、候補ウィンドウ、SwiftUI の設定画面と、Asteria Mac の軽量モデル、起動時の辞書変換、選択した文の AI 校正を組み合わせています。対象は M2 を含む Apple Silicon、macOS 13 以降です。

## 0.3.1 の変更点

アプリが選択範囲の一部しか返さないときは再変換を中止します。確定の取り消しでは、絵文字や「𠮷」を含めて直前の確定文字とカーソル位置を照合します。校正の開始直後に Return や Esc を押したときは、アプリが置換位置を反映するまで確定を待ちます。

高精度と軽量を続けて切り替えたときは最後に選んだモデルを使います。メモリ解放後の再読み込み時にも、準備中の辞書変換設定を反映します。設定の「一般」で試験版と本家の両方のバージョンを確認できます。アンインストール時に認証を取り消した場合は、自動起動の設定を変更しません。

## 試す

1. GitHub にログインし、[統合版のビルド一覧](https://github.com/over-keys/AsteriaMac/actions?query=branch%3Afeature%2Fm2-hybrid) で成功した実行を開き、Artifacts の **AsteriaMac-0.3.1-preview-arm64** をダウンロードします。保存期間は 7 日間です。
2. ZIP を展開し、同じフォルダで `shasum -a 256 -c *.pkg.sha256` を実行します。一致したら同梱の pkg を開きます。アプリはアドホック署名です。インストーラーは Developer ID 未署名・未公証のため、macOS が開くのを止める場合があります。
3. ログアウトしてログインし直し、入力メニューで「ひらがな (Asteria Preview)」を選びます。表示されない場合は「システム設定」→「キーボード」→「入力ソース」の「編集…」→「＋」→「日本語」から追加します。

0.3.0 からは、入力を別の入力ソースに切り替えてから上書きインストールします。設定と学習履歴は共通です。本家と [Asteria Mac 0.2.0](https://github.com/over-keys/AsteriaMac/tree/main) とはアプリ、モデルの置き場所、設定、学習履歴が別です。自動で移行しません。試用を終えるときは入力ソースから試験版を外し、入力を切り替えた上で、アプリケーションの AsteriaPreview フォルダにある UninstallAsteriaPreview.app を使います。個人の設定と学習履歴は残ります。

Word と Excel では、アプリのクラッシュを避けるため、選択した文章の再変換と AI 校正は無効です。通常の入力と変換は使えます。

## M2 での使い分け

変換を確定または取り消してから、メニューバーの入力メニューで「変換オプション」を開きます。ここからモデル、ライブ変換、MultiType を変更できます。設定画面の「AI モデル」と選択を共有します。

| 項目 | 動作 |
| --- | --- |
| 高精度（初期設定） | Metal を使い、前後の文脈を考慮して候補を選びます。「設定…」で思考時間を調整できます。 |
| 軽量（Mitsume） | Mitsume を CPU で使います。ほかのアプリと一緒に使ってメモリが気になるときの選択肢です。 |
| AI の準備中は辞書で変換する（初期設定でオン） | モデルの読み込み中にスペースキーを押すと辞書で変換します。準備が済むと次の変換から AI を使います。 |
| 選択した文を AI で校正 | 高精度の準備後に、対応アプリで 1 文を選択し、入力メニューから実行します。選択範囲が変わると中止します。通常の「再変換」も使えます。 |

高精度と軽量の両モデルが含まれます。初期設定では両方を同時に先読みしません。Metal が使えない場合は軽量に切り替わります。M2 実機での速度、メモリ使用量、各アプリでの文字入力と校正は未検証です。

## ソースと検証

- 本家の [macOS 対応コード](https://github.com/aruiki/Asteria-Japanese-IME/commit/7546f12bf86f7bc7ebb5fc2398f95af28c27c32c)、[Mozc](https://github.com/google/mozc/tree/a069a88d4cb5c011de0f9aebb6c149a1c808d904)、[Mitsume](https://github.com/sizumita/mitsume-engine/tree/2eb502377e1b4fcb04fdd3fa20f801dca2b86772) の版を固定しています。辞書とモデルは本家 v5.22.0 の配布ファイルから SHA-256 照合後に取り出します。
- [ビルド手順と確認項目](Hybrid/README.md) · [GitHub Actions の定義](.github/workflows/m2.yml) · [追加した処理](Hybrid)
- Asteria © 2026 aruiki, stemstudio.dev. macOS port © 2027 Daisuke Nishihama. Based on Mozc © 2010–2026 Google LLC. 本リポジトリのソースは [AGPL-3.0-only](LICENSE) です。各部品はそれぞれの使用条件に従います。第三者の表示とモデルのライセンスは入力アプリの Contents/Resources とその中の mitsume フォルダにあります。

---

<details>
<summary>従来版 0.2.0 の説明（Build.command は従来版専用）</summary>

[aruiki/Asteria-Japanese-IME v5.22.0](https://github.com/aruiki/Asteria-Japanese-IME/tree/4c88c8d55c34265ad50f03f42a309d74acd5ca9a) の非公式 Apple Silicon 移植版。M2、macOS 13 以降を対象とする開発版です。ビルドとテストの結果は[検証記録](docs/Verification.md)で確認できます。M2 実機での入力と Metal の動作は未確認です。

## GitHub Actions でビルドした版を使う

1. GitHub にログインし、[Apple Silicon ビルド](https://github.com/over-keys/AsteriaMac/actions/workflows/apple-silicon.yml) で緑のチェックが付いた main の実行を開きます。
2. ページ下部の Artifacts から **AsteriaMac-arm64** をダウンロードし、ZIP を展開します。VerifiedData はビルド途中のデータです。インストーラは AsteriaMac-arm64 にだけ含まれます。
3. ZIP を展開したフォルダで、下のコマンドを実行すると、同梱の SHA-256 とファイルの一致を確認できます。

~~~sh
shasum -a 256 -c *.pkg.sha256
~~~

4. 以下の「インストール」に進みます。GitHub Actions 版の利用には Xcode、Homebrew、Rust は不要です。

## Macでのビルド

1. Apple Silicon の Mac に [Homebrew](https://brew.sh/ja/) と Xcode Command Line Tools を用意します。初回はネット接続と、モデルやビルドのための空き容量に余裕が必要です（目安 15 GB 以上）。
2. このフォルダの **Build.command** を開きます。Finder で起動できない場合は、ターミナルでこのフォルダに移動し、下記を実行します。未導入の Rust、CMake、msitools、Python 3 は Homebrew から導入されます。

~~~sh
bash Build.command
~~~

3. 自動テストが成功すると dist に AsteriaMac-0.2.0-arm64.pkg と SHA-256 ができます。

## インストール

アプリはアドホック署名済みです。**インストーラは Developer ID 未署名・未公証**なので macOS で開けない場合があります。

1. パッケージを開いてインストールし、ログアウトして再度ログインします。
2. 「システム設定」→「キーボード」→「テキスト入力」の「編集」→「＋」→「日本語」で Asteria Mac を追加します。メニューバーの入力メニューから「ひらがな（Asteria Mac）」を選びます。

一覧に表示されない場合、同梱の [Install.txt](Resources/Install.txt) にある `--setup` コマンドで登録と有効化を試せます。有効化済みなら日本語モードに切り替わります。「有効化待ち」の場合はシステム設定で追加してください。

本家の Windows インストーラを実行する必要はありません。ビルド時に本家配布の MSI 3本（合計約2.11 GB）を取得し、サイズと SHA-256 の一致を確認します。Windows バイナリを実行せず、モデル、辞書、ライセンス表示などを抽出します。入力時はローカルで処理します。

軽量な辞書版のみを作る場合は bash Build.command --dictionary-only を使用します。同じアプリ名・識別子で、通常版と同時インストールは想定していません。mozkey-space と本家 Mozc のアプリ、辞書、設定は変更しません。

## 0.2.0 の変更点

- 本家 v5.22.0 のエンジン、辞書、モデルを使います。入力メニューの「AI モデル」で、高精度と軽量（Mitsume）を切り替えられます。Mac 版の既定は高精度です。高精度は Metal を優先し、利用できない場合は CPU で動作します。軽量は CPU 専用です。メニュー上部の「Metal」「CPU」は実行環境の表示です。高精度では5分間入力がないときの GPU メモリ解放も選べます。
- 入力が止まると Space の変換結果を1行で表示します。入力メニューで非表示にできます。Tab で別の候補、同じ入力欄で直近に変換・確定した文、辞書の前方一致候補をまとめて表示します。
- 「MultiType」をオンにするとローマ字と英語を自動判別します。英単語の末尾では Space で半角空白を入れます。初期設定ではオフです。
- 高精度モデルの準備後に1文を選択して、入力メニューの「選択した文の変換を校正」を実行できます。Space で修正を採用し、Return で見送ります。最後の候補まで進むと反映されます。Esc で一括取消できます。

## 0.1.1 の変更点

- AI の起動中は辞書の準備ができ次第、変換します。変換を取り消したときは、その入力に対する AI 処理を中断します。
- Space の後、候補が出る前に Return と削除キーを続けて押したときも、確定する文字列の末尾から削除します。
- プライベート入力中に打った文字は、確定前に設定をオフにしても辞書だけで変換し、学習しません。変換待ちに打った次の文にも適用します。
- 冷凍や圧縮ファイルの文脈では、同じ文で「回答」「解答」だけを「解凍」に変えた候補があれば優先します。質問や試験などの手がかりがある場合は元の順位を保ちます。

## 基本操作

| 操作 | キー |
| --- | --- |
| 変換、次候補 | Space |
| 確定、取り消し | Return、Esc |
| ひらがな、全角カタカナ、半角カタカナ | F6、F7、F8 |
| 全角英数、半角英数 | F9、F10 |
| カーソルまたは文節の移動 | ←、→ |
| 文節を縮める／伸ばす | Shift + ←、→ |
| 次候補／前候補 | ↓、↑ |

[使い方](Resources/Help.txt) と [検証手順・実施記録](docs/Verification.md) も参照してください。

## 本家と共通する部分と相違点

- 本家の asteria-engine-ffi、asteria-engine、asteria-lm を Cargo.lock と固定サブモジュールでビルドします。辞書は製品の asteria_system.dict と KotoriEnglish.tsv。モデルは genmai-310M Q8_0、TinySwallow-1.5B Q5_K_M、zenz-v2.5-small Q8_0 です。通常の採点は前二者が中心です。
- 軽量モデルには [mitsume-engine](https://github.com/sizumita/mitsume-engine/tree/2eb502377e1b4fcb04fdd3fa20f801dca2b86772) と mitsume-v1-medium を使用します。Tools/mitsume.sh で arm64 用にビルドし、本家のマニフェストでモデルの SHA-256 を検証します。
- 高精度モデルの Apple Silicon 対応は Tools/metal.py にあります。llama.cpp の静的バックエンドで Metal と Accelerate を有効にし、モデルの GPU 配置を要求します。入力メニューはエンジンが認識したデバイスを表示します。AI が使用できない場合や時間切れの際は、別に読み込んだ本家の辞書エンジンに切り替えます。
- Mac 側は InputMethodKit と AppKit。ローマ字表とキーの割り当ては [google/mozc](https://github.com/google/mozc/tree/a069a88d4cb5c011de0f9aebb6c149a1c808d904) 由来です。文字入力と文節編集、非同期変換、前後の文の取得、個人学習、思考時間8段階、ライブ変換を実装しました。
- Windows の Mozc C++ 側で作る追加候補、独自リライター、誤用の赤い点線、確定済み文字の再変換、Tab での AI による続きの生成、かな配列入力、キーの個別割り当て、設定アプリ、自動更新は未移植です。校正は macOS が推定した読みを使って本家の AI で同音語の誤変換を探します。読みが正しくても誤変換を見逃すことがあります。Windows 固有の文法・誤用の検出や、MultiType のアプリ別コード判定は含めていません。複数文節の候補順は上位の文の差から求めます。本家のベンチマーク値はこの版には適用できません。
- プライベート入力は文脈参照、AI、個人学習とユーザ辞書を使いません。学習をオフにしても既存の記録は残ります。学習ファイルの削除は入力ソースを外してログアウト後、再ログインしてから行ってください。

## GitHub Actions

[Apple Silicon ビルド](https://github.com/over-keys/AsteriaMac/actions/workflows/apple-silicon.yml) は main のコード変更時に実行されます。「Run workflow」で手動実行する場合も、通常版は macos-26、dictionary_only のチェックなしでビルドできます。辞書版にはチェックを入れます。成果物の保存期間は7日間です。

データの抽出は Ubuntu で行い、Mac に転送後に再度 SHA-256 を照合します。macos-26 と macos-15 は arm64 でビルドと実行テストを行います。macos-15-intel は予備の設定で、実行テストは Intel 上で行い、配布用に arm64 をクロスコンパイルします。いずれも Actions での推論テストは CPU を指定します。インストール後のアプリは Metal の利用を試みます。

## 削除

入力ソースから Asteria Mac を外し、ログアウトして再ログインします。Finder の「移動」→「フォルダへ移動」で /Library/Input Methods を開き、AsteriaMac.app だけを取り除きます。個人の学習やユーザ辞書も削除する場合は、必要な辞書を退避した上で ~/Library/Application Support/AsteriaMac を取り除きます。

## 出典とライセンス

Asteria © 2026 aruiki, stemstudio.jp。Mac 移植部分を含むソースは [AGPL-3.0-only](LICENSE)。本家のリビジョンと変更点は Tools/engine.sh と Tools/metal.py にあります。Tests/Headers/asteria_engine.h と docs/licenses.md は本家 v5.22.0 由来です。Mozc の入力表と Info.plist のモード定義は [BSD-3-Clause ほか](Resources/LICENSE-Mozc.txt)。llama.cpp は [固定コミット](https://github.com/ggml-org/llama.cpp/tree/7fe450e19305b828c199d602c23a8337aaa1f03b) を使用します。モデルや辞書の条件は [本家のライセンス一覧](docs/licenses.md) およびアプリの Resources/Data 内の各 NOTICE・LICENSE を参照してください。再配布する際は対応ソース一式と第三者表示を添付してください。

</details>
