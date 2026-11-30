#!/bin/sh
# Control для claim'а web-overview-view: графики обзора не рисуются.
#
# Правка точечная: узел отдаётся D3 как есть, без превращения в выделение —
# рисование падает с «svg.selectAll is not a function».
set -eu

file=frontend/apps/web/overview-view.js
before='  const svg = d3.select(svgNode);'
after='  const svg = svgNode;'

python3 - "$file" "$before" "$after" <<'PY'
import pathlib, sys

path, before, after = sys.argv[1:4]
p = pathlib.Path(path)
text = p.read_text(encoding="utf-8")
count = text.count(before)
if count != 2:
    sys.exit(f"правка не применилась: {before!r} встречается {count} раз, нужно 2")
p.write_text(text.replace(before, after), encoding="utf-8")
PY
