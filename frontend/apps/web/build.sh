#!/bin/sh
# Сборка веб-приложения копированием: ядро уже собрано tsc (D4-R),
# бандлер не нужен — нативные ES-модули остаются собой. D3 вендорится
# файлом: единственная runtime-зависимость веба (ADR §6.4).
set -eu
cd "$(dirname "$0")"
cd ../../packages/core
npx tsc
cd ../../apps/web
python3 - <<'PY'
import shutil
shutil.rmtree('dist', ignore_errors=True)
PY
mkdir -p dist/core dist/vendor
cp index.html app.js tasks-view.js card-view.js board-view.js overview-view.js goals-view.js projects-view.js graph-view.js graph-render.js project-view.js dist/
cp -r ../../packages/core/dist/src dist/core/src
cp ../../node_modules/d3/dist/d3.min.js dist/vendor/d3.min.js

# zod — вторая runtime-зависимость ядра. Браузер не умеет разрешать
# bare-импорты («zod»): без import map модуль ядра не грузится вовсе, и
# страница остаётся на «загрузка…». Поэтому библиотека вендорится рядом
# с D3, а index.html объявляет её через import map.
rm -rf dist/vendor/zod
mkdir -p dist/vendor/zod
cp ../../node_modules/zod/index.js dist/vendor/zod/
for part in v3 v4 v4-mini; do
  cp -r "../../node_modules/zod/$part" "dist/vendor/zod/$part"
done

echo "frontend/apps/web/dist готов"
