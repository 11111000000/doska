#!/bin/sh
# Отрицательный контроль для claim'а identity-merge-source-alias.
#
# Что ломает: поиск ключа источника в алиасе при импорте. Правка ищет
# слитую личность в несуществующем пространстве имён, поэтому импорт
# второй учётки того же человека заводит нового актора — дубль.
#
# Ожидание: verifier (test/identity_db_test.exe) после этой правки падает.
set -eu

file=src/service/import_actors.ml
before='        Db.Repo_actor_alias.actor_id_by_source_ref conn ~namespace
          ~source_ref:user.Mattermost.id'
after='        Db.Repo_actor_alias.actor_id_by_source_ref conn
          ~namespace:"idn-чужое-пространство"
          ~source_ref:user.Mattermost.id'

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
