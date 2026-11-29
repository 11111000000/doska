#!/bin/sh
# Проверка: создание через MCP идемпотентно по source_ref (§3.3: пара
# (source, source_ref) — уникальный ключ источника; §8: дедуп по этой паре).
#
# Повтор create_task с тем же ключом возвращает ту же задачу, а не заводит
# дубль: иначе агент, повторивший вызов после сбоя сети, плодит задачи.
#
# Проверка двухслойная: статическая часть смотрит, что ключ доходит до
# сервисного слоя, поведенческая — что повтор возвращает ту же задачу.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

# 1. Статическая часть: ключ есть в схеме и доходит до create_input.
python3 - <<'PY' || fail "create_task не передаёт source_ref в сервисный слой"
import pathlib, sys
text = pathlib.Path('src/mcp/tools.ml').read_text(encoding='utf-8')
start = text.index('    { name = "create_task";')
end = text.index('    { name = "claim_task";')
block = text[start:end]
if '("source_ref", `Assoc [ ("type", `String "string") ]);' not in block:
    sys.exit('в схеме create_task нет аргумента source_ref')
if 'source_ref = arg_string args "source_ref";' not in block:
    sys.exit('source_ref не доходит до create_input — повтор создаст дубль')
PY

# 2. Поведенческая часть: повтор с тем же ключом — та же задача.
dune build --root . test/mcp_test.exe

dune exec --root . test/mcp_test.exe >/dev/null \
  || fail "повтор create_task с тем же source_ref не вернул ту же задачу"

echo "OK (mcp create idempotent)"
