#!/bin/sh
# Control для claim'а web-graph-view: экран графа не рисует холст.
#
# Правка точечная: данные приходят, разметка остаётся, но D3 «не
# загрузился» — экран пишет сообщение и уходит, симуляция не стартует.
set -eu

file=frontend/apps/web/graph-view.js
before='  const d3 = window.d3;'
after='  const d3 = undefined;'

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
