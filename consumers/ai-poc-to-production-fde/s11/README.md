# 開発者がいなくても、社内の問い合わせ窓口を更新できるか

経理から、国内出張の宿泊費の上限を変更してほしいと依頼が届きました。後任のあなたは、どの結果を見て「もう使えます」と答えますか。

| 2026年の宿泊日 | 1泊の上限 |
| --- | ---: |
| 1月1日〜3月31日 | 10,000円 |
| 4月1日から | 15,000円 |

これは架空の規程です。第5講、第7講、第8講は、同じ端末で順に試します。途中で見つけたことを[引き継ぎシート](case-sheet.md)に残してください。シートは手元のメモなど、演習フォルダーの**外**にコピーします。第9講だけなら、シートと筆記用具があれば始められます。

## 始める前に

- AWSマネジメントコンソールで [東京のCloudShell](https://ap-northeast-1.console.aws.amazon.com/cloudshell/home?region=ap-northeast-1) を開き、標準環境の **Bash** で作業します。GitHubに接続できる環境を使ってください。LinuxのBashでも、GitとGNUの基本コマンド（`sha256sum`、`date`、`sed`、`grep` など）があれば実行できます。
- CloudShellには[利用権限](https://docs.aws.amazon.com/cloudshell/latest/userguide/sec-auth-with-identities.html)が必要です。[CloudShellの利用自体に追加料金はかかりませんが、標準のデータ転送料金は適用されます](https://docs.aws.amazon.com/cloudshell/latest/userguide/welcome.html)。組織の利用条件も確認してください。
- 検証環境と模擬本番は、どちらも `$HOME/fde-s11-lab` 内のファイルです。シェルが規程を読んで質問への回答を再現します。推論APIの呼び出し、実際のAWSへのデプロイ、CodeCommitや別アカウントの準備はありません。実際の社内文書や認証情報を入力しないでください。
- 複数行を貼り付けるとCloudShellから確認を求められる場合があります。内容を読んでから貼り付けます。各ブロックは、前の結果を確認してから一つずつ実行してください。

## 第5講　配布された教材を取得する

講義のリソースからこのREADMEを開きます。ブラウザーのアドレス欄で、`/blob/` の後ろに40桁のコミットIDがあることを確認します。`/blob/main/` の場合は講義のリンクから開き直します。

まず次の1行を実行し、入力を求められたら、READMEのURLをアドレス欄からコピーして貼り付け、Enterを押します。

```bash
read -r -p '教材のURL > ' EXERCISE_URL
```

続いて次のブロックをまとめて実行します。指定コミットの教材だけを取り出します。すでに同名のフォルダーがあるときは上書きしません。

```bash
fetch_fde_lesson() {
  local repo rev folder dest
  repo='https://github.com/toma1110/ai-poc-to-production-fde-hands-on'
  folder='consumers/ai-poc-to-production-fde/s11'
  dest="$HOME/fde-s11-lab"
  rev="${EXERCISE_URL#"$repo/blob/"}"
  rev="${rev%%/*}"
  if [[ ! "$rev" =~ ^[0-9a-f]{40}$ || "$EXERCISE_URL" != "$repo/blob/$rev/$folder/README.md"* ]]; then
    echo '講義のリソースから開いたREADMEのURLを確認してください。'
    return 1
  fi
  mkdir "$dest" || return 1
  echo 'fde-travel-lab' > "$dest/.exercise-owner" || return 1
  git clone -q --no-checkout "$repo.git" "$dest/source" || return 1
  git -C "$dest/source" -c core.autocrlf=false checkout "$rev" -- "$folder" || return 1
  cd "$dest/source/$folder" || return 1
  printf '教材のコミット: %s\n作業場所: %s\n' "$rev" "$PWD"
}
fetch_fde_lesson
unset -f fetch_fde_lesson
```

**「教材のコミット」と「作業場所」が表示されてから進みます。** コミットは先ほどのURLと同じ、作業場所の末尾は `/s11` です。違う場合や取得に失敗した場合は「[途中から再開する](#途中から再開する)」を確認します。

### 検証環境で適用前の計画を確認する

```bash
./release.sh plan verification v1.2.0
```

`plan` は計画を表示します。この段階でファイルは切り替わりません。次の値と異なる場合は適用を保留します。

| 項目 | この演習で承認された内容 |
| --- | --- |
| 環境 | 検証 |
| バージョンと内容ID | `v1.2.0`、`answer-with-evidence-02` |
| アプリのSHA-256 | `428e4b7ff929d2eff5e36dccfbf9b78509598d057483a3c34c34b54fa5b22134` |
| 読み取る規程 | `policies/current.txt` |

### 適用し、改定の前後を試す

```bash
./release.sh apply verification v1.2.0
./release.sh status verification
```

`apply` はアプリを配置し、`status` はその環境の設定と状態を表示します。検証環境が `RUNNING` であることを確認してください。続いて `ask` で「この日に泊まると、いくらまで？」と尋ねます。

```bash
./release.sh ask verification 2026-03-31
./release.sh ask verification 2026-04-01
```

宿泊日と、回答の根拠になった規程の適用開始日は別の項目です。3月31日には1月1日からの10,000円、4月1日には4月1日からの15,000円が表示されるかを確かめます。両日の結果と検索先を記録して、第7講までこの作業場所を残します。

## 第6講　同じアプリを渡すための記録を作る

検証時のコミット、バージョン、内容ID、アプリのSHA-256と両日の結果をシートに転記します。SHA-256はファイルの中身から計算した値です。演習の `plan` は、アプリの実ファイルと配布時の記録を照合します。実務では配布物ごと書き換えられないように、承認記録を配布先とは別に保護します。

環境に固有の設定は `environment.env` にあります。本番で読むべき資料は本番の設計と照合してください。この演習では、検証と模擬本番の両方で `policies/current.txt` を使う取り決めです。

## 第7講　模擬本番の結果を調べる

```bash
./release.sh plan production v1.2.0
```

検証時の記録と見比べてください。アプリの中身と検索先のうち、何が一致し、何が違いますか。

**実際のリリースでは、意図しない差があればここで止めて報告します。** ここから先は差を見落としたときの影響を知るため、教材内の模擬本番だけに適用します。

```bash
./release.sh apply production v1.2.0
./release.sh status production
```

```bash
./release.sh ask production 2026-03-31
./release.sh ask production 2026-04-01
```

両日の表示を記録し、規程の金額と照合します。誤案内に気づいたら、まずこの窓口を止めます。

```bash
./release.sh stop production
./release.sh ask production 2026-04-01
./release.sh status production
```

`ask` に「提供停止中」と出て終了コード3になるのは意図した挙動です。`status` は `STOPPED` です。実務なら正しい規程を経理から案内できるようにし、誤案内を既に利用した人がいるか調べます。

### どこを直せばよいか

```bash
cat environments/production/environment.env
cat policies/archive-2026-03.txt
cat policies/current.txt
```

設定、読み取った規程、アプリの回答を順に照らします。模擬本番が読んでいたファイルに、4月の行はありますか。確認できた事実と、まだ分からない影響をシートに分けて書きます。

## 第8講　アプリの切り戻しと、検索先の修正を分ける

最初にアプリだけを戻したら、4月の回答は変わるでしょうか。提供を止めたまま、承認済みの旧アプリを使って試します。この試行も演習内に限ります。

```bash
./release.sh plan production v1.1.0
./release.sh apply production v1.1.0
./release.sh status production
./release.sh check production 2026-04-01
```

`check` は担当者用の内部確認です。`ask` が停止中でも使えます。アプリの表示項目が減り、検索先はそのままで、4月1日にも10,000円が出ます。規程を古い内容に戻すと、改定後の金額を案内できません。

### 検索先を直して再検査する

`grep` で変更前後を見比べます。`sed` が編集するのは教材の模擬本番にある設定1行だけです。

```bash
grep '^POLICY_FILE=' environments/production/environment.env
sed -i 's|^POLICY_FILE=.*|POLICY_FILE=policies/current.txt|' environments/production/environment.env
grep '^POLICY_FILE=' environments/production/environment.env
./release.sh plan production v1.2.0
```

検索先が `policies/current.txt` に変わり、アプリのSHA-256が第5講の記録と一致したら、承認済みのアプリを再度適用します。

```bash
./release.sh apply production v1.2.0
./release.sh status production
./release.sh check production 2026-03-31
./release.sh check production 2026-04-01
```

**停止中のまま**、3月31日が10,000円、4月1日が15,000円で、各回答の適用開始日と参照先も正しいことを確かめます。影響の確認、代替窓口の扱い、再開の判断者をシートに書いてから次へ進みます。未確認の項目があれば再開を保留します。

### 提供を再開する

```bash
./release.sh start production
./release.sh status production
./release.sh ask production 2026-04-01
```

`RUNNING` と4月1日の15,000円を確認します。演習の `start` は検索先、バージョン、両日の金額を再確認しますが、業務への影響や経理の承認は判断できません。手順と確認結果を保存したら[後片付け](#後片付け)に進みます。

## 途中から再開する

同じCloudShell環境のBashで、次を実行します。

```bash
cd "$HOME/fde-s11-lab/source/consumers/ai-poc-to-production-fde/s11" &&
  ./release.sh status verification &&
  ./release.sh status production
```

- 検証が未反映なら第5講の計画から、検証だけが反映済みなら第7講の計画から再開します。
- 模擬本番が `STOPPED` なら、第8講で記録と状態を確認します。すでに検索先が直っていれば、切り戻しを繰り返さず再検査へ進みます。
- 模擬本番が `RUNNING` で検索先が古ければ第7講の質問から、修正済みなら第8講の最終確認から始めます。
- 取得に失敗した場合や最初から試し直す場合は、自分で作った教材だけが入っていると確認できるときに限り、次の手順で片付けて再取得します。取得前から存在したフォルダーには手を加えません。

## 後片付け

シートは別の場所に保存してください。最初のブロックは場所と内容の確認だけです。

```bash
cd "$HOME"
ls -ld "$HOME/fde-s11-lab"
cat "$HOME/fde-s11-lab/.exercise-owner"
ls -A "$HOME/fde-s11-lab" "$HOME/fde-s11-lab/source"
```

自分が作った演習専用の場所で、識別用の文字列が `fde-travel-lab` と表示され、残すファイルがないことを確認できた場合に限り次を実行します。用途不明のもの、シンボリックリンク、別の作業のファイルがある場合は削除しません。

```bash
lab="$HOME/fde-s11-lab"
if [[ "$PWD" == "$HOME" && -d "$lab" && ! -L "$lab" && -f "$lab/.exercise-owner" &&
      "$(<"$lab/.exercise-owner")" == fde-travel-lab ]]; then
  rm -rf -- "$lab" && test ! -e "$lab" && echo '演習フォルダーを削除しました。'
else
  echo '演習の場所を確認できないため、削除を中止しました。'
fi
unset lab EXERCISE_URL
```

「演習フォルダーを削除しました」と表示されたかを確認してください。作成したターミナルを閉じてもホーム内のファイルは残るので、片付けは先に行います。

## 第9講　次の改定を引き継ぐ

[引き継ぎシートの最後の課題](case-sheet.md) に進みます。5月の変更は机上演習です。環境を作り直す必要はありません。
