#!/bin/sh
# Проверка: назначение уведомляет исполнителя (ADR §3.8).
#
# Проверка двухслойная, и это сделано не по вкусу, а по причине:
#
#   1. Статическая часть смотрит на код назначения: в нём должна быть
#      постановка уведомления в очередь с получателем-исполнителем. Её
#      ломает отрицательный control — правка меняет именно эту строку.
#   2. Поведенческая часть запускает тест на живой базе: он проверяет то же
#      свойство по факту.
#
# Почему две части: mathc собирает копию дерева отдельно, и копия наследует
# состояние dune. Сборка в такой копии может взять прежний бинарник — и
# тогда поведенческая часть не заметит правку control'а, а claim останется
# недоказанным («inconclusive»). Статическая часть от этого не зависит.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

DOSKA_DATABASE_URL=${DOSKA_DATABASE_URL:-postgresql:///doska}
export DOSKA_DATABASE_URL

fail() {
  echo "ПРОВАЛ: $1" >&2
  exit 1
}

# 1. Статическая часть: назначение кладёт уведомление с получателем.
python3 - <<'PY' || fail "назначение не кладёт уведомление в очередь доставки"
import pathlib, sys, re

source = pathlib.Path("src/service/task.ml").read_text(encoding="utf-8")
start = source.index("let assign conn")
rest = source[start:]
end = rest.find("\nlet ", 1)
body = rest if end < 0 else rest[:end]
if "Db.Repo_notification.enqueue" not in body:
    sys.exit("в назначении нет постановки уведомления")
if "~kind:\"assigned\"" not in body:
    sys.exit("уведомление о назначении не имеет вида assigned")
if "~actor_id:(Some target.Actor.id)" not in body:
    sys.exit("получатель уведомления — не исполнитель")
PY

# 2. Поведенческая часть: тест на живой базе.
mkdir -p "$root/_build"
rm -rf "$root/_build/verify"
dune exec --root . --build-dir "$root/_build/verify" test/assignment_notification_test.exe >/dev/null \
  || fail "назначение не уведомляет исполнителя"

echo "OK (assignment-notification)"
