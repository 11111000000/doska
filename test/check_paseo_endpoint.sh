#!/bin/sh
# Адрес API для панели doska: плагин берёт его из файла ~/.doska/url,
# если он не задан в настройках. Проверяется тестом плагина (node --test)
# и строгой сборкой типов. База не нужна.
set -eu

cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1 || npm install --no-audit --no-fund > /dev/null 2>&1
cd plugins/paseo
npx tsc
node --test "dist/test/*.test.js" > /dev/null
echo "paseo endpoint: чтение адреса из файла проверено"
