#!/bin/sh
# Токен панели doska: плагин умеет взять его из файла ~/.doska/token,
# если токен не задан в настройках плагина. Проверяется тестом ядра
# плагина (node --test) и строгой сборкой типов.
# База не нужна. Работает из корня репозитория.
set -eu

cd frontend
# npm ci сносит node_modules и падает на гонке с параллельной установкой:
# при сбое берём install — lockfile при этом не меняется.
npm ci --no-audit --no-fund > /dev/null 2>&1 || npm install --no-audit --no-fund > /dev/null 2>&1
cd plugins/paseo
npx tsc
node --test "dist/test/*.test.js" > /dev/null
echo "paseo token: чтение из файла проверено"
