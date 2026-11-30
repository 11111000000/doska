#!/bin/sh
# Проверка: мёртвая схема удалена, а вид «цель» есть.
#
# Два независимых свойства:
#   - таблицы status_rule и колонок оценок трудозатрат в схеме нет: они
#     ничего не читали, а держали на себе внимание читателя;
#   - вид задачи «цель» есть: без него цели не выразить.
#
# База берётся из DOSKA_DATABASE_URL; скрипт создаёт временную базу на том
# же сервере, проверяет на ней и удаляет её — рабочая база не страдает.

set -eu

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

server=${DOSKA_DATABASE_URL%/*}
admin="$server/postgres"
db="doska_dead_$$"

cleanup() {
  dropdb --if-exists --maintenance-db="$admin" "$db" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

createdb --maintenance-db="$admin" "$db"
url="$server/$db"

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

dune build --root . src/bin/doska.exe
dune exec --root . src/bin/doska.exe -- migrate --db-url "$url" --migrations-dir migrations \
  >/dev/null || fail "миграции не применились"

tables=$(psql "$url" -tAc \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' \
   AND table_name='status_rule'")
[ "$tables" = "0" ] || fail "таблица status_rule снова в схеме"

columns=$(psql "$url" -tAc \
  "SELECT count(*) FROM information_schema.columns WHERE table_schema='public' \
   AND table_name='task' AND column_name IN ('estimate_minutes','spent_minutes')")
[ "$columns" = "0" ] || fail "колонки оценок трудозатрат снова в схеме"

kinds=$(psql "$url" -tAc \
  "SELECT count(*) FROM pg_enum e JOIN pg_type t ON t.oid = e.enumtypid \
   WHERE e.enumlabel = 'initiative'")
[ "$kinds" = "1" ] || fail "вида задачи «цель» нет в перечислении"

echo "OK (dead-schema)"
