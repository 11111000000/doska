#!/bin/sh
# Отрицательный контроль для claim'а dead-schema-removed:
# мёртвая таблица правил возвращается в схему — читателю снова кажется, что
# машина состояний настраивается в базе (ADR §3.9).
set -eu

file=migrations/009_status_rule.sql

python3 - "$file" <<'PY'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
if path.exists():
    sys.exit("файл уже есть: правка не применилась")
path.write_text(
    "-- Возвращённая мёртвая таблица: правила переходов живут в коде.\n"
    "CREATE TABLE IF NOT EXISTS status_rule (\n"
    "    kind        text NOT NULL DEFAULT 'task',\n"
    "    from_status text NOT NULL,\n"
    "    to_status   text NOT NULL,\n"
    "    PRIMARY KEY (kind, from_status, to_status)\n"
    ");\n",
    encoding="utf-8",
)
PY
