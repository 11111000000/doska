#!/bin/sh
# Проверка дерева проектов: веб собирается, ядро строит дерево, экран
# показывает проект → цели → работы и фильтры.
#
# Проверка поведения, а не наличия файлов: падать должна форма дерева.
# База не нужна.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
cd "$root"

test -f frontend/apps/web/dist/projects-view.js
grep -q 'data-screen="projects"' frontend/apps/web/dist/index.html
grep -q 'projects-view.js' frontend/apps/web/dist/app.js

node test/check_projects_tree.mjs

echo "projects tree: дерево «проект → цели → работы» и фильтры на месте"
