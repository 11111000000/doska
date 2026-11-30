#!/bin/sh
# Сборка плагина Mattermost: бинарник серверной части собирается тем же Go,
# которым собран Mattermost (1.26.4 для 10.11.x) — иначе сервер его не
# примет. CGO обязателен: плагин — это .so.
set -eu

here=$(cd "$(dirname "$0")" && pwd)

# Go ищется так же, как в проверке плагина: переменная окружения, локальный
# тулчейн, PATH. Версия зафиксирована: сервер Mattermost принимает плагин,
# собранный его же Go.
required=go1.26.4
go_bin=${GO_BIN:-}
if [ -z "$go_bin" ]; then
  if [ -x "$HOME/.local/toolchains/$required/bin/go" ]; then
    go_bin="$HOME/.local/toolchains/$required/bin/go"
  elif command -v go >/dev/null 2>&1; then
    go_bin="$(command -v go)"
  else
    echo "не найден Go: ни \$GO_BIN, ни $HOME/.local/toolchains/$required/bin/go, ни go в PATH" >&2
    exit 1
  fi
fi
found=$("$go_bin" version 2>/dev/null | awk '{print $3}')
if [ "$found" != "$required" ]; then
  echo "нужен Go $required, найден ${found:-нет}" >&2
  exit 1
fi

cd "$here/server"
mkdir -p dist
CGO_ENABLED=1 "$go_bin" build -buildmode=plugin -trimpath -o dist/plugin.so .

cd "$here"
mkdir -p dist
tar -czf dist/doska-mattermost-plugin-0.1.0.tar.gz plugin.json server/dist/plugin.so
echo "собрано: dist/doska-mattermost-plugin-0.1.0.tar.gz"
