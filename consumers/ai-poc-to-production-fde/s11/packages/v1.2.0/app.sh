#!/usr/bin/env bash
set -euo pipefail
read_value() {
  local file="$1" wanted="$2" key value
  while IFS='=' read -r key value; do
    value="${value%$'\r'}"
    if [[ "$key" == "$wanted" ]]; then printf '%s' "$value"; return 0; fi
  done < "$file"
  return 1
}
if [[ $# -ne 3 || ( "$1" != 'ask' && "$1" != 'check' ) ]]; then
  echo '使い方: ./release.sh <ask|check> <verification|production> YYYY-MM-DD' >&2; exit 2
fi
ACTION="$1"; ENV_KEY="$2"; DATE="$3"
case "$ENV_KEY" in verification|production) ;; *) echo '環境名を確認してください。' >&2; exit 2 ;; esac
if [[ ! "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || [[ "$(date -d "$DATE" +%F 2>/dev/null)" != "$DATE" ]]; then
  echo '実在する宿泊日を YYYY-MM-DD で指定してください。' >&2
  exit 2
fi
BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_DIR="$BASE_DIR/environments/$ENV_KEY"
ENV_NAME='検証'; [[ "$ENV_KEY" == production ]] && ENV_NAME='模擬本番'
STATE='UNKNOWN'
[[ ! -f "$ENV_DIR/service.state" ]] || STATE="$(<"$ENV_DIR/service.state")"
if [[ "$ACTION" == ask && "$STATE" != RUNNING ]]; then echo "提供停止中: $ENV_NAME"; exit 3; fi
if [[ "$ACTION" == check ]]; then echo '内部確認（利用者への提供なし）'; fi
APP_VERSION="$(read_value "$ENV_DIR/release.env" APP_VERSION)"
CONTENT_ID="$(read_value "$ENV_DIR/release.env" CONTENT_ID)"
APP_SHA256="$(read_value "$ENV_DIR/release.env" APP_SHA256)"
POLICY_FILE="$(read_value "$ENV_DIR/environment.env" POLICY_FILE)"
if [[ "$APP_VERSION:$CONTENT_ID" != "v1.2.0:answer-with-evidence-02" ]]; then
  echo 'アプリと配布内容の記録が一致しません。' >&2
  exit 4
fi
case "$POLICY_FILE" in policies/current.txt|policies/archive-2026-03.txt) ;; *) echo '検索先の設定が許可値と一致しません。' >&2; exit 4 ;; esac
if [[ ! "$APP_SHA256" =~ ^[0-9a-f]{64}$ ]] || [[ "$(sha256sum "${BASH_SOURCE[0]}" | cut -d ' ' -f 1)" != "$APP_SHA256" ]]; then echo 'アプリ内容のSHA-256が配布記録と一致しません。' >&2; exit 4; fi
POLICY="$BASE_DIR/$POLICY_FILE"
if [[ ! -f "$POLICY" ]]; then echo "検索先がありません: $POLICY_FILE"; exit 4; fi
LIMIT=''; EFFECTIVE=''
while IFS='|' read -r effective limit; do
  effective="${effective%$'\r'}"; limit="${limit%$'\r'}"
  [[ -z "$effective" || "$effective" == \#* ]] && continue
  if [[ "$effective" > "$DATE" ]]; then break; fi
  EFFECTIVE="$effective"; LIMIT="$limit"
done < "$POLICY"
if [[ -z "$LIMIT" || ! "$LIMIT" =~ ^[0-9]+$ ]]; then echo "宿泊日に適用できる規程がありません: $DATE"; exit 4; fi
printf '環境: %s\nアプリのバージョン: %s\n内容ID: %s\n宿泊日: %s\n検索先: %s\n適用開始日: %s\n1泊の上限: %s円\n' \
    "$ENV_NAME" "$APP_VERSION" "$CONTENT_ID" "$DATE" "$POLICY_FILE" "$EFFECTIVE" "$LIMIT"
