# Asteria Mac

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
