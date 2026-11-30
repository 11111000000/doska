#!/bin/sh
# Проверка: право токена проверяется на границе.
#
# Два независимых свойства, каждое своим интерфейсом:
#   - REST: токен с правом «task:read» читает, но не пишет (403);
#   - MCP: тот же токен не вызывает инструмент, меняющий трекер.
#
# Право хранится у учётки агента, поэтому проверка идёт по токену, а не по
# роли: одно и то же лицо может иметь разные токены.

set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

dune build --root . test/api_test.exe test/mcp_test.exe

dune exec --root . test/api_test.exe >/dev/null || fail "право токена не проверяется в REST"
dune exec --root . test/mcp_test.exe >/dev/null || fail "право токена не проверяется в MCP"

echo "OK (scopes)"
