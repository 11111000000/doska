#!/bin/sh
# Отрицательный контроль для claim'а api-parallel-requests.
#
# Что ломает: пул перестаёт выдавать соединение на каждый запрос — первый
# коннект запоминается и дальше используется всеми запросами, как до
# появления пула.
#
# Ожидание: verifier (test/check_api_parallel.sh) падает на залпе
# параллельных запросов: драйвер отвергает одновременное использование
# одного соединения, и часть запросов отвечает 500.
set -eu

file=src/db/pool.ml

python3 - "$file" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

before = '''let with_conn (pool : t) (f : Conn.t -> 'a Lwt.t) : ('a, string) result Lwt.t =
  Caqti_lwt_unix.Pool.use (fun conn -> Lwt.map (fun value -> Ok value) (f conn)) pool
  |> Lwt_result.map_error Conn.error_to_string'''

after = '''let single : Conn.t option ref = ref None

let with_conn (pool : t) (f : Conn.t -> 'a Lwt.t) : ('a, string) result Lwt.t =
  match !single with
  | Some conn -> Lwt.map (fun value -> Ok value) (f conn)
  | None ->
      Caqti_lwt_unix.Pool.use
        (fun conn ->
           single := Some conn;
           Lwt.map (fun value -> Ok value) (f conn))
        pool
      |> Lwt_result.map_error Conn.error_to_string'''

count = text.count(before)
if count != 1:
    sys.exit(f"правка не применилась: with_conn встречается {count} раз в {path}, нужен 1")
path.write_text(text.replace(before, after), encoding="utf-8")
PY
