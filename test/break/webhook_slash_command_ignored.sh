#!/bin/sh
# Control для claim'а webhook-slash-command-shape: форма slash-команды
# (trigger_word) больше не распознаётся — задача из чата не заводится.
set -eu
file=src/api/webhooks_mattermost.ml
before='                        if trigger = "" then "" else "/" ^ trigger'
after='                        if trigger = "" then "" else ""'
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
