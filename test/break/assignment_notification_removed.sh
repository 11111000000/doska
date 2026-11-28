#!/bin/sh
# Отрицательный контроль для claim'а assignment-notifies:
# назначение больше не уведомляет исполнителя — трекер остаётся дневником,
# а не средством координации (ADR §3.8).
set -eu

file=src/service/task.ml
before='~actor_id:(Some target.Actor.id) ~kind:"assigned"'
after='~actor_id:(Some target.Actor.id) ~kind:"assignment"'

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
