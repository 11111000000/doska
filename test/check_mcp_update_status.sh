#!/bin/sh
# Проверка: update_task переводит задачу в другой статус (§6.2) — и делает
# это через сервисный слой, поэтому правила переходов и приёмка (R1) остаются
# в силе (§6.0, §4.2).
#
# Проверка двухслойная:
#   1. Статическая часть смотрит код инструмента: в схеме есть status, а
#      переход идёт через Service.Task.transition, а не правкой колонки.
#      Её ломает отрицательный control — правка меняет ровно одно место.
#   2. Поведенческая часть запускает тест на живой базе: агент переводит
#      backlog → todo → in_review, но закрыть задачу не может.
#
# Почему две части: mathc собирает копию дерева отдельно, и копия наследует
# состояние dune. Сборка в такой копии может взять прежний бинарник — и
# тогда поведенческая часть не заметит правку control'а, а claim останется
# недоказанным («inconclusive»). Статическая часть от этого не зависит.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

# 1. Статическая часть: схема отдаёт status, переход идёт через сервис.
python3 - <<'PY' || fail "update_task не переводит статус через сервисный слой"
import pathlib, sys
text = pathlib.Path('src/mcp/tools.ml').read_text(encoding='utf-8')
start = text.index('    { name = "update_task";')
end = text.index('    { name = "comment_on_task";')
block = text[start:end]
if '("status", `Assoc [ ("type", `String "string") ]);' not in block:
    sys.exit('в схеме update_task нет аргумента status')
if 'Service.Task.transition' not in block:
    sys.exit('update_task переводит статус в обход Service.Task.transition')
PY

# 2. Поведенческая часть: переход работает, правила — тоже.
dune build --root . test/mcp_test.exe

dune exec --root . test/mcp_test.exe >/dev/null \
  || fail "агент не может перевести задачу статусом, либо правила переходов не в силе"

echo "OK (mcp update_task status)"
