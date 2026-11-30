#!/bin/sh
# Сборка плагина Mattermost: бинарник серверной части собирается тем же Go,
# которым собран Mattermost (1.26.4 для 10.11.x) — иначе сервер его не
# примет. CGO обязателен: плагин — это .so.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
go_bin=${GO_BIN:-$HOME/.local/toolchains/go1.26.4/bin/go}

if [ ! -x "$go_bin" ]; then
  echo "не найден Go ($go_bin): поставьте 1.26.4 или задайте GO_BIN" >&2
  exit 1
fi

cd "$here/server"
mkdir -p dist
CGO_ENABLED=1 "$go_bin" build -buildmode=plugin -trimpath -o dist/plugin.so .

cd "$here"
mkdir -p dist
tar -czf dist/doska-mattermost-plugin-0.1.0.tar.gz plugin.json server/dist/plugin.so
echo "собрано: dist/doska-mattermost-plugin-0.1.0.tar.gz"
