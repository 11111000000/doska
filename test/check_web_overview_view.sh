#!/bin/sh
# Экран обзора рисует графики: D3 получает выделение, а не DOM-узел
# (ADR §6.4, «Обзор»). Проверка собирает веб и прогоняет экран с подменённой
# библиотекой: контракт — «график нарисован».
set -eu

root=$(pwd)
cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
node "$root/test/check_web_overview_view.mjs" dist
