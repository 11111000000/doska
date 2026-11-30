#!/bin/sh
# Экран доски рисуется: оболочка переключает экраны и показывает колонки
# по статусам, а не остаётся на прежнем экране (ADR §6.4, «Доска проекта»).
#
# Проверка собирает веб сам (как её запускают в CI) и прогоняет поведение
# оболочки с подменёнными DOM и API: контракт — «экран нарисован».
set -eu

root=$(pwd)
cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
node "$root/test/check_web_board_view.mjs" dist
