# 統合版のビルドと確認

[本家の macOS 対応 PR #537](https://github.com/aruiki/Asteria-Japanese-IME/pull/537) で提案された Mozc の macOS 移植を使います。Asteria 本体のバージョンは 5.22.0、統合版の配布ファイル名は AsteriaMac-0.3.1-preview-arm64.pkg です。

## GitHub Actions

[ワークフロー](../.github/workflows/m2.yml) は feature/m2-hybrid にコード変更を push すると動きます。Linux で辞書と配布データを準備し、Apple Silicon でライブラリをビルドします。入力・設定のテストに合格したらインストーラーを作成し、使い捨ての macOS ランナーにインストールして確認します。成功時に ZIP を 7 日間保存します。

## 手元でビルドする場合

Apple Silicon の Mac に Xcode 16 以降を導入し、初期設定を済ませてください。Git、Python 3.12、Bazelisk、CMake、msitools、Rust stable と rust-docs が必要です。ダウンロードとビルドに数十 GB の空きが必要です。

~~~sh
git clone --branch feature/m2-hybrid --single-branch https://github.com/over-keys/AsteriaMac.git
cd AsteriaMac
bash Hybrid/Build.command
~~~

最初のビルドは時間がかかります。成功したら dist に pkg、SHA-256、Install.txt ができます。このコマンドはインストールしません。ビルド作業用のフォルダが既にある場合は再利用せず、新しく clone した場所で実行してください。ルートの Build.command は従来版用です。

## 変更箇所

| ファイル | 内容 |
| --- | --- |
| [checkout.sh](checkout.sh) | Asteria と Mozc を指定したコミットに固定し、Windows 共通部分と macOS 用パッチを適用 |
| [runtime.sh](runtime.sh)・[light.py](light.py) | Metal と Mitsume のライブラリを用意し、モデル選択と切り替え時のメモリ解放を追加 |
| [warm.py](warm.py) | モデルが読み込み中のとき、スペースキーで辞書変換する設定を追加 |
| [models.py](models.py) | 非同期読み込み中のモデル再選択と、アイドル解放後の辞書変換 |
| [ranges.patch](ranges.patch) | 再変換前の全文照合と、確定取り消し時の UTF-16 範囲の検証 |
| [guard.patch](guard.patch) | 置換範囲の反映が遅れるアプリで、校正開始直後のキー操作を保留 |
| [proof.patch](proof.patch) | 高精度モデルを使う 1 文の校正、選択範囲の再確認、アプリの応答が遅い場合の再確認 |
| [menu.py](menu.py) | 入力メニューと設定画面のモデル、ライブ変換、MultiType を連動 |
| [package.py](package.py) | アプリ、設定、モデル、常駐サービス、インストール記録の名前を試験版専用に変更 |

## テストの範囲

[test_models.py](test_models.py) で連続したモデル変更とメモリ解放後の辞書変換、[test_package.py](test_package.py) でアンインストール時の認証結果を模擬します。次のテストも毎回実行します。

- [check.sh](check.sh) で Mozc のセッション、変換、入力コントローラ、候補表示、校正、SwiftUI 設定を検査します。AI のない場合のテストには空のモデルフォルダを指定します。設定の Qt テストは [build.sh](build.sh) で別に実行します。
- [test_warm.py](test_warm.py) は AI の状態を模擬し、準備中、準備完了、設定オフ、パスワード欄など 12 通りでスペースキーの処理を検査します。
- [verify.sh](verify.sh) が配布先のパス、署名、arm64、常駐サービス、実モデルを検査します。[smoke.py](smoke.py) は軽量モデルを直接、[installed.cc](installed.cc) は Mozc が使う C++ クライアントを通じて呼び出します。AI が「にほんご」の先頭に「日本語」を返すことを求めます。
- 実機で確認が必要な点は、入力ソースの追加、Metal での高精度変換、モデル切り替え時のメモリ、テキストエディット・ブラウザでの候補位置と校正時の文字の保持、Word・Excel での通常入力です。動作を比べる場合は、最初のモデル読み込みと、読み込み後の連続した変換を分けて測定します。
