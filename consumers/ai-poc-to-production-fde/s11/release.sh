#!/usr/bin/env bash
set -euo pipefail
BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
read_value() {
  local file="$1" wanted="$2" key value
  while IFS='=' read -r key value; do
    value="${value%$'\r'}"
    if [[ "$key" == "$wanted" ]]; then printf '%s' "$value"; return 0; fi
  done < "$file"
  return 1
}
usage() {
  echo '使い方: ./release.sh <plan|apply|status|ask|check|stop|start> <verification|production> [v1.1.0|v1.2.0|YYYY-MM-DD]' >&2
  exit 2
}
[[ $# -ge 2 && $# -le 3 ]] || usage
ACTION="$1"; ENV_KEY="$2"
case "$ENV_KEY" in verification|production) ;; *) usage ;; esac
ENV_DIR="$BASE_DIR/environments/$ENV_KEY"
[[ -f "$ENV_DIR/environment.env" ]] || { echo '環境の設定記録がありません。' >&2; exit 2; }
ENV_NAME='検証'; [[ "$ENV_KEY" == production ]] && ENV_NAME='模擬本番'
POLICY_FILE="$(read_value "$ENV_DIR/environment.env" POLICY_FILE)"
case "$POLICY_FILE" in policies/current.txt|policies/archive-2026-03.txt) ;; *) echo '検索先が許可値と一致しません。' >&2; exit 4 ;; esac
case "$ACTION" in
  plan|apply)
    [[ $# -eq 3 ]] || usage
    VERSION="$3"
    case "$VERSION" in v1.1.0|v1.2.0) ;; *) usage ;; esac
    PACKAGE="$BASE_DIR/packages/$VERSION"
    APP_VERSION="$(read_value "$PACKAGE/release.env" APP_VERSION)"
    CONTENT_ID="$(read_value "$PACKAGE/release.env" CONTENT_ID)"
    APP_SHA256="$(read_value "$PACKAGE/release.env" APP_SHA256)"
    if [[ "$APP_VERSION" != "$VERSION" || ! "$APP_SHA256" =~ ^[0-9a-f]{64}$ ]] || [[ "$(sha256sum "$PACKAGE/app.sh" | cut -d ' ' -f 1)" != "$APP_SHA256" ]]; then
      echo "バージョンと配布内容の記録が一致しません: $VERSION" >&2; exit 4
    fi
    case "$VERSION:$CONTENT_ID" in
      v1.1.0:answer-format-01|v1.2.0:answer-with-evidence-02) ;;
      *) echo '承認した内容IDではありません。' >&2; exit 4 ;;
    esac
    printf '環境: %s\n候補バージョン: %s\n内容ID: %s\nアプリのSHA-256: %s\n環境別の検索先: %s\n' \
      "$ENV_NAME" "$APP_VERSION" "$CONTENT_ID" "$APP_SHA256" "$POLICY_FILE"
    if [[ "$ACTION" == plan ]]; then
      echo '模擬計画のみ。このコマンドは実環境へ反映しません。'
      if [[ "$ENV_KEY" == production && "$POLICY_FILE" != policies/current.txt ]]; then
        echo '確認事項: 承認済みの規程ファイルと検索先が一致するまで、実環境へ反映しないでください。'
      fi
      exit 0
    fi
    cp -- "$PACKAGE/app.sh" "$ENV_DIR/app.sh"
    cp -- "$PACKAGE/release.env" "$ENV_DIR/release.env"
    if [[ ! -f "$ENV_DIR/service.state" ]]; then printf 'RUNNING\n' > "$ENV_DIR/service.state"; fi
    echo '模擬反映完了（演習専用フォルダー内のファイルのみ）。'
    ;;
  status)
    [[ $# -eq 2 ]] || usage
    if [[ -f "$ENV_DIR/release.env" ]]; then
      APP_VERSION="$(read_value "$ENV_DIR/release.env" APP_VERSION)"
      CONTENT_ID="$(read_value "$ENV_DIR/release.env" CONTENT_ID)"
      STATE='UNKNOWN'; [[ ! -f "$ENV_DIR/service.state" ]] || STATE="$(<"$ENV_DIR/service.state")"
      printf '環境: %s\nバージョン: %s\n内容ID: %s\n検索先: %s\n提供状態: %s\n' \
        "$ENV_NAME" "$APP_VERSION" "$CONTENT_ID" "$POLICY_FILE" "$STATE"
    else
      echo "未反映: $ENV_NAME"
    fi
    ;;
  ask|check)
    [[ $# -eq 3 ]] || usage
    [[ -f "$ENV_DIR/app.sh" ]] || { echo '先に模擬反映してください。' >&2; exit 2; }
    exec bash "$ENV_DIR/app.sh" "$ACTION" "$ENV_KEY" "$3"
    ;;
  stop|start)
    [[ $# -eq 2 && -f "$ENV_DIR/release.env" ]] || usage
    if [[ "$ACTION" == stop ]]; then
      printf 'STOPPED\n' > "$ENV_DIR/service.state"; echo "提供停止: $ENV_NAME"
    else
      # 再開の操作は責任者の判断後に行う。機械的に確認できる前提が欠けたら拒否する。
      if [[ "$POLICY_FILE" != policies/current.txt ]] ||
         [[ "$(read_value "$ENV_DIR/release.env" APP_VERSION)" != v1.2.0 ]]; then
        echo '再開を保留します。検索先と承認済みバージョンを確認してください。' >&2
        exit 4
      fi
      for pair in 2026-03-31:10000 2026-04-01:15000; do
        reply="$(bash "$ENV_DIR/app.sh" check "$ENV_KEY" "${pair%:*}")" || exit 4
        if ! grep -Fqx "1泊の上限: ${pair#*:}円" <<< "$reply"; then
          echo "再開を保留します。宿泊日 ${pair%:*} の規程を確認してください。" >&2
          exit 4
        fi
      done
      printf 'RUNNING\n' > "$ENV_DIR/service.state"
      echo "提供再開: $ENV_NAME"
    fi
    ;;
  *) usage ;;
esac
