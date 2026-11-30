#!/bin/sh
# Установка плагина doska в Mattermost.
#
# Токен администратора — только из окружения (MM_ADMIN_TOKEN) либо логин
# (MM_ADMIN_USER + MM_ADMIN_PASSWORD). Секрет в аргументах не передаётся и
# в лог не печатается.
#
# Использование: sh install.sh [URL_MATTERMOST]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
base=${1:-${MM_URL:-http://127.0.0.1:8065}}
id=com.doska.tracker
bundle=$here/dist/doska-mattermost-plugin-0.1.0.tar.gz

if [ ! -f "$bundle" ]; then
  echo "собери плагин: sh build.sh" >&2
  exit 2
fi

token=${MM_ADMIN_TOKEN:-}
if [ -z "$token" ] && [ -n "${MM_ADMIN_USER:-}" ] && [ -n "${MM_ADMIN_PASSWORD:-}" ]; then
  token=$(curl -sS -i -X POST "$base/api/v4/users/login" \
    -H 'Content-Type: application/json' \
    -d "{\"login_id\":\"$MM_ADMIN_USER\",\"password\":\"$MM_ADMIN_PASSWORD\"}" \
    | tr -d '\r' | sed -n 's/^[Tt]oken: //p' | head -1)
fi
if [ -z "$token" ]; then
  echo "нужен MM_ADMIN_TOKEN или MM_ADMIN_USER+MM_ADMIN_PASSWORD" >&2
  exit 2
fi

echo "загружаю $bundle"
# Новый плагин — POST /api/v4/plugins; обновление уже установленного —
# PUT /api/v4/plugins/<id>. Пробуем создать, при отказе — обновить.
upload() {
  method=$1
  url=$2
  curl -sS -o /tmp/mm-plugin-upload.json -w '%{http_code}' \
    -X "$method" "$url" \
    -H "Authorization: Bearer $token" \
    -F "plugin=@$bundle" -F "force=true"
}
code=$(upload POST "$base/api/v4/plugins")
if [ "$code" != "200" ] && [ "$code" != "201" ]; then
  code=$(upload PUT "$base/api/v4/plugins/$id")
fi
if [ "$code" != "200" ] && [ "$code" != "201" ]; then
  echo "загрузка не прошла: HTTP $code" >&2
  head -c 400 /tmp/mm-plugin-upload.json >&2
  echo >&2
  exit 1
fi

code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$base/api/v4/plugins/$id/enable" \
  -H "Authorization: Bearer $token")
if [ "$code" != "200" ]; then
  echo "включение не прошло: HTTP $code" >&2
  exit 1
fi

state=$(curl -sS "$base/api/v4/plugins/$id" -H "Authorization: Bearer $token" \
  | sed -n 's/.*"state":"\([a-z]*\)".*/\1/p')
echo "плагин $id: state=$state"
[ "$state" = "active" ] || exit 1
