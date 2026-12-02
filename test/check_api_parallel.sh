#!/bin/sh
# Проверка: сервер обслуживает параллельные запросы.
#
# Веб-экран «Проекты» тянет цели и работы одновременными запросами, MCP
# зовут несколько агентов сразу. Одно соединение на процесс означало, что
# второй из двух параллельных запросов отвечает 500, — пул обязан выдавать
# каждому запросу своё соединение.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

dune build --root . test/api_parallel_test.exe

dune exec --root . test/api_parallel_test.exe >/dev/null \
  || fail "параллельные запросы падают: пул не выдаёт каждому запросу своё соединение"

echo "OK (api parallel)"
