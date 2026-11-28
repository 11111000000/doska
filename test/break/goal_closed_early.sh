#!/bin/sh
# Отрицательный контроль для claim'а goal-closed-after-works:
# цель закрывается, пока её работы открыты, — читатель прогресса видит
# «достигнутую» цель при незакрытом пути (ADR §4.2).
set -eu

file=src/domain/rules.ml
before='      if ctx.task_kind <> Task.Initiative then Ok ()'
after='      if true then Ok ()'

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
