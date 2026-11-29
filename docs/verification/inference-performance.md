# 画像AIの推論時間

2B の実モデルを macOS の Apple M4 Pro 仮想マシンで計測した。iPhone 実機の速度・消費電力を示すものではない。450M の MLX はこの計測の対象外。

## 結果

| 2B の区間 | 変更前：中央値（範囲） | greedy 優先の候補（不採用）：中央値（範囲） |
| --- | ---: | ---: |
| モデルのロード | 0.965 秒（0.799–2.100） | 0.738 秒（0.612–1.134） |
| 初回の分類 | 7.746 秒（7.364–8.613） | 8.031 秒（7.401–8.331） |
| 定常の分類 | 8.440 秒（7.313–10.629） | 8.431 秒（7.378–8.937） |

候補では、greedy の首位トークンだけを文法で先に検査し、許可されなければ従来どおり全語彙に文法を適用した。25/25 件でトークン ID 列・生の JSON・activity/subject/cue が完全一致し、失敗・タイムアウトはなかった。この一致はテスト画像で出力が変わらなかったことを示し、画像の正解ラベルとの一致を評価したものではない。

定常の差は 0.009 秒（0.1%）で、実行間のばらつきに収まった。ロード処理はこの候補でも同一で、初回・定常とも高速化を確認できなかったため、greedy 優先は採用しなかった。

### 2B の処理内訳とバッチ調整

2 枚目（開いた本）の定常呼び出しを別途プロファイルした。各 prefill の終了で GPU の完了を待つため、この内訳は上の通常計測と別に取得した。画像エンコードは既に Metal（`MTL0`）を選択していたが、VM の Apple Paravirtual device は Flash Attention など一部の演算に非対応で、CPU フォールバックが発生していた。

| 処理 | 変更前（1 回） | 採用後（1 回） |
| --- | ---: | ---: |
| 画像エンコード（mmproj） | 2,531 ms | 2,364 ms |
| 画像トークンの prefill（576 トークン） | 2,239 ms | 1,956 ms |
| テキストの prefill（画像前後、計 146 トークン） | 733 ms | 615 ms |
| 生成（27 トークン） | 2,327 ms（86.2 ms/トークン） | 2,428 ms（89.9 ms/トークン） |

画像は 576 トークンだが、変更前は論理バッチ上限 512、マイクロバッチ上限 256 のため分割していた。画像やトークン上限を変えず、576 トークンを一度に渡す設定を比較した。

| 2B の区間 | 変更前：512/256 | 候補：576/576 | 採用：576/288 |
| --- | ---: | ---: | ---: |
| モデルのロード | 0.965 秒（0.799–2.100） | 0.545 秒（0.468–0.926） | 0.494 秒（0.441–0.503） |
| 初回の分類 | 7.746 秒（7.364–8.613） | 7.181 秒（6.299–8.007） | 7.201 秒（6.641–7.300） |
| 定常の分類 | 8.440 秒（7.313–10.629） | 7.145 秒（6.428–8.494） | 6.980 秒（6.365–7.637） |
| 正確に一致した出力 | — | 25/25 | 25/25 |

576/288 は 1 論理バッチを内部で 2 マイクロバッチに分ける。定常の中央値が **1.460 秒短縮（17.3%）**、初回は 0.544 秒短縮（7.0%）し、トークン ID 列・生の JSON・activity/subject/cue は全件一致した。モデルのロードは、OS キャッシュを消去していないため高速化として数えない。

VM 上で llama.cpp が予約した言語モデルの計算バッファー（Metal と CPU の合計）は、変更前 149.0 MiB、576/576 で 335.2 MiB、576/288 で 167.6 MiB。576/288 は単一マイクロバッチより少ないバッファーで同等以上の定常性能だったため採用した。これはプロセス全体のピークメモリではなく、実機での消費メモリは未計測。

iOS では、モデルと画像プロジェクターを読み込んだ後、推論コンテキストを作成する直前に `os_proc_available_memory()` でアプリのメモリ上限までの残りを確認する。残りが **536 MiB**（従来コンテキストの見積もり 256 MiB ＋ バッチ拡大分を切り上げた 24 MiB ＋ 予備 256 MiB）を超える場合のみ 576/288 を使用し、それ以外は従来の 512/256 を使用する。これは作成時点の保守的な目安であり、iPhone 実機でのカメラ稼働時のピークメモリや分類完走は未確認。

判定を追加した後も、VM 上で 576/288 の 25 件と、メモリ不足を模擬して 512/256 に切り替えた 1 試行の 5 件すべてで、トークン ID 列・生の JSON・解析結果が変更前と完全一致した。

450M は、同じトークナイザーで同じ 216 通りの出力候補を毎回エンコードする代わりに、モデルロード時に一度エンコードし、分類ごとに未使用の制約をコピーする。画像処理、プロンプト、トークン選択は従来どおり。制約を使い回しても分類間で進行状態が漏れないことをユニットテストで確認した。450M の実モデルは未計測で、実機の高速化幅は未確認。

## 測定方法

- 同じ macOS VM、arm64 Release の llama.cpp、同じモデルとプロジェクターを使用した。アプリと同じ `Native/LFMBridge/LFMNativeEngine.mm` をホスト用ハーネスにリンクした。
- 各版を 5 回別プロセスで起動し、各プロセスで同じ順番（机、開いた本、画面、離席、遮蔽）に 768×768 の合成 RGB 画像を 1 回ずつ分類した。画像は `scripts/vision_smoke.mm` で決定的に生成し、撮影・RGB 生成・結果の JSON 解析は計測から外した。OS のファイルキャッシュは消去していない。
- ロード、初回分類、残り 4 枚の分類を別々に計測した。ロードと初回は各 5 件、定常は各 20 件の中央値と範囲。生成したトークン ID 列（終了トークンをサンプルした場合はそれも含む）、生の JSON、activity・subject・cue を全件比較した。

## 再計測

1. llama.cpp を `Native/llama-revision.txt` のリビジョンに合わせ、FoLog のディレクトリで macOS 用ランタイムをビルドする。

   ```sh
   cmake -S "$HOME/src/llama.cpp" -B .build/inference-host -G Ninja \
     -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release \
     -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
     -DGGML_BLAS=ON -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF \
     -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
     -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_MTMD=ON \
     -DLLAMA_SUBPROCESS=OFF -DMTMD_VIDEO=OFF
   cmake --build .build/inference-host --target mtmd --parallel 6
   ```

2. [固定リビジョン](https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF/tree/b36554cfd35854b06429900131730cd80f092cdb) の 2 ファイルを取得し、SHA-256 を照合する。モデルはコミットしない。

   | ファイル | SHA-256 |
   | --- | --- |
   | `LFM3-VL-2B-QAD-Q4_0.gguf` | `621c455376cb96a20891697deb9975c6fb47dd5ea98ed3ad1f3b7e8f24f0b1e6` |
   | `mmproj-LFM3-VL-2B-F16.gguf` | `1d8e6e58eefc093e09d6332f081516e1ddbd5b35cfca7f35463fb270db230b1e` |

3. 比較対象のブランチをチェックアウトした作業ツリーのルートで以下を実行する。変更前（`a87902d` に計測ハーネスだけを追加した `b6393eb`）は別の作業ツリーにチェックアウトし、同じモデルと llama.cpp のビルドを共有する。greedy 優先の候補は不採用のためブランチに含まれない。出力が異なる場合、`--compare` は終了コード 1 を返す。再現計測は前後とも既定の 5 回で行い、比較結果の `run_counts_match` と `outputs_identical` が両方 `true` であることを確認する。

   ```sh
   (
     set -e
     candidate_root="$(git rev-parse --show-toplevel)"
     benchmark_dir="$candidate_root/.build"
     baseline_root="$benchmark_dir/inference-baseline"
     git worktree add --detach "$baseline_root" b6393eb
     trap 'git worktree remove "$baseline_root"' EXIT

     python3 "$baseline_root/scripts/run_vision_smoke.py" "$HOME/src/llama.cpp" \
       "$benchmark_dir/inference-host" "$benchmark_dir/inference-model" \
       > "$benchmark_dir/inference-before.json"
     python3 "$candidate_root/scripts/run_vision_smoke.py" "$HOME/src/llama.cpp" \
       "$benchmark_dir/inference-host" "$benchmark_dir/inference-model" \
       --compare "$benchmark_dir/inference-before.json" > "$benchmark_dir/inference-after.json"
   )
   ```

   ホスト用ハーネスでは通常 576/288 を使う。`FOLOG_VISION_LOW_MEMORY=1` を指定するとメモリ不足を模擬して 512/256 を使い、同じ基準出力と比較できる。`--diagnostics` で実際のバッチ設定を確認できる。内訳の計測には、比較対象の作業ツリーのハーネスで `--profile --diagnostics` を指定する。
