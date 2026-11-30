#!/bin/sh
# Отрицательный контроль для claim'а scopes-enforced:
# право токена перестаёт проверяться — токен «только на чтение» получает
# право писать (ADR §8).
set -eu

file=src/api/auth.ml
before='      if Service.Credential.has_scope cred required then'
after='      if Service.Credential.has_scope cred "task:read" then'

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
