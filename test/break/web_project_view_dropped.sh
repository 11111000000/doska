#!/bin/sh
# Control для claim'а web-project-view: борт не рисует мини-граф.
#
# Правка точечная: разметка и данные остаются, но вызов D3
# отключается — сайдбар пустеет, verifier падает на проверке холста.
set -eu

file=frontend/apps/web/project-view.js
before='  drawForceGraph(d3, root.querySelector("#project-graph"), {'
after='  if (false) drawForceGraph(d3, root.querySelector("#project-graph"), {'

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
