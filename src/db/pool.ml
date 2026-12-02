(** Пул соединений с PostgreSQL.

    Сервер обслуживает веб, Mattermost-бот, MCP и агентов одновременно, а
    драйвер не даёт использовать одно соединение из двух потоков
    («Invalid concurrent usage of PostgreSQL connection detected»). Одно
    соединение на процесс роняло второй из двух параллельных запросов, и
    экран «Проекты» отдавал 500. Пул выдаёт каждому запросу своё соединение
    и возвращает его в очередь после. *)

let ( let* ) t f = Lwt.bind t f

(** Сколько соединений пул держит наготове.

    Веб открывает несколько запросов сразу (дерево «проект → цели → работы»
    тянет цели и работы параллельно), вызовы MCP идут одновременно с вебом.
    Восемь соединений перекрывают этот случай с запасом и остаются намного
    ниже лимита PostgreSQL по умолчанию. *)
let default_size = 8

(** Размер пула из окружения: [DOSKA_DB_POOL_SIZE]. *)
let size_from_env () =
  match Sys.getenv_opt "DOSKA_DB_POOL_SIZE" with
  | Some raw -> (
      match int_of_string_opt (String.trim raw) with
      | Some n when n > 0 -> n
      | _ -> default_size)
  | None -> default_size

(** Пул: ресурс — соединение, ошибка — не удалось подключиться.

    Ошибка подключения у caqti — открытая строка полиномиального варианта
    ([> Caqti_error.connect]), а такую строку нельзя записать в объявлении
    типа: переменная строки осталась бы не связанной. Поэтому берём
    закрытый алиас [Caqti_error.connect] — пул к нему приводится по
    ковариантности параметра ошибки. *)
type t = (Conn.t, Caqti_error.connect) Caqti_lwt_unix.Pool.t

(** Пул соединений к базе по её адресу.

    Пул создаётся сразу, а соединения — по требованию: сервер поднимается,
    даже если база ещё не готова, и запросы падают с 500, а не весь
    процесс. *)
let create ?size ?uri () : (t, string) result =
  let size = match size with Some n -> n | None -> size_from_env () in
  let uri = match uri with Some u -> u | None -> Conn.default_uri () in
  let config = Caqti_pool_config.create ~max_size:size ~max_idle_size:size () in
  match Caqti_lwt_unix.connect_pool ~pool_config:config (Uri.of_string uri) with
  | Ok pool -> Ok pool
  | Error e -> Error (Conn.error_to_string e)

(** Взять соединение из пула, выполнить [f] и вернуть соединение в пул.

    Ошибка соединения (база недоступна) приходит строкой: это отказ
    инфраструктуры, а не ошибка предметной части, и обработчик отвечает на
    неё 500. *)
let with_conn (pool : t) (f : Conn.t -> 'a Lwt.t) : ('a, string) result Lwt.t =
  Caqti_lwt_unix.Pool.use (fun conn -> Lwt.map (fun value -> Ok value) (f conn)) pool
  |> Lwt_result.map_error Conn.error_to_string

(** То же, но [f] уже возвращает [result]: ошибка предметной части и ошибка
    соединения не смешиваются — обе попадают в один [Error], но по очереди. *)
let with_result (pool : t) (f : Conn.t -> ('a, string) result Lwt.t) :
    ('a, string) result Lwt.t =
  let* outcome = with_conn pool f in
  (match outcome with
  | Error e -> Lwt.return (Error e)
  | Ok inner -> Lwt.return inner)

(** Закрыть соединения пула. *)
let drain (pool : t) : unit Lwt.t = Caqti_lwt_unix.Pool.drain pool

(** Текущий пул процесса: обработчики берут соединение отсюда.

    Глобальное состояние — осознанный выбор: обработчик Dream получает
    только запрос, а пул у процесса один. *)
let current : t option ref = ref None

let set_current pool = current := Some pool

let get_current () = !current
