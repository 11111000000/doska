#!/bin/sh
# Control для claim'а web-board-view: экран доски не рисуется.
#
# Правка точечная: список задач приходит, но оболочка не отдаёт его
# экрану — доска не появляется. Ровно тот отказ, который ловит claim.
set -eu

file=frontend/apps/web/app.js
before='  state.tasks = result.value.items;
  // Задачи возвращаются вызывающему: экран рисует доску только когда
  // данные пришли. Молчаливый возврат без задач оставлял оболочку на
  // прежнем экране — переключение на доску ничего не меняло.
  return state.tasks;'
after='  state.tasks = result.value.items;'

python3 - "$file" "$before" "$after" <<'PY'
import pathlib, sys

path, before, after = sys.argv[1:4]
p = pathlib.Path(path)
text = p.read_text(encoding="utf-8")
count = text.count(before)
if count != 1:
    sys.exit(f"правка не применилась: {before!r} встречается {count} раз, нужен 1")
p.write_text(text.replace(before, after), encoding="utf-8")
PY
