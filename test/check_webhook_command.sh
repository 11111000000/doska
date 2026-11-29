#!/bin/sh
# Проверка: команда /task разбирается позиционно — проект и исполнитель не
# меняются местами (ADR §7.1).
#
# Проверка идёт скриптом по той же причине, что и остальные: mathc собирает
# копию дерева отдельно, и программа, которой ещё нет в копии, не запускается.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

dune build --root . test/webhook_command_test.exe

dune exec --root . test/webhook_command_test.exe >/dev/null \
  || fail "поля команды разбираются неверно"

echo "OK (webhook-command)"
