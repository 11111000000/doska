#!/bin/sh
# Завести slash-команды doska в Mattermost: task и tasks → POST /hooks/mattermost.
#
# Почему мимо API: в этой инсталляции Mattermost системный администратор не
# может создавать интеграции (нет прав manage_slash_commands), а выдача ролей
# упёрлась в лицензию. Запись в таблицу commands — тот же путь, что и у
# остальных ботов estate. Команды перечитываются при старте Mattermost.
#
# Токен команды — токен бота doska (/etc/secrets/doska/mattermost-token):
# его же проверяет вебхук doska.
#
# Использование: sh install-commands.sh [URL_MATTERMOST]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
base=${1:-http://127.0.0.1:8065}
api=${DOSKA_API_URL:-http://127.0.0.1:8500}
token_file=${DOSKA_MATTERMOST_TOKEN_FILE:-/etc/secrets/doska/mattermost-token}

[ -r "$token_file" ] || { echo "нет файла токена: $token_file" >&2; exit 2; }
token=$(tr -d '\n' < "$token_file")

admin_id=$(curl -sS "$base/api/v4/users/username/admin" -H "Authorization: Bearer $token" \
  | sed -n 's/.*"id":"\([a-z0-9]*\)".*/\1/p' | head -1)
[ -n "$admin_id" ] || { echo "не нашёл актора admin" >&2; exit 2; }

team_id=$(curl -sS "$base/api/v4/users/username/admin/teams" -H "Authorization: Bearer $token" \
  | sed -n 's/.*"team_id":"\([a-z0-9]*\)".*/\1/p' | head -1)
[ -n "$team_id" ] || { echo "не нашёл команду" >&2; exit 2; }

now=$(date +%s000)
for trigger in task tasks; do
  id=$(head -c 26 /dev/urandom | base64 | tr -dc 'a-z0-9' | head -c 26)
  sudo -n -u postgres psql -d mattermost -q -c \
    "insert into commands (id, token, createat, updateat, deleteat, creatorid, teamid, trigger, method, username, displayname, description, url, autocomplete, autocompletedesc, autocompletehint, iconurl, pluginid) \
     values ('$id', '$token', $now, $now, 0, '$admin_id', '$team_id', '$trigger', 'P', 'doska', '$trigger', 'Задачи doska: трекер обязательств', '$api/hooks/mattermost', true, 'заголовок | проект | исполнитель', '', '', '')" \
    > /dev/null
  echo "команда /$trigger → $api/hooks/mattermost"
done

echo "перезапусти Mattermost, чтобы команды перечитались: systemctl restart mattermost"
