# 画像AIの推論時間

2B の実モデルを macOS の Apple M4 Pro 仮想マシンで計測した。iPhone 実機の速度・消費電力を示すものではない。450M の MLX はこの計測の対象外。

## 結果

| 2B の区間 | 変更前：中央値（範囲） | greedy 優先の候補：中央値（範囲） |
| --- | ---: | ---: |
| モデルのロード | 0.965 秒（0.799–2.100） | 0.738 秒（0.612–1.134） |
| 初回の分類 | 7.746 秒（7.364–8.613） | 8.031 秒（7.401–8.331） |
| 定常の分類 | 8.440 秒（7.313–10.629） | 8.431 秒（7.378–8.937） |

候補では、greedy の首位トークンだけを文法で先に検査し、許可されなければ従来どおり全語彙に文法を適用した。25/25 件でトークン ID 列・生の JSON・activity/subject/cue が完全一致し、失敗・タイムアウトはなかった。この一致はテスト画像で出力が変わらなかったことを示し、画像の正解ラベルとの一致を評価したものではない。

定常の差は 0.009 秒（0.1%）で、実行間のばらつきに収まった。ロード処理は候補でも同一で、初回・定常とも高速化を確認できなかったため、**2B の最適化は採用せず、製品の 2B 経路は変更していない**。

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

3. 変更前（`a87902d` に計測ハーネスだけを追加した `b6393eb`）で計測し、同じモデルとビルドディレクトリを使って比較対象を計測する。上表の候補は不採用のためブランチに含まれない。出力が 1 件でも異なる場合、`--compare` は終了コード 1 を返す。

   ```sh
   # 変更前
   python3 scripts/run_vision_smoke.py "$HOME/src/llama.cpp" \
     .build/inference-host .build/inference-model > .build/inference-before.json
   # 比較対象
   python3 scripts/run_vision_smoke.py "$HOME/src/llama.cpp" \
     .build/inference-host .build/inference-model \
     --compare .build/inference-before.json > .build/inference-after.json
   ```
