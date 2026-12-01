#!/bin/sh
# Отрицательный контроль для claim'а projects-tree-view.
#
# Что ломает: работа перестаёт висеть под целью — дерево рассыпается на
# плоский список, и экран перестаёт показывать путь к цели.
#
# Ожидание: verifier (test/check_projects_tree.sh) падает на проверке формы.
set -eu

file=frontend/packages/core/src/logic/tree.ts
before='      for (const goal of goals) goal.children.push(node);'
after='      for (const goal of goals) void goal;'

python3 - "$file" "$before" "$after" <<'PY'
import pathlib, sys

path, before, after = sys.argv[1], sys.argv[2], sys.argv[3]
p = pathlib.Path(path)
text = p.read_text(encoding="utf-8")
count = text.count(before)
if count != 1:
    sys.exit(f"правка не применилась: {before!r} встречается {count} раз в {path}, нужен 1")
p.write_text(text.replace(before, after), encoding="utf-8")
PY
