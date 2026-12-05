(** Вход через Mattermost: маршруты браузера.

    Два маршрута живут вне [/api/v1] и анонимны: в браузере ещё нет токена
    doska — токен и есть предмет входа.

    Состояние входа (одноразовое значение) лежит в cookie и возвращается
    параметром [state]: так чужой код подменить нельзя — без cookie
    подмены нет (вход по подделанной ссылке).

    Токен уходит в браузер во фрагменте адреса: фрагмент не уходит на
    сервер и не попадает в журналы. *)

let ( let* ) t f = Lwt.bind t f

let cookie_name = "doska_login_state"
let return_cookie_name = "doska_login_return"

(** Значение cookie из заголовка [Cookie]. *)
let cookie_value req name =
  match Dream.headers req "cookie" with
  | [] -> ""
  | header :: _ ->
      header
      |> String.split_on_char ';'
      |> List.filter_map (fun part ->
             let part = String.trim part in
             match String.index_opt part '=' with
             | Some i when String.sub part 0 i = name ->
                 Some (String.sub part (i + 1) (String.length part - i - 1))
             | _ -> None)
      |> List.fold_left (fun acc value -> match acc with "" -> value | _ -> acc) ""

let error status message =
  Errors.respond (Errors.make status message)

(** Начать вход: одноразовое состояние в cookie и переход на страницу
    согласия Mattermost. *)
let start req =
  match Service.Login.config_of_env () with
  | Error e -> error Errors.Internal e
  | Ok None ->
      error Errors.Not_found "вход через Mattermost не настроен: нет client_id, секрета или публичного адреса"
  | Ok (Some config) ->
      let* site_url = Service.Login.site_url ~config in
      (match site_url with
      | Error e -> error Errors.Internal ("Mattermost не назвал публичный адрес: " ^ e)
      | Ok site_url ->
          match Dream.query req "return_to" with
          | Some requested when requested <> "" ->
              if not (Service.Login.allowed_return_origin requested) then
                error Errors.Forbidden "возврат в это приложение не разрешён"
              else
                let state = Service.Secret.random_hex 16 in
                let cookie name value =
                  Printf.sprintf
                    "%s=%s; Path=/auth/mattermost; Max-Age=600; HttpOnly; SameSite=Lax; Secure"
                    name value
                in
                Dream.redirect
                  ~status:`Found
                  ~headers:
                    [
                      ("set-cookie", cookie cookie_name state);
                      ("set-cookie", cookie return_cookie_name requested);
                    ]
                  req
                  (Service.Login.authorize_url ~config ~site_url ~state)
          | _ ->
              let state = Service.Secret.random_hex 16 in
              let cookie =
                Printf.sprintf
                  "%s=%s; Path=/auth/mattermost; Max-Age=600; HttpOnly; SameSite=Lax; Secure"
                  cookie_name state
              in
              Dream.redirect ~status:`Found ~headers:[ ("set-cookie", cookie) ] req
                (Service.Login.authorize_url ~config ~site_url ~state))

(** Конец входа: код меняется на токен, токен уходит в браузер. *)
let callback req =
  match Service.Login.config_of_env () with
  | Error e -> error Errors.Internal e
  | Ok None ->
      error Errors.Not_found "вход через Mattermost не настроен: нет client_id, секрета или публичного адреса"
  | Ok (Some config) ->
      let code = match Dream.query req "code" with Some value -> value | None -> "" in
      let state = match Dream.query req "state" with Some value -> value | None -> "" in
      let expected = cookie_value req cookie_name in
      if code = "" then error Errors.Bad_request "Mattermost не вернул код"
      else if state = "" || expected = "" || not (String.equal state expected) then
        error Errors.Bad_request "состояние входа не совпало: попробуйте войти заново"
      else (
        match Db.Pool.get_current () with
        | None -> error Errors.Internal "нет соединения с базой данных"
        | Some pool -> (
            let* outcome =
              Db.Pool.with_conn pool (fun conn ->
                  let* login = Service.Login.login conn ~config ~code in
                  match login with
                  | Error failure -> Errors.respond (Errors.of_failure failure)
                  | Ok token ->
                      let return_origin = cookie_value req return_cookie_name in
                      let target =
                        if Service.Login.allowed_return_origin return_origin then
                          Service.Login.return_url_with_token ~origin:return_origin ~token
                        else
                          Service.Login.app_url_with_token
                            ~public_url:(Service.Login.doska_public_url ()) ~token
                      in
                      let clear name =
                        Printf.sprintf
                          "%s=; Path=/auth/mattermost; Max-Age=0; HttpOnly; SameSite=Lax; Secure"
                          name
                      in
                      Dream.redirect ~status:`Found
                        ~headers:
                          [
                            ("set-cookie", clear cookie_name);
                            ("set-cookie", clear return_cookie_name);
                          ]
                        req target)
            in
            match outcome with
            | Ok response -> Lwt.return response
            | Error e -> error Errors.Internal e))
