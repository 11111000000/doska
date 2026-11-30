#!/bin/sh
# Control для claim'а mattermost-plugin-commands: разбор команды сломан —
# проект из аргументов больше не попадает в задачу.
set -eu
file=frontend/plugins/mattermost/server/main.go
before='			payload["project"] = project'
after='			payload["project"] = "wrong"'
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
