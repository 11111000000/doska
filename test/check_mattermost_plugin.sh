#!/bin/sh
# Плагин Mattermost: разбор команды /task проверяется тестом Go, а бандл
# (plugin.json + server/dist/plugin.so) собирается тем же Go, которым собран
# Mattermost. База не нужна. Работает из корня репозитория.
set -eu

go_bin=${GO_BIN:-$HOME/.local/toolchains/go1.26.4/bin/go}
[ -x "$go_bin" ] || { echo "нет Go: $go_bin" >&2; exit 2; }

cd frontend/plugins/mattermost/server
CGO_ENABLED=0 "$go_bin" test ./... > /dev/null
cd ..
sh build.sh > /dev/null
test -f dist/doska-mattermost-plugin-0.1.0.tar.gz
echo "mattermost plugin: тесты и сборка бандла зелёные"
