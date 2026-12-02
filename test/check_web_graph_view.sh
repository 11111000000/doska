#!/bin/sh
# Экран «Граф» работает: веб собирается, экран отдаёт D3 холст, узлы и
# рёбра, легенду видов и предупреждение об усечении. База не нужна.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
cd "$root"

test -f frontend/apps/web/dist/graph-view.js
grep -q 'data-screen="graph"' frontend/apps/web/dist/index.html
grep -q 'graph-view.js' frontend/apps/web/dist/app.js

node test/check_web_graph_view.mjs frontend/apps/web/dist

echo "graph view: экран «Граф» на месте и отдаёт D3 данные"
