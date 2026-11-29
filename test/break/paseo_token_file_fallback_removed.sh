#!/bin/sh
# Control для claim'а paseo-token-file-fallback: чтение токена из файла
# отключено — панель требует ручной вставки токена в настройках.
set -eu
file=frontend/plugins/paseo/server/token.ts
before='    return fs.readFileSync(path.join(home, ".doska", "token"), "utf8").trim();'
after='    return "";'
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
