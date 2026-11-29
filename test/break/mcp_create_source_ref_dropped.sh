#!/bin/sh
# Control для mcp-create-idempotent: create_task теряет ключ идемпотентности.
#
# Правка меняет ровно одно место — передачу source_ref в create_input, —
# и повтор создания снова плодит дубль.
set -eu
file=src/mcp/tools.ml
before='                  source_ref = arg_string args "source_ref";'
after='                  source_ref = None;'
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
