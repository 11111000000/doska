#!/bin/sh
# Плагин Mattermost: разбор команды /task проверяется тестом Go, а бандл
# (plugin.json + server/dist/plugin.so) собирается тем же Go, которым собран
# Mattermost. База не нужна. Работает из корня репозитория.
set -eu

# Go ищется в трёх местах: переменная окружения, локальный тулчейн и PATH.
# Путь не зашит: проверка обязана работать там, где её запускают (CI,
# чужая машина). Версия — тоже: плагин собирается тем же Go, что и
# Mattermost, иначе сервер его не примет.
required=go1.26.4
go_bin=${GO_BIN:-}
if [ -z "$go_bin" ]; then
  if [ -x "$HOME/.local/toolchains/$required/bin/go" ]; then
    go_bin="$HOME/.local/toolchains/$required/bin/go"
  elif command -v go >/dev/null 2>&1; then
    go_bin="$(command -v go)"
  else
    echo "нет Go: ни \$GO_BIN, ни $HOME/.local/toolchains/$required/bin/go, ни go в PATH" >&2
    exit 2
  fi
fi
found=$("$go_bin" version 2>/dev/null | awk '{print $3}')
[ "$found" = "$required" ] || {
  echo "нужен Go $required, найден ${found:-нет}" >&2
  exit 2
}
export GO_BIN="$go_bin"

cd frontend/plugins/mattermost/server
CGO_ENABLED=0 "$go_bin" test ./... > /dev/null
cd ..
sh build.sh > /dev/null
test -f dist/doska-mattermost-plugin-0.1.0.tar.gz
echo "mattermost plugin: тесты и сборка бандла зелёные"
