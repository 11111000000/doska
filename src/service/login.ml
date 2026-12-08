(** Вход человека через Mattermost.

    Поток — код авторизации (RFC 6749): браузер уходит на страницу согласия
    Mattermost, тот возвращает код, doska меняет код на токен и узнаёт
    человека. Дальше работает трекер: кто вошёл — актёр, и ему выпускается
    токен как любому другому пользователю.

    Ключ актёра — пара (mattermost, id пользователя), та же, что у импорта
    (§5.3): человек, которого в трекере ещё нет, заводится по данным
    Mattermost — теми же правилами, что и при импорте.

    Секрет клиента лежит в окружении. В URL он не попадает, а в списке
    процессов — тем более: тело обмена уходит дочернему curl через stdin. *)

open Domain

let ( let* ) t f = Lwt.bind t f

type config = {
  (* Адрес Mattermost для вызовов сервера: обмен кода и профиль
     человека. Внутри хоста это локальный адрес. *)
  base_url : string;
  client_id : string;
  client_secret : string;
  redirect_uri : string;
}

(* ------------------------------------------------------- кодирование --- *)

let unreserved c =
  match c with
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' | '_' | '~' -> true
  | _ -> false

(** Percent-кодирование (RFC 3986): только незарезервированные символы
    остаются как есть, остальное — «%XX» в верхнем регистре. *)
let percent_encode s =
  let out = Buffer.create (String.length s * 3) in
  String.iter
    (fun c ->
      if unreserved c then Buffer.add_char out c
      else Buffer.add_string out (Printf.sprintf "%%%02X" (Char.code c)))
    s;
  Buffer.contents out

let form_of fields =
  fields
  |> List.map (fun (name, value) -> percent_encode name ^ "=" ^ percent_encode value)
  |> String.concat "&"

(* ---------------------------------------------------------- протокол --- *)

(** Адрес Mattermost по умолчанию — локальный. *)
let base_url_of = function
  | "" -> "http://127.0.0.1:8065"
  | base -> String.trim base

(** Публичный адрес Mattermost: как этот сервер называют снаружи.

    Спрашиваем у него самого ([SiteURL]): так адрес всегда совпадает с тем,
    куда ходят люди, и не зависит от того, как Mattermost спрятан за
    прокси. Внутренний адрес ([base_url]) браузеру недоступен — редирект на
    него увел бы человека в 127.0.0.1. *)
let site_url ~config : (string, string) result Lwt.t =
  let url = config.base_url ^ "/api/v4/config/client?format=old" in
  match Mattermost.run_plain ~url with
  | Error e -> Lwt_result.lift (Error e)
  | Ok body -> (
      match Yojson.Safe.from_string body with
      | json -> (
          match Db.Row.string_ json "SiteURL" ~default:"" with
          | "" -> Lwt_result.lift (Error "Mattermost не назвал свой публичный адрес")
          | value -> Lwt_result.lift (Ok value))
      | exception Yojson.Json_error e ->
          Lwt_result.lift (Error ("ответ Mattermost не разобран: " ^ e)))

(** Страница согласия Mattermost. [state] — одноразовое значение, его
    браузер приносит обратно; сервер сверяет его с cookie. *)
let authorize_url ~config ~site_url ~state =
  Printf.sprintf "%s/oauth/authorize?%s" site_url
    (form_of
       [
         ("response_type", "code");
         ("client_id", config.client_id);
         ("redirect_uri", config.redirect_uri);
         ("scope", "openid profile email");
         ("state", state);
       ])

(** Почему обмен не вышел: с Mattermost не договорились (сеть, ответ не тот)
    или код не принят. Разница важна: первое — «у нас сломалось», второе —
    «человек пришёл не с тем». *)
type exchange_error =
  | Transport of string
  | Rejected of string

(** Обмен кода на токен и профиль человека. *)
let exchange_code ~config ~code : (Mattermost.user, exchange_error) result Lwt.t =
  let url = config.base_url ^ "/oauth/access_token" in
  let body =
    form_of
      [
        ("grant_type", "authorization_code");
        ("client_id", config.client_id);
        ("client_secret", config.client_secret);
        ("code", code);
        ("redirect_uri", config.redirect_uri);
      ]
  in
  match Mattermost.post_form ~url ~body with
  | Error e -> Lwt_result.lift (Error (Transport e))
  | Ok response -> (
      match Yojson.Safe.from_string response with
      | json -> (
          match Db.Row.string_ json "access_token" ~default:"" with
          | "" ->
              (* Mattermost отверг код: это не поломка, а отказ. Различаем
                 его и «до Mattermost не дотянулись» — у первого код 401,
                 у второго 500. *)
              let described = Db.Row.string_ json "error_description" ~default:"" in
              let coded = Db.Row.string_ json "error" ~default:"" in
              if described <> "" then
                Lwt_result.lift (Error (Rejected described))
              else if coded <> "" then
                Lwt_result.lift (Error (Rejected coded))
              else
                Lwt_result.lift
                  (Error (Transport "Mattermost не вернул токен доступа"))
          | access_token ->
              let* profile =
                Mattermost.me ~base_url:config.base_url ~access_token
              in
              (match profile with
              | Error e -> Lwt_result.lift (Error (Transport e))
              | Ok user -> Lwt_result.lift (Ok user)))
      | exception Yojson.Json_error e ->
          Lwt_result.lift
            (Error (Transport ("ответ Mattermost не разобран: " ^ e))))

(* ------------------------------------------------------------- актёр --- *)

(** Актёр трекера для человека из Mattermost.

    Есть — берём его. Нет — заводим по данным Mattermost: теми же
    правилами, что и при импорте (логин, полное имя, имя без фамилии,
    человек или агент — по должности и служебному адресу). Слитая
    личность ищется по алиасу с ключом источника: вторая учётка того же
    человека не должна заводить дубль. *)
let actor_of_user conn (user : Mattermost.user) : (Actor.t, Failure.t) result Lwt.t =
  let namespace = Import_actors.namespace in
  let* found =
    Import_actors.actor_of_source conn ~namespace ~source_ref:user.Mattermost.id
  in
  match found with
  | Error e -> Lwt_result.lift (Error (Failure.Storage { message = e }))
  | Ok (Some actor) -> Lwt_result.lift (Ok actor)
  | Ok None ->
      let* imported = Import_actors.import_user conn ~namespace user in
      (match imported with
      | Error e -> Lwt_result.lift (Error (Failure.Storage { message = e }))
      | Ok _ ->
          let* again =
            Import_actors.actor_of_source conn ~namespace
              ~source_ref:user.Mattermost.id
          in
          (match again with
          | Error e -> Lwt_result.lift (Error (Failure.Storage { message = e }))
          | Ok (Some actor) -> Lwt_result.lift (Ok actor)
          | Ok None ->
              Lwt_result.lift
                (Error (Failure.Storage { message = "актёр заведён, но не найден" }))))

(* -------------------------------------------------------------- вход --- *)

(** Вход по коду: человек → актёр → токен.

    Токен бессрочный (решение владельца): Mattermost — единственный
    источник правды о том, кто вошёл, а срок жизни решает владелец. *)
let login conn ~config ~code : (string, Failure.t) result Lwt.t =
  let* exchanged = exchange_code ~config ~code in
  match exchanged with
  | Error (Transport message) ->
      Lwt_result.lift (Error (Failure.Storage { message }))
  | Error (Rejected message) ->
      Lwt_result.lift (Error (Failure.Unauthorized { message }))
  | Ok user ->
      let* actor_outcome = actor_of_user conn user in
      (match actor_outcome with
      | Error failure -> Lwt_result.lift (Error failure)
      | Ok actor ->
          let* issued =
            Credential.issue conn ~actor_id:actor.Actor.id
              ~title:("вход через Mattermost: " ^ user.Mattermost.username)
              ~created_by_id:actor.Actor.id ()
          in
          (match issued with
          | Error failure -> Lwt_result.lift (Error failure)
          | Ok (_credential, token) -> Lwt_result.lift (Ok token)))

(* --------------------------------------------------------- окружение --- *)

let env name = match Sys.getenv_opt name with Some v -> String.trim v | None -> ""

(** Публичный адрес doska: он же — адрес приложения и адрес возврата. *)
let doska_public_url () = env "DOSKA_PUBLIC_URL"

(** Секрет клиента.

    Estate держит секреты файлами в [/etc/secrets], а не значениями в
    окружении (ADR §8): в Nix попадает только путь. Прямая переменная
    оставлена для локальных запусков и тестов. *)
let secret_client () =
  match env "DOSKA_MATTERMOST_OAUTH_SECRET_FILE" with
  | "" -> env "DOSKA_MATTERMOST_OAUTH_SECRET"
  | path -> (
      match open_in path with
      | exception Sys_error _ -> ""
      | channel ->
          let content = really_input_string channel (in_channel_length channel) in
          close_in channel;
          String.trim content)

(** Настройка входа из окружения.

    Пустая настройка — это «вход не включён», а не поломка: маршрут отвечает
    понятным сообщением, а не падает. *)
let config_of_env () : (config option, string) result =
  let base_url = base_url_of (env "DOSKA_MATTERMOST_URL") in
  let client_id = env "DOSKA_MATTERMOST_OAUTH_CLIENT_ID" in
  let client_secret = secret_client () in
  let doska_public_url = doska_public_url () in
  if client_id = "" || client_secret = "" || doska_public_url = "" then Ok None
  else
    Ok
      (Some
        {
          base_url;
          client_id;
          client_secret;
          redirect_uri = doska_public_url ^ "/auth/mattermost/callback";
        })

(** Куда возвращать браузер после входа: в приложение с токеном во
    фрагменте. Фрагмент не уходит на сервер и не попадает в журналы. *)
let app_url_with_token ~public_url ~token =
  public_url ^ "/app/index.html#token=" ^ percent_encode token

(** Разрешённые внешние приложения, которым вход может вернуть токен.

    Значение — происхождение целиком, без пути и query. Это закрытый
    список: подставить произвольный адрес и получить чужой токен нельзя. *)
let allowed_return_origins () =
  env "DOSKA_AUTH_RETURN_ORIGINS"
  |> String.split_on_char ','
  |> List.map String.trim
  |> List.filter (fun origin -> origin <> "")

let allowed_return_origin value =
  let origin = String.trim value in
  origin <> "" && List.mem origin (allowed_return_origins ())

let return_url_with_token ~origin ~token =
  origin ^ "/#token=" ^ percent_encode token
