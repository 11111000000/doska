#!/bin/sh
# Проверка: команда /task разбирается позиционно — проект и исполнитель не
# меняются местами (ADR §7.1).
#
# Проверка двухслойная: статическая часть смотрит на разбор позиций (её
# ломает отрицательный control), поведенческая — запускает тест на живой
# базе. Причина двух частей та же, что и в check_assignment_notification.sh:
# копия дерева у mathc наследует состояние сборки dune, и бинарник в ней может
# остаться прежним.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

# 1. Статическая часть: проект — первая позиция, исполнитель — вторая.
python3 - <<'PY' || fail "проект и исполнитель разбираются не по позициям"
import pathlib, sys

source = pathlib.Path("src/api/webhooks_mattermost.ml").read_text(encoding="utf-8")
if "let project = at 1 in" not in source:
    sys.exit("проект берётся не с первой позиции")
if "let assignee = at 2 in" not in source:
    sys.exit("исполнитель берётся не со второй позиции")
PY

# 2. Поведенческая часть: тест на живой базе.
mkdir -p "$root/_build"
rm -rf "$root/_build/verify"
dune exec --root . --build-dir "$root/_build/verify" test/webhook_command_test.exe >/dev/null \
  || fail "поля команды разбираются неверно"

echo "OK (webhook-command)"
