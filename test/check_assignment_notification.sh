#!/bin/sh
# Проверка: назначение уведомляет исполнителя.
#
# Проверка идёт скриптом, а не прямой командой: у mathc копия дерева
# собирается отдельно, и программа, которой ещё нет в копии, не запускается.
# Скрипт запускает ту же проверку и отдаёт её код возврата.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

dune build --root . test/assignment_notification_test.exe

dune exec --root . test/assignment_notification_test.exe >/dev/null \
  || fail "назначение не уведомляет исполнителя"

echo "OK (assignment-notification)"
