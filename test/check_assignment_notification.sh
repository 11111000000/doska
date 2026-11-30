#!/bin/sh
# Проверка: назначение уведомляет исполнителя (ADR §3.8).
#
# Два слоя и почему:
#   1. Статический: в коде назначения есть постановка уведомления в очередь
#      с получателем-исполнителем. Её ломает отрицательный control.
#   2. Поведенческий: тот же тест на живой базе.
#
# Поведенческий слой собирается в отдельной копии исходников. Причина:
# копия дерева у mathc наследует состояние dune (артефакты и кэш дайджестов),
# из-за чего правка control'а может не попасть в собранный бинарник —
# и claim остаётся «inconclusive», хотя поведение сломано.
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
import pathlib, sys

source = pathlib.Path("src/service/task.ml").read_text(encoding="utf-8")
start = source.index("let assign conn")
rest = source[start:]
end = rest.find(chr(10) + "let ", 1)
body = rest if end < 0 else rest[:end]
if "Db.Repo_notification.enqueue" not in body:
    sys.exit("в назначении нет постановки уведомления")
if '~kind:"assigned"' not in body:
    sys.exit("уведомление о назначении не имеет вида assigned")
if "~actor_id:(Some target.Actor.id)" not in body:
    sys.exit("получатель уведомления — не исполнитель")
PY

# 2. Поведенческая часть: копия исходников с нуля (без унаследованного
#    состояния сборки), тест на живой базе.
tmp=$(mktemp -d /tmp/doska-verify-XXXX)
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT INT TERM
tar -cf - src test migrations dune dune-project doska.opam flake.nix \
  | tar -xf - -C "$tmp"

dune exec --root "$tmp" test/assignment_notification_test.exe >/dev/null \
  || fail "назначение не уведомляет исполнителя"

echo "OK (assignment-notification)"
