(** Точка входа: [doska serve | migrate | health | version].

    Все команды возвращают [(unit, string) result]: успех — [Ok ()],
    ошибка — [Error "текст"]. Их оценивает [Cmd.eval_result], который сам
    печатает ошибку и возвращает код выхода. *)

open Cmdliner

(** Связка для result-промисов: ошибка пробрасывается как есть, успешное
    значение разбирается в ветке. *)
let ( let* ) t f = Lwt.bind t f

let db_uri =
  let doc =
    "URI базы данных PostgreSQL. Значение по умолчанию берётся из переменной \
     окружения DOSKA_DATABASE_URL; явный --db-url перекрывает её."
  in
  Arg.(
    value & opt string (Db.Conn.default_uri ()) & info [ "db-url" ] ~docv:"URI" ~doc)

let migrations_dir =
  let doc = "Каталог с файлами миграций." in
  Arg.(value & opt string "migrations" & info [ "migrations-dir" ] ~docv:"DIR" ~doc)

let port =
  let doc = "Порт HTTP-сервера." in
  Arg.(value & opt int 8500 & info [ "port" ] ~docv:"PORT" ~doc)

let source =
  let doc = "Источник импорта: mattermost | teamboard." in
  Arg.(value & opt string "mattermost" & info [ "source" ] ~docv:"SOURCE" ~doc)

(** Каталог данных Teamboard: переменная окружения или путь по умолчанию.
    Путь в коде — соглашение, а не секрет: файлы читаются, а не пишутся. *)
let teamboard_dir () =
  match Sys.getenv_opt "DOSKA_TEAMB0ARD_DIR" with
  | Some dir when String.trim dir <> "" -> String.trim dir
  | _ -> "/home/az/Projects/Teamboard/data/board"

let registry_path =
  let doc = "Файл реестра проектов Teamboard (registry.json)." in
  Arg.(
    value
    & opt string (Filename.concat (teamboard_dir ()) "registry.json")
    & info [ "registry" ] ~docv:"FILE" ~doc)

let annotations_path =
  let doc = "Файл суждений по карточкам Teamboard (annotations.json)." in
  Arg.(
    value
    & opt string (Filename.concat (teamboard_dir ()) "annotations.json")
    & info [ "annotations" ] ~docv:"FILE" ~doc)

let epics_path =
  let doc = "Файл инициатив Teamboard (epics.json)." in
  Arg.(
    value
    & opt string (Filename.concat (teamboard_dir ()) "epics.json")
    & info [ "epics" ] ~docv:"FILE" ~doc)

(** Адрес Mattermost: сервер Mattermost на этой машине слушает 8065.

    Значение приходит из окружения: адрес развёртывания — не то, что
    должно быть зашито в программу. *)
let mattermost_url () : string =
  match Sys.getenv_opt "DOSKA_MATTERMOST_URL" with
  | Some url when String.trim url <> "" -> String.trim url
  | _ -> "http://127.0.0.1:8065"

(** Токен Mattermost.

    Секрет живёт только в окружении: в коде его быть не должно, и печатать
    его нельзя даже в ошибке. *)
let mattermost_token () : (string, string) result =
  match Sys.getenv_opt "DOSKA_MATTERMOST_TOKEN" with
  | Some token when String.trim token <> "" -> Ok (String.trim token)
  | _ -> Error "нет токена Mattermost: задайте DOSKA_MATTERMOST_TOKEN"

(** Подключение, выполнение действия и закрытие соединения.

    [Lwt.bind] здесь явный: встроенный в stdlib [>>=] работает с обычными
    значениями, а не с промиссами. *)
let with_db uri f =
  Lwt_main.run
    (Lwt.bind (Db.Conn.connect ~uri ()) (fun outcome ->
         match outcome with
         | Error e -> Lwt.return (Error e)
         | Ok conn -> f conn))

let run_migrate uri dir : (unit, string) result =
  match with_db uri (fun conn -> Db.Migrate.run conn ~dir) with
  | Ok applied ->
      if applied = [] then print_endline "миграции: нечего применять"
      else List.iter (fun name -> Printf.printf "применено: %s\n" name) applied;
      Ok ()
  | Error e -> Error (Printf.sprintf "ошибка миграции: %s" e)

let run_health uri : (unit, string) result =
  match with_db uri (fun conn -> Db.Conn.ping conn) with
  | Ok true ->
      print_endline "ok";
      Ok ()
  | Ok false -> Error "база не отвечает"
  | Error e -> Error (Printf.sprintf "ошибка: %s" e)

(** Запуск сервера: пул соединений и HTTP-сервер.

    Пул создаётся до старта и проверяется запросом: сервер без базы
    подниматься не должен — иначе юнит считался бы живым и не поднялся
    заново после падения базы. *)
let run_serve uri port : (unit, string) result =
  match Db.Pool.create ~uri:uri () with
  | Error e -> Error (Printf.sprintf "ошибка подключения: %s" e)
  | Ok pool -> (
      let ping =
        Lwt_main.run (Db.Pool.with_result pool Db.Conn.ping)
      in
      match ping with
      | Error e -> Error (Printf.sprintf "ошибка подключения: %s" e)
      | Ok false -> Error "ошибка подключения: база не отвечает"
      | Ok true ->
          Db.Pool.set_current pool;
          Api.Server.serve ~port;
          Ok ())

let run_version () : (unit, string) result =
  Printf.printf "%s %s\n" Version.name Version.version;
  Ok ()

(** Импорт из внешнего источника.

    Импорт идемпотентен: ключ актёра — пара (source, source_ref), поэтому
    повторный запуск обновляет те же строки, а не создаёт новые (§10.2). *)
let run_import uri source ~registry ~annotations ~epics : (unit, string) result =
  match source with
  | "teamboard" -> (
      let outcome =
        with_db uri (fun conn ->
            let* report =
              Service.Import_teamboard.import_all conn ~registry ~annotations ~epics
            in
            match report with
            | Error failure ->
                Lwt_result.lift (Error (Service.Failure.to_string failure))
            | Ok report ->
                Printf.printf
                  "teamboard: проектов %d, задач %d (создано %d, обновлено %d); \
                   связей %d; заглушек %d\n"
                  report.Service.Import_teamboard.projects report.tasks
                  report.created report.updated report.links
                  report.Service.Import_teamboard.placeholders;
                (match report.Service.Import_teamboard.unresolved_owners with
                | [] -> ()
                | owners ->
                    Printf.printf "неразрешённые владельцы: %s\n"
                      (String.concat ", " owners));
                Lwt_result.lift (Ok ()))
      in
      (match outcome with
      | Ok () -> Ok ()
      | Error e -> Error (Printf.sprintf "ошибка импорта: %s" e)))
  | "mattermost" -> (
      match mattermost_token () with
      | Error e -> Error e
      | Ok token ->
          let outcome =
            with_db uri (fun conn ->
                let* users =
                  Service.Mattermost.list_users ~base_url:(mattermost_url ()) ~token
                in
                match users with
                | Error e -> Lwt_result.lift (Error e)
                | Ok users ->
                    let* report =
                      Service.Import_actors.import_users conn
                        ~namespace:Service.Import_actors.namespace users
                    in
                    match report with
                    | Error e -> Lwt_result.lift (Error e)
                    | Ok report ->
                        Printf.printf
                          "mattermost: пользователей %d (людей %d, агентов %d); \
                           создано %d, обновлено %d; алиасов %d\n"
                          report.Service.Import_actors.total report.humans report.agents
                          report.created report.updated report.aliases;
                        Lwt_result.lift (Ok ()))
          in
          (match outcome with
          | Ok () -> Ok ()
          | Error e -> Error (Printf.sprintf "ошибка импорта: %s" e)))
  | other -> Error ("неизвестный источник импорта: " ^ other)

(** MCP over stdio: агент без HTTP говорит JSON-RPC через stdin/stdout.
    Токен агента — DOSKA_MCP_TOKEN, секрет только из окружения. *)
let run_mcp_stdio () : (unit, string) result =
  Mcp.Server.run_stdio ();
  Ok ()

let cmd_mcp =
  Cmd.v
    (Cmd.info "mcp" ~doc:"MCP-сервер через stdio (токен: DOSKA_MCP_TOKEN).")
    Term.(const run_mcp_stdio $ const ())

(** Файл токена по умолчанию: ~/.doska/token.

    Путь зависит от HOME, а не от текущего каталога: файл лежит в
    домашнем каталоге пользователя, который запустил трекер. *)
let default_token_path () =
  let home =
    match Sys.getenv_opt "HOME" with Some home when home <> "" -> home | _ -> "/root"
  in
  Filename.concat (Filename.concat home ".doska") "token"

(** Выдача токена локальным поверхностям (веб-панель, плагин Paseo).

    Токен кладётся в файл с правами 0600 и на stdout не печатается:
    секрет живёт в файле, а не в истории команд и не в чате. Право выдачи —
    администраторское ([DOSKA_ADMIN_HANDLES]): токен от имени агента
    выпускает тот, кто и так может закрывать его задачи. *)
let run_token_create uri actor out : (unit, string) result =
  let outcome =
    with_db uri (fun conn ->
        let* found = Db.Repo_actor.by_handle conn actor in
        match found with
        | Error e -> Lwt_result.lift (Error e)
        | Ok None -> Lwt_result.lift (Error ("актор не найден: " ^ actor))
        | Ok Some a ->
            if not (Identity.Admin.is_admin a) then
              Lwt_result.lift (Error "выдача токена — только администратору")
            else
              let* issued =
                Service.Credential.issue conn ~actor_id:a.Domain.Actor.id
                  ~title:("локальная панель: " ^ actor)
                  ~created_by_id:a.Domain.Actor.id ()
              in
              match issued with
              | Error failure ->
                  Lwt_result.lift (Error (Service.Failure.to_string failure))
              | Ok (_cred, token) ->
                  let dir = Filename.dirname out in
                  (try Unix.mkdir dir 0o700 with
                  | Unix.Unix_error (Unix.EEXIST, _, _) -> ());
                  let fd =
                    Unix.openfile out
                      [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC ]
                      0o600
                  in
                  (try
                     let bytes = Bytes.of_string token in
                     let length = Bytes.length bytes in
                     let written = ref 0 in
                     while !written < length do
                       let chunk =
                         Unix.write fd bytes !written (length - !written)
                       in
                       written := !written + chunk
                     done;
                     Unix.fsync fd;
                     Unix.close fd;
                     Lwt_result.lift (Ok ())
                   with error ->
                     Unix.close fd;
                     Lwt_result.lift (Error (Printexc.to_string error))))
  in
  match outcome with
  | Ok () ->
      Printf.printf "токен записан: %s (0600)\n" out;
      Ok ()
  | Error e -> Error e

let cmd_token_create =
  let actor =
    Arg.(
      required
      & opt (some string) None
      & info [ "actor" ] ~docv:"HANDLE"
          ~doc:"Логин актора-администратора, которому выдаётся токен")
  in
  let out =
    Arg.(
      value
      & opt string (default_token_path ())
      & info [ "out" ] ~docv:"PATH" ~doc:"Файл, куда пишется токен (права 0600)")
  in
  Cmd.v
    (Cmd.info "create" ~doc:"Выдать токен и записать его в файл.")
    Term.(const run_token_create $ db_uri $ actor $ out)

let cmd_token =
  Cmd.group
    (Cmd.info "token" ~doc:"Токены локальных поверхностей (панель, плагин).")
    [ cmd_token_create ]

let cmd_migrate =
  Cmd.v
    (Cmd.info "migrate" ~doc:"Применить миграции к базе данных.")
    Term.(const run_migrate $ db_uri $ migrations_dir)

let cmd_health =
  Cmd.v
    (Cmd.info "health" ~doc:"Проверить связь с базой данных.")
    Term.(const run_health $ db_uri)

let cmd_serve =
  Cmd.v
    (Cmd.info "serve" ~doc:"Запустить HTTP-сервер трекера.")
    Term.(const run_serve $ db_uri $ port)

(** Раздать очередь уведомлений: отдельный проход доставки.

    Назначение кладёт уведомление в очередь, но отправка — отдельный шаг:
    павший Mattermost не должен ломать назначение. Без этого прохода
    исполнитель о новой задаче не узнает. *)
let run_notify uri : (unit, string) result =
  match
    with_db uri (fun conn ->
        let* outcome = Service.Mattermost.deliver_notifications conn in
        match outcome with
        | Error e -> Lwt_result.lift (Error e)
        | Ok (sent, failed) ->
            Printf.printf "уведомлений: доставлено %d, не доставлено %d\n" sent failed;
            Lwt_result.lift (Ok ()))
  with
  | Ok () -> Ok ()
  | Error e -> Error (Printf.sprintf "ошибка доставки: %s" e)

let cmd_notify =
  Cmd.v
    (Cmd.info "notify" ~doc:"Раздать очередь уведомлений (DM в Mattermost).")
    Term.(const run_notify $ db_uri)

let cmd_version =
  Cmd.v
    (Cmd.info "version" ~doc:"Показать версию трекера.")
    (* Пустой терм нужен, чтобы результат команды совпадал с результатом
       остальных: в cmdliner тип команды — это тип её терма. *)
    Term.(const run_version $ Term.const ())

(* Обёртка безымянными аргументами: cmdliner соединяет термы только с
   позиционными параметрами, а у run_import часть — помеченная. *)
let run_import_cmd db_url src registry annotations epics =
  run_import db_url src ~registry ~annotations ~epics

let cmd_import =
  Cmd.v
    (Cmd.info "import" ~doc:"Импортировать данные из внешнего источника.")
    Term.(
      const run_import_cmd $ db_uri $ source $ registry_path $ annotations_path
      $ epics_path)

let () =
  let info =
    Cmd.info "doska" ~version:Version.version
      ~doc:"Трекер обязательств для людей и агентов."
  in
  exit
    (Cmd.eval_result
       (Cmd.group info [ cmd_migrate; cmd_health; cmd_serve; cmd_version; cmd_import; cmd_notify; cmd_mcp; cmd_token ]))
