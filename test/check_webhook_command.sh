#!/bin/sh
# Проверка: команда /task разбирается позиционно — проект и исполнитель не
# меняются местами (ADR §7.1).
#
# Статический слой: разбор позиций в коде (его ломает отрицательный control).
# Поведенческий слой: тот же тест на живой базе, в отдельной копии исходников
# (причина — в комментарии к check_assignment_notification.sh).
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

# 2. Поведенческая часть: копия исходников с нуля.
tmp=$(mktemp -d /tmp/doska-verify-XXXX)
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT INT TERM
tar -cf - src test migrations dune dune-project doska.opam flake.nix \
  | tar -xf - -C "$tmp"

dune exec --root "$tmp" test/webhook_command_test.exe >/dev/null \
  || fail "поля команды разбираются неверно"

echo "OK (webhook-command)"
