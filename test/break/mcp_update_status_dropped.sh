#!/bin/sh
# Control для mcp-update-status: update_task теряет аргумент status.
#
# Правка меняет ровно одно место — строку аргумента в схеме инструмента, —
# и инструмент снова не умеет переводить задачу.
set -eu
file=src/mcp/tools.ml
before='                  ("due_at", `Assoc [ ("type", `String "string") ]);
                  ("status", `Assoc [ ("type", `String "string") ]);'
after='                  ("due_at", `Assoc [ ("type", `String "string") ]);'
python3 - "$file" "$before" "$after" <<'PY'
import pathlib, sys
path, before, after = sys.argv[1:4]
p = pathlib.Path(path)
text = p.read_text(encoding="utf-8")
count = text.count(before)
if count != 1:
    sys.exit(f"правка не применилась: {before!r} встречается {count} раз, нужен 1")
p.write_text(text.replace(before, after), encoding="utf-8")
PY
