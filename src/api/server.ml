(** HTTP-интерфейс трекера.

    Служебные маршруты ([/], [/version], [/healthz]) и REST API задач
    ([/api/v1], §6.1 архитектуры). *)

(** Связка промиссов: явный [Lwt.bind], как во всём проекте. *)
let ( let* ) t f = Lwt.bind t f

(** Тело ответа — JSON-строка: Dream принимает тело строкой, сериализацию
    делаем сами через Yojson. *)
let respond ?(status = `OK) (json : Yojson.Safe.t) =
  Dream.json ~status (Yojson.Safe.to_string json)

let error_json message =
  `Assoc [ ("status", `String "error"); ("error", `String message) ]

let healthz _req =
  match Db.Pool.get_current () with
  | None ->
      respond ~status:`Internal_Server_Error
        (error_json "нет соединения с базой данных")
  | Some pool ->
      (* [ping] — промисс, который разрешается в [result]: сначала ждём базу,
         потом отвечаем. *)
      let* outcome = Db.Pool.with_result pool Db.Conn.ping in
      (match outcome with
      | Ok true -> respond (`Assoc [ ("status", `String "ok") ])
      | Ok false ->
          respond ~status:`Internal_Server_Error (error_json "база не отвечает")
      | Error e -> respond ~status:`Internal_Server_Error (error_json e))

let version _req =
  respond
    (`Assoc
      [
        ("service", `String Version.name);
        ("version", `String Version.version);
        (* Включён ли вход через Mattermost: веб показывает кнопку входа,
           только если сервер его умеет. Настройка — это наличие клиента и
           публичного адреса; ни секрет, ни адрес наружу не уходят. *)
        ( "mattermost_login",
          `Bool
            (match Service.Login.config_of_env () with Ok (Some _) -> true | _ -> false) );
      ])

(** Актор обязателен для всех маршрутов [/api/v1]: сервер должен знать, чьё
    это действие, иначе правила приёмки не к кому привязать.

    Здесь проверяется только наличие заголовка; существование актора и его
    права проверяет обработчик ([Auth.actor_of]) — так заголовок не подменяет
    проверку личности.

    Идентификация этапа 1 — заголовок [X-Doska-Actor] (см. [Auth]); это не
    аутентификация, её заменит этап 2. *)
(* Дешёвая проверка перед обработчиком: запрос к [/api/v1] обязан предъявить
   опознавательный заголовок, иначе правила приёмки не к кому привязать.

   Подлинность токена и права проверяет обработчик ([Auth.actor_of]) — так
   дешёвая проверка не подменяет настоящую. Основной путь —
   [Authorization: Bearer], запасной — [X-Doska-Actor] до конца перехода
   (см. [Auth]). *)
let require_actor (handler : Dream.handler) : Dream.handler =
 fun req ->
  match Dream.headers req Auth.authorization_header with
  | _token :: _ -> handler req
  | [] -> (
      match Dream.headers req Auth.legacy_header with
      | [] ->
          Errors.respond
            (Errors.make Errors.Unauthorized
               "нет токена: пришлите Authorization: Bearer dsk_… (или X-Doska-Actor до конца перехода)")
      | _handle :: _ -> handler req)

let api_routes =
  [
    (* Сводка — ресурс про трекер целиком, а не про задачу, поэтому она не
       вложена в [/tasks]. *)
    Dream.get "/overview" Overview.overview;
    (* Цели: прогресс к цели — доля закрытых работ (связи implements). *)
    Dream.get "/goals" Goals.list;
    (* Граф работ: узлы и рёбра одним ответом — веб не собирает граф
       по задачам запрос за запросом. *)
    Dream.get "/graph" Graph.list;
    Dream.get "/tasks" Tasks.list;
    Dream.post "/tasks" Tasks.create;
    (* Статический сегмент раньше параметризованного: [Dream] проверяет
       маршруты по порядку, и "/tasks/:ref" иначе перехватил бы "mine". *)
    Dream.get "/tasks/mine" Tasks.mine;
    Dream.get "/tasks/:ref" Tasks.get;
    Dream.patch "/tasks/:ref" Tasks.patch;
    Dream.post "/tasks/:ref/transition" Tasks.transition;
    Dream.post "/tasks/:ref/claim" Tasks.claim;
    Dream.post "/tasks/:ref/release" Tasks.release;
    (* Связи и родитель — отдельные сущности со своими идентификаторами, поэтому
       у них нет [version] задачи. *)
    Dream.post "/tasks/:ref/links" Tasks.link;
    Dream.delete "/tasks/:ref/links/:link_id" Tasks.unlink;
    Dream.post "/tasks/:ref/parent" Tasks.set_parent;
    Dream.post "/tasks/:ref/assign" Tasks.assign;
    Dream.post "/tasks/:ref/comment" Tasks.comment;
    Dream.post "/tasks/:ref/evidence" Tasks.evidence;
    Dream.get "/activity" Tasks.activity;
    Dream.get "/actors" Tasks.actors;
    Dream.get "/projects" Projects.list;
    Dream.post "/projects" Projects.create;
    Dream.post "/actors/resolve" Actors.resolve;
    Dream.get "/credentials" Credentials.list;
    Dream.post "/credentials" Credentials.issue;
    Dream.delete "/credentials/:id" Credentials.revoke;
  ]

(** Веб-интерфейс раздаётся статикой из каталога сборки приложения
    (D4-R: нативные ES-модули без сборщика). Переменной нет — веба нет,
    REST продолжает работать. *)
let static_routes =
  match Sys.getenv_opt "DOSKA_STATIC_DIR" with
  | Some dir when dir <> "" ->
      [ Dream.get "/app/**" (Dream.static dir) ]
  | _ -> []

let routes =
  static_routes
  @ [
    (* Вебхук Mattermost аутентифицируется собственным токеном MM, а не
       заголовком актора, поэтому живёт вне [/api/v1]. MCP — bearer-токен
       агента внутри обработчика, тоже вне [/api/v1]. *)
    Dream.post "/hooks/mattermost" Webhooks_mattermost.handle;
    Dream.post "/mcp" Mcp.Server.handler;
    (* Вход через Mattermost — тоже вне [/api/v1]: в браузере ещё нет
       токена doska, токен и есть предмет входа. *)
    Dream.get "/auth/mattermost" Auth_mattermost.start;
    Dream.get "/auth/mattermost/callback" Auth_mattermost.callback;
    Dream.get "/" version;
    Dream.get "/version" version;
    Dream.get "/healthz" healthz;
    (* [/api/v1/healthz] — вне области с актором: проверка живости сервера
       не должна требовать заголовка. *)
    Dream.get "/api/v1/healthz" healthz;
    Dream.scope "/api/v1" [ require_actor ] api_routes;
  ]

let handler = Dream.router routes

let serve ~port =
  (* Явный IPv4-адрес: Caddy реверсит на 127.0.0.1, а [localhost] на этом
     хосте резолвится в IPv6 [::1], и IPv4-подключения отклонялись бы. *)
  Printf.printf "doska %s: слушаю 127.0.0.1:%d\n"
    Version.version port;
  Dream.run ~interface:"127.0.0.1" ~port handler
