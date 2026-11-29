#!/bin/sh
# Отрицательный контроль для claim'а goals-progress:
# закрытые работы перестают считаться — прогресс цели всегда нулевой, и
# «достижение цели» не вычислимо (ADR §6.1).
set -eu

file=src/service/goal.ml
before='let done_count = count_of counted ~status:Status.Done in'
after='let done_count = 0 in'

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
