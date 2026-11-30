#!/bin/sh
# Control для claim'а mattermost-login: состояние входа перестало проверяться.
#
# Правка точечная: сверка state с cookie убрана, и вход по подделанной
# ссылке проходит — чужой код выдаёт токен тому, кто его прислал.
set -eu

file=src/api/auth_mattermost.ml
before='      else if state = "" || expected = "" || not (String.equal state expected) then'
after='      else if state = "" || expected = "" || false then'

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
