# ログを人とAIで調べる

共有注文アプリの同じ実行ログをまず自分で調べ、必要に応じてAmazon Bedrockの回答と比べます。AIには一度のログ検索だけを許し、今回の実行記録にあるJSONログ1件だけを返します。ログにない原因や影響は、分からないまま区別します。

AIの回答は調査の補助です。運用上の判断や障害原因の確定には使いません。

## 始める前に

共有アプリの[固定版README](https://github.com/toma1110/aws-observability-sample-app/blob/27cb21666746179fb8fd83aab73fcbcf98e3aa41/README.md)を読みます。CloudShellに固定版アプリの実行で作られた`run-evidence.txt`があれば、それを使い、アプリや注文を再実行しません。ファイルがなければ、共有アプリREADMEの「2 実行環境と権限を準備する」から「5 4種類の注文を実行する」に従って準備・配置し、4種類の注文を実行して`run-evidence.txt`を作ります。S05の記録をPCへ保存して確認するまでは、共有アプリ、`run-evidence.txt`、その他の実行記録を削除しないでください。後片付けは、このREADMEの「後片付け」に進んでから行い、共有アプリのAWSリソースは共有アプリREADMEの「7 後片付け」に従って削除します。

講座のリソースURLからこのREADMEを開き、共有アプリを配置したCloudShellで、共有アプリのリポジトリ直下にいることを`pwd`で確認してください。ブロック内の`EXERCISE_COMMIT`はREADMEの掲載版ではなく、演習ファイルを取り出す配布済み固定版です。ブロックをまとめて実行すると演習資料が共有アプリのリポジトリ内へ展開されます。既に演習資料のフォルダーがある場合は上書きせず、停止して既存の記録を確認してください。

```bash
(
set -euo pipefail
EXERCISE_COMMIT='f88b24e37cafe327f042cba8ef4a59b16078a6bf'
EXERCISE_DIR='consumers/ai-poc-to-production-fde/s05'
TEMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TEMP_REPO"' EXIT
if [ -e "$EXERCISE_DIR" ]; then
  echo "演習資料のフォルダーが既にあるため停止しました。既存ファイルは上書きしません。"
  exit 1
fi
git clone --quiet https://github.com/toma1110/ai-poc-to-production-fde-hands-on.git "$TEMP_REPO/repo"
git -C "$TEMP_REPO/repo" archive "$EXERCISE_COMMIT" \
  "$EXERCISE_DIR/.gitignore" \
  "$EXERCISE_DIR/ai-review.template.json" \
  "$EXERCISE_DIR/human-investigation.template.json" \
  "$EXERCISE_DIR/hypothetical-investigation.example.json" \
  "$EXERCISE_DIR/investigate.py" \
  "$EXERCISE_DIR/test_investigate.py" | tar -x -C .
test -f "$EXERCISE_DIR/investigate.py"
printf '共有アプリのHEAD（v1.0.2と一致すること）: '
git rev-parse HEAD
)
```

最後に表示される`git rev-parse HEAD`は、演習リポジトリではなく、現在いる共有アプリのリポジトリの確認です。`3a3599121537bb83a9b7afd42162a8635aeee59b`（タグ`v1.0.2`）と一致することを確認してください。

BedrockでAI調査を行う場合は、まずAWSコンソールで使用中のアカウントとロール、リージョンが東京（`ap-northeast-1`）であることを確認します。CLIを使う場合は`aws sts get-caller-identity`で、現在のアカウントと呼び出し元を確認できます。Amazon Bedrockのモデルカタログで東京を選び、Amazon Nova Lite（`amazon.nova-lite-v1:0`）を検索してください。モデルがカタログに表示されても、現在のロールに呼び出す権限があるとは限りません。権限確認のためだけに追加の推論を実行しないでください。

AI調査で実際に`AccessDenied`が返った場合は、使用中のアカウント・ロールとエラーを確認します。Converse APIの呼び出しには、推論対象と使用するBedrockプロジェクトへの`bedrock:InvokeModel`権限が必要です。[Converse APIの必要な権限](https://docs.aws.amazon.com/bedrock/latest/APIReference/API_runtime_Converse.html)を参照して、現在のロールに対する権限を確認してください。自分で権限を変更しないでください。組織アカウントで、組織側の設定や権限変更が必要な場合に限り、組織の管理者へ相談します。Bedrockを使わずに人だけでログを調べて記録する手順は続けられます。

推論は最大350出力トークンです。このS05資料フォルダーでの実行は、異なるrequest IDを使う通常調査4件まで（各2回、合計8回）と、架空ログの動作確認1回（合計2回）に分かれ、合計10回を上限にします。request IDごとの2回目は同じtool resultを使った最終回答です。一度使ったrequest IDや動作確認枠は再実行できません。APIエラーや想定と異なるtool要求が返った場合も、その回数は消費され、自動再試行しません。上限に達した場合やエラーが出た場合は追加実行を止めて状態を確認してください。`api-usage.json`を削除・初期化して上限を戻さないでください。

## 実行結果を準備する

固定版アプリを実行した同じCloudShellで、共有アプリのリポジトリ直下に移動します。次のファイルとフォルダーがあることを確認してください。

```text
run-evidence.txt
consumers/ai-poc-to-production-fde/s05/
```

`run-evidence.txt`は、共有アプリの`run_scenarios.py`が今回実際に出力したものを使います。別の実行のログを混ぜたり、JSON例を実行記録として作ったりしないでください。

## 先に自分で調べる

S05の資料フォルダーへ移動します。

```bash
cd consumers/ai-poc-to-production-fde/s05
```

`run-evidence.txt`からJSONログを一つ選び、表示された`requestId`を使ってS05の資料フォルダーで次を実行します。

```bash
export REQUEST_ID='run-evidence.txtに表示されたrequestId'
python3 investigate.py --show-log --request-id "$REQUEST_ID"
```

`REQUEST_ID`には今回の`run-evidence.txt`に表示された実際の値を入れてください。画面にはそのIDの`request_complete` JSONログ1件だけが表示されます。HTTP応答や注文入力を根拠に加えず、そのJSONに記録された事実と、ログだけでは分からないことを先に記録します。アプリを実行する時点では操作名や入力条件を知るため、完全に情報を伏せた比較ではありません。その前提を記録し、原因についての判断に入力条件など他の情報を使った場合は「追加で確認した証拠」として分けてください。

人の調査にかかった時間は、調べ始める前と終わった後に、実際の時刻とタイムゾーンを記録してください。たとえば`date --iso-8601=seconds`はCloudShellの時刻とタイムゾーンを表示します。時刻や結論を後から推測して埋めないでください。

テンプレートをコピーして編集します。前の調査記録が残っていたら、上書きせず、先に「次のIDを調べるとき」を確認してください。

```bash
cp human-investigation.template.json human-investigation.json
nano human-investigation.json
```

`request_id`と`evidence_request_ids`には表示された実際の`requestId`を入れ、`query`にはそのJSONだけに答える問いを書きます。`started_at`と`completed_at`にはタイムゾーン付きの実時刻を入れ、`findings`と`uncertainty`には自分の調査結果と残る不明点を書きます。Bedrockを呼ぶ前にこの記録を保存してください。人の調査内容やシナリオ名はBedrockへ送信されず、AI toolには同じJSONログ1件と同じ問いだけが渡ります。

### 記入例を日本語で読む（任意）

調査結果の書き方を確認したいときは、次を実行します。

```bash
python3 -m json.tool --no-ensure-ascii hypothetical-investigation.example.json
```

`findings` にログから読み取れたこと、`uncertainty` に追加の調査が必要なことが日本語で表示されます。「3分程度」は教材用の想定時間です。実測時間との比較には使えません。記入例を読むだけなら、ここで完了です。

### 自分の調査記録を検証する

AIとの比較に進む方は、先ほどの `human-investigation.json` に自分が調べたリクエストID、問い、時刻、結果を記入して保存してください。記入例は別ファイルのままにしておきます。次のコマンドで、自分の記録が今回の実行ログと対応しているか確認できます。Bedrockの呼び出しはありません。

```bash
python3 investigate.py --validate-only
```

`requestId`が違う場合は停止し、人の記録と実行ログを確認してください。

## AIの調査を行う

人の記録を保存し、対応する実行ログを確認した後に限り、次を実行します。

```bash
python3 investigate.py
```

AIは必須の`search_run_logs` toolを一度呼び、選んだ`requestId`のログだけを受け取ります。ファイルを開いたりAWSを操作したりするtoolはありません。AIが別のtoolや別の入力を要求したときは停止します。

回答は`ai-investigation-<requestId>.json`に保存されます。このファイルには、人の記録、対象ログ、AI回答、各Converse応答の利用量、API応答時間が含まれます。API応答時間は人が回答を確認・修正した時間ではありません。

AIの回答を確認するときは、実際に確認を始めた時刻と終えた時刻を記録します。`ai-review.json` の `kept_or_corrected_findings` の冒頭に今回の `requestId` を書き、回答を残した点と修正した点を続けます。追加で見た証拠と不確かな点も記入します。

```bash
cp ai-review.template.json ai-review.json
nano ai-review.json
```

この確認記録と結果JSONは自分の学習記録です。公開リポジトリへ追加せず、必要な比較情報を後段の演習に使う場合は、自分の実測記録として保管してください。実ログや実アカウント情報を公開しないでください。

所要時間は次の3つを分けて記録します。実測modeの人の調査時間は`human-investigation.json`の開始・完了時刻、BedrockのAPI応答時間は`ai-investigation-*.json`、AI回答を人が確認・修正した時間は`ai-review.json`の開始・完了時刻から得ます。想定modeには人の調査時間がありません。API応答時間だけを人の作業時間や短縮時間と読み替えず、想定例と実測値から短縮率を出しません。必要なら「AI支援の経過時間」をAPI応答時間と人の確認時間の合計として併記できますが、どの区間を足したか明記し、準備時間を含まない経過時間として扱います。

## Converseのtool-useだけを試す場合

人の比較記録や共有アプリの実行ログを使わず、架空ログでtool-useを一度だけ確認するには、次を使います。

```bash
python3 investigate.py --smoke-test-only
```

このモードは`human-investigation.json`と`run-evidence.txt`を読みません。2回のConverse呼出しだけを使い、結果を`smoke-test-only.json`へ分けて保存します。これは動作確認用の架空ログで、共有アプリの実行結果や人とAIの比較データには含めません。動作確認はこのS05資料フォルダーで1回だけ実行できます。実行後は同じローカル呼出し予算を消費するため、`api-usage.json`の残りを確認してください。

## うまくいかない場合

- `No recognized completed app JSON logs`が出たら、共有アプリが今回出力した`run-evidence.txt`を確認します。
- 選んだログが見つからない場合は、別runの値で補わず、記録したrunとrequest IDを確認します。
- AWSの権限エラー、model IDエラー、tool要求の不一致が出たら、繰り返し実行せずエラーと利用量ファイルを確認します。
- 通常調査8回、動作確認2回、request IDごとの2回、または動作確認の1回制限に達した場合は停止します。`api-usage.json`を消して上限を戻さないでください。

## 記録を保存して後段へ進む

### 何を保存するか

次の章で使う記録を、共有アプリを片付ける前にPCへ保存します。**実際のログを調べた場合は、リクエストIDごとに1つのZIPを作ります。**

| 行ったこと | 保存するもの |
| --- | --- |
| 人だけでログを調べた | `run-evidence.txt` と `human-investigation.json` の2点で次へ進めます。 |
| AIにも同じログを渡した | 上の2点に、対象IDのAI調査結果、作成した確認記録、利用回数の記録を加えます。失敗した場合も、残った記録は保存します。 |
| 架空ログで動作確認もした | 動作確認の結果は別ファイルでZIPに入ります。人とAIを比較するデータからは除きます。 |

**架空ログの動作確認だけを行った場合**は、実ログも人の回答も不要です。次のZIP作成は飛ばしてください。S05の資料フォルダーで `realpath -e smoke-test-only.json api-usage.json` を実行し、表示された絶対パスを **Actions → Download file** に1件ずつ貼り付けます。PCの動作確認用フォルダーに保存し、下の照合表の最後の2行を確認します。結果が見つからないときはエラーと利用回数を確認し、再実行しません。

### 1件分のZIPを作る

S05の資料フォルダーで始めます。下の手順は人の記録を検証し、そこから対象のIDを取り出します。AIは呼び出しません。別のIDを調べたときの確認記録が残っている場合は、先に「次のIDを調べるとき」を確認してください。

```bash
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_ROOT="$HOME/s05-records"
RUN_DIR="$RUN_ROOT/$RUN_ID"
ZIP_PATH="$RUN_ROOT/$RUN_ID.zip"
if ! RESULT="$(python3 investigate.py --validate-only)"; then
  echo "S05の作業場所と人の調査記録を確認してください。"
elif ! REQUEST_ID="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["requestId"])' <<< "$RESULT")"; then
  echo "対象IDを読み取れなかったため停止しました。"
elif ! cd ../../..; then
  echo "共有アプリのフォルダーに戻れなかったため停止しました。"
elif [ -e "$RUN_DIR" ] || [ -e "$ZIP_PATH" ]; then
  echo "同名の保存先があるため停止しました。既存の内容は上書きしないでください。"
elif mkdir -p "$RUN_ROOT" && mkdir "$RUN_DIR"; then
  if cp run-evidence.txt "$RUN_DIR/" && cp consumers/ai-poc-to-production-fde/s05/human-investigation.json \
    "$RUN_DIR/"; then
    ARCHIVE_FILES=(run-evidence.txt human-investigation.json)
    COPY_OK=true
    for FILE_NAME in "ai-investigation-$REQUEST_ID.json" ai-review.json api-usage.json smoke-test-only.json; do
      SOURCE="consumers/ai-poc-to-production-fde/s05/$FILE_NAME"
      if [ -f "$SOURCE" ]; then
        if cp "$SOURCE" "$RUN_DIR/"; then
          ARCHIVE_FILES+=("$FILE_NAME")
        else
          COPY_OK=false
        fi
      fi
    done
    if [ "$COPY_OK" = true ]; then
      (cd "$RUN_DIR" && python3 -m zipfile -c "$ZIP_PATH" "${ARCHIVE_FILES[@]}") && printf '保存先を作成しました: %s\n対象ID: %s\n' "$RUN_ID" "$REQUEST_ID"
    else
      echo "今回の記録をすべて保存できなかったため停止しました。"
    fi
  else
    echo "今回の記録を保存できなかったため停止しました。"
  fi
else
  echo "保存先を安全に新規作成できなかったため停止しました。"
fi
```

「保存先を作成しました」と表示されたら、`RUN_ID`（保存した日時）と `REQUEST_ID`（調べたログのID）を控えます。同名の保存先がある場合や失敗した場合は、既存の内容を上書きしません。原因を確認し、S05の資料フォルダーに戻ってから新しい日時でZIPを作り直します。

### PCで開いて照合する

1. CloudShellで `python3 -m zipfile -l "$ZIP_PATH"` を実行し、一覧のファイル名とサイズを確認します。必要なファイルが足りない場合は、元の記録を残して保存手順を見直します。
2. `realpath "$ZIP_PATH"` で表示された絶対パスをコピーし、**Actions → Download file** に貼り付けます。PCで `ドキュメント\FDE-course-records\S05\<RUN_ID>` など、今回専用のフォルダーに展開します。
3. 保存したファイルをPCで開き、次の表で今回行った作業に当たる行を確認します。第6章の評価と第9章の提案には、この保存版を使います。

| ファイル | 確認すること |
| --- | --- |
| `run-evidence.txt` と `human-investigation.json` | 選んだログの `requestId` と人の記録の `request_id` が一致し、`evidence_request_ids` にもそのIDが含まれること。 |
| `ai-investigation-<requestId>.json` | ファイル名と `request_id` を照合します。`status` が `completed` なら `tool_result.app_log.requestId` も同じか確認します。失敗や中断の記録は完成した回答に数えません。 |
| `ai-review.json` | 専用のID欄はありません。`kept_or_corrected_findings` に書いた対象IDと、確認開始・終了時刻、修正内容を見直します。 |
| `api-usage.json` | この資料フォルダーでの累計です。通常調査は `main_request_calls` の対象ID、動作確認は `smoke_calls` を見ます。呼び出し回数には失敗も含まれます。 |
| `smoke-test-only.json` | `test_only` が `true` で、架空のIDは `SYNTHETIC-SMOKE-ONLY` です。実ログのIDとは照合しません。 |

### 次のIDを調べるとき

ZIPには指定した1件のAI調査結果だけが入ります。次のIDに進む前に、前のZIPをPCで開いて確認し、S05の資料フォルダーにある前の `human-investigation.json` と、作成した場合は `ai-review.json` を別の場所へ退避します。次の調査では空のテンプレートから書き始めます。元のログ、ID別のAI調査結果、累計の `api-usage.json` はそのまま残してください。

AI調査が未完了で後から同じ実行を再開する場合は、CloudShellの同じ作業場所とS05資料フォルダーを使い、残っている`api-usage.json`を保ったまま続けます。すでに上限に達した枠や一度使ったrequest IDを再実行しません。`api-usage.json`を削除・初期化して同じ実行の回数を戻すこともできません。再開前に、残り回数と保存済みの人の記録を確認してください。

## 後片付け

S05資料を使ったログ調査とBedrock呼出しは追加の永続AWSリソースを作成しません。Bedrock Runtimeの呼出し料金は発生します。共有アプリのLambdaとCloudWatch Logsは共有アプリのstackが存在する間残るため、別料金が発生します。演習後は共有アプリREADMEの手順でstackを削除し、CloudWatch Logsや実行中のリソースが残っていないことを確認してください。

### CloudShellに残った学習記録

PCで全件の保存物を開き、第6章と第9章で使い終えた後に片付けます。途中で再開する場合は、作業ファイルと `api-usage.json` を消さずに残してください。

- 動作確認だけの場合は下のコマンドを使いません。もう再開しないことを確認し、今回の `smoke-test-only.json` と `api-usage.json` だけを片付けます。
- 実ログを調べた場合は、共有アプリのリポジトリ直下に戻り、`pwd` を確認してください。下のコマンドは指定した1件分の保存先に加え、作業場所の元ログ、人の記録、確認記録、利用回数の記録も削除します。複数件ある場合は**すべてのZIPをPCで確認してから**、控えたIDと保存日時の組ごとに実行します。別の場所に退避した記録は、PCの保存内容と照合して個別に片付けます。

まず `REQUEST_ID` と `RUN_ID` に控えた値を入れて一覧を表示します。この段階ではまだ削除しません。

```bash
REQUEST_ID='今回調べたログに表示された実際のrequestId'
RUN_ID='上の保存で表示された実際のRUN_ID'
RUN_ROOT="$HOME/s05-records"
RUN_DIR="$RUN_ROOT/$RUN_ID"
ZIP_PATH="$RUN_ROOT/$RUN_ID.zip"
pwd
ls -la "$RUN_DIR" && python3 -m zipfile -l "$ZIP_PATH"
```

保存日時・対象ID・ファイル名をPCの控えと照合し、今回の保存物だけが並ぶことを確認してください。別のファイルがある場合、一覧を確認できない場合、または作業場所が違う場合は停止します。確認できた場合に限り、同じターミナルで次を実行します。

```bash
if [ -d "$RUN_DIR" ] && [ -f "$ZIP_PATH" ]; then
  if ls -la "$RUN_DIR" && python3 -m zipfile -l "$ZIP_PATH"; then
    rm -f "$RUN_DIR/run-evidence.txt" \
      "$RUN_DIR/human-investigation.json" \
      "$RUN_DIR/ai-investigation-$REQUEST_ID.json" \
      "$RUN_DIR/ai-review.json" \
      "$RUN_DIR/api-usage.json" \
      "$RUN_DIR/smoke-test-only.json" &&
    rmdir "$RUN_DIR" &&
    rm -f "$ZIP_PATH" &&
    rm -f consumers/ai-poc-to-production-fde/s05/human-investigation.json \
      "consumers/ai-poc-to-production-fde/s05/ai-investigation-$REQUEST_ID.json" \
      consumers/ai-poc-to-production-fde/s05/ai-review.json \
      consumers/ai-poc-to-production-fde/s05/smoke-test-only.json \
      consumers/ai-poc-to-production-fde/s05/api-usage.json \
      run-evidence.txt &&
    ls consumers/ai-poc-to-production-fde/s05 &&
    test ! -e run-evidence.txt
  else
    echo "保存内容を確認できないため停止しました。"
  fi
else
  echo "指定した専用フォルダーまたはZIPが見つからないため停止しました。"
fi
```

`rmdir` が失敗したら、フォルダーに何が残っているか調べます。確認していないファイルは消さないでください。`api-usage.json` の削除は演習終了時の片付けに限ります。共有アプリのAWSリソースの削除と残存確認は、共有アプリの手順書に沿って別に行います。
