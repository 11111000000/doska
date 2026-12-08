#!/bin/sh
# Экран «Борт проекта» работает: веб собирается, экран показывает метрики,
# цели, фокус, дерево и мини-граф с рёбрами в форме D3. База не нужна.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
cd "$root"

test -f frontend/apps/web/dist/project-view.js
test -f frontend/apps/web/dist/graph-render.js
grep -q 'data-screen="project"' frontend/apps/web/dist/index.html
grep -q 'project-view.js' frontend/apps/web/dist/app.js

node test/check_web_project_view.mjs frontend/apps/web/dist

echo "project view: экран борта собирается и отдаёт D3 данные"
