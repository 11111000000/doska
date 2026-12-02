#!/bin/sh
# Отрицательный контроль для claim'а task-graph-endpoint:
# закрытые задачи перестают отсеиваться — граф рисует историю вместо
# картины работ, и рёбра к закрытым задачам возвращаются.
set -eu

file=src/db/repo_graph.ml
before="let open_clause = \"t.deleted_at IS NULL AND t.status NOT IN ('done','cancelled')\""
after='let open_clause = "t.deleted_at IS NULL"'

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
