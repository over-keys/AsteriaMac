# Asteria Mac

[aruiki/Asteria-Japanese-IME v5.18.2](https://github.com/aruiki/Asteria-Japanese-IME/tree/6eab2a5af38650eb01218c4951f86ec16a8d07b7) の非公式 Apple Silicon 移植版。M2、macOS 13 以降を対象とする開発版です。macOS 26 arm64 の [GitHub Actions](https://github.com/over-keys/AsteriaMac/actions/runs/52641976676) でビルドと CPU 変換を確認しました。M2 実機での入力と Metal の動作は未確認です。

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

3. 自動テストが成功すると dist に AsteriaMac-0.1.0-arm64.pkg と SHA-256 ができます。

## インストール

アプリはアドホック署名済みです。**インストーラは Developer ID 未署名・未公証**なので macOS で開けない場合があります。

1. パッケージを開いてインストールし、ログアウトして再度ログインします。
2. 「システム設定」→「キーボード」→「テキスト入力」の「編集」→「＋」→「日本語」で Asteria Mac を追加します。メニューバーの入力メニューから **キー操作 → ことえり風** を選べます。初期値は Asteria 標準です。

本家の Windows インストーラを実行する必要はありません。ビルド時に本家配布の MSI 2本（合計約1.66 GB）を取得し、サイズと SHA-256 の一致を確認します。Windows バイナリを実行せず、モデル、辞書、ライセンス表示などを抽出します。入力時はローカルで処理します。

軽量な辞書版のみを作る場合は bash Build.command --dictionary-only を使用します。同じアプリ名・識別子で、通常版と同時インストールは想定していません。mozkey-space と本家 Mozc のアプリ、辞書、設定は変更しません。

## キー操作

| 操作 | 標準・ことえり風 共通 | ことえり風の追加キー |
| --- | --- | --- |
| 変換、確定、取り消し | Space、Return、Esc | Control + M で確定 |
| ひらがな、全角カタカナ、全角英数 | F6、F7、F9 | Control + J、K、L |
| 半角カタカナ、半角英数 | F8、F10 | Control + セミコロン、コロン |
| カーソルまたは文節の移動 | ←、→ | Control + B、F |
| 文節を縮める／伸ばす | Shift + ←、→ | Control + I、O または Q、W |
| 次候補／前候補 | ↓、↑ | Control + N、P |

[使い方](Resources/Help.txt) と [検証手順・実施記録](docs/Verification.md) も参照してください。

## 本家と共通する部分と相違点

- 本家の asteria-engine-ffi、asteria-engine、asteria-lm を Cargo.lock と固定サブモジュールでビルドします。辞書は製品の asteria_system.dict と KotoriEnglish.tsv。モデルは genmai-310M Q8_0、TinySwallow-1.5B Q5_K_M、zenz-v2.5-small Q8_0 です。通常の採点は前二者が中心です。
- Apple Silicon 用の変更は Tools/metal.py に集約しました。llama.cpp の静的バックエンドで Metal と Accelerate を有効にし、モデルの GPU 配置を要求します。入力メニューはエンジンが認識したデバイスを表示します。AI が使用できない場合や時間切れの際は、別に読み込んだ本家の辞書エンジンに切り替えます。
- Mac 側は InputMethodKit と AppKit。ローマ字表とことえりのキーマップは [google/mozc](https://github.com/google/mozc/tree/a069a88d4cb5c011de0f9aebb6c149a1c808d904) 由来です。文字入力と文節編集、非同期変換、前後の文の取得、個人学習、思考時間8段階、ライブ変換を実装しました。ことえり風は主な編集・変換操作を対象とします。
- Windows の Mozc C++ 側で作る追加候補、独自リライター、誤用の赤い点線、確定済み文字の再変換、Tab による文の続き予測、かな配列入力、CPU 専用の mitsume、設定アプリ、自動更新は未移植です。Tab は変換に使います。複数文節の候補順は上位の文の差から求めます。本家のベンチマーク値はこの版には適用できません。
- プライベート入力は文脈参照、AI、個人学習とユーザ辞書を使いません。学習をオフにしても既存の記録は残ります。学習ファイルの削除は入力ソースを外してログアウト後、再ログインしてから行ってください。

## GitHub Actions

[Apple Silicon ビルド](https://github.com/over-keys/AsteriaMac/actions/workflows/apple-silicon.yml) は main のコード変更時に実行されます。「Run workflow」で手動実行する場合も、通常版は macos-26、dictionary_only のチェックなしでビルドできます。辞書版にはチェックを入れます。成果物の保存期間は7日間です。

データの抽出は Ubuntu で行い、Mac に転送後に再度 SHA-256 を照合します。macos-26 と macos-15 は arm64 でビルドと実行テストを行います。macos-15-intel は予備の設定で、実行テストは Intel 上で行い、配布用に arm64 をクロスコンパイルします。いずれも Actions での推論テストは CPU を指定します。インストール後のアプリは Metal の利用を試みます。

## 削除

入力ソースから Asteria Mac を外し、ログアウトして再ログインします。Finder の「移動」→「フォルダへ移動」で /Library/Input Methods を開き、AsteriaMac.app だけを取り除きます。個人の学習やユーザ辞書も削除する場合は、必要な辞書を退避した上で ~/Library/Application Support/AsteriaMac を取り除きます。

## 出典とライセンス

Asteria © 2026 aruiki, stemstudio.jp。Mac 移植部分を含むソースは [AGPL-3.0-only](LICENSE)。本家のリビジョンと変更点は Tools/engine.sh と Tools/metal.py にあります。Tests/Headers/asteria_engine.h と docs/licenses.md は本家 v5.18.2 由来です。Mozc の入力表と Info.plist のモード定義は [BSD-3-Clause ほか](Resources/LICENSE-Mozc.txt)。llama.cpp は [固定コミット](https://github.com/ggml-org/llama.cpp/tree/7fe450e19305b828c199d602c23a8337aaa1f03b) を使用します。モデルや辞書の条件は [本家のライセンス一覧](docs/licenses.md) およびアプリの Resources/Data 内の各 NOTICE・LICENSE を参照してください。再配布する際は対応ソース一式と第三者表示を添付してください。
