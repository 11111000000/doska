(** Вход через Mattermost: код авторизации → токен тому, кто вошёл.

    Mattermost в тесте — заглушка (test/stub_mattermost.py): настоящий
    сервер не нужен, нужен разговор по HTTP. Проверяются три вещи:

    - вход начинается переходом на страницу согласия, а состояние лежит в
      cookie (без него чужой код подменить нельзя);
    - код возвращает токен, и токен принадлежит тому, кто вошёл;
    - состояние проверяется: подделанный [state] не проходит. *)

let conn = Support.connect ()

(* Фикстуры этого теста общие с другим его прогоном: блокируемся, чтобы
   уборка одного прогона не удалила фикстуры другого. *)
let () = Support.lock conn 4713

let () =
  Support.cleanup conn ~source:"test-login" ~actor_prefix:"login-"
    ~project_prefix:"LOGIN"

(* ------------------------------------------------------- заглушка MM --- *)

(* Одна строка из канала: заглушка печатает порт и живёт дальше, поэтому
   читать до конца файла нельзя — EOF не наступит. *)
let read_line fd =
  let buffer = Buffer.create 64 in
  let chunk = Bytes.create 1 in
  let rec loop () =
    let n = Unix.read fd chunk 0 1 in
    if n = 0 then Buffer.contents buffer
    else if Char.code (Bytes.get chunk 0) = 10 then Buffer.contents buffer
    else (
      Buffer.add_char buffer (Bytes.get chunk 0);
      loop ())
  in
  loop ()

(* Заглушка Mattermost: порт она выбирает сама и печатает его в stdout. *)
(* Каталог дерева: dune запускает тест из build-каталога, поэтому заглушку
   ищем вверх по дереву, а не по относительному пути. *)
let repo_root () =
  let rec search dir depth =
    if depth > 8 then None
    else if Sys.file_exists (Filename.concat dir "test/stub_mattermost.py") then
      Some dir
    else
      let parent = Filename.dirname dir in
      if parent = dir then None else search parent (depth + 1)
  in
  match search (Sys.getcwd ()) 0 with
  | Some dir -> dir
  | None -> failwith "не найден корень дерева: заглушка test/stub_mattermost.py"

let start_stub () =
  let out_r, out_w = Unix.pipe () in
  let devnull = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
  let script = Filename.concat (repo_root ()) "test/stub_mattermost.py" in
  let argv = [| "python3"; script |] in
  (* Порядок: stdin, stdout, stderr. Порт заглушка печатает в stdout, а
     читает его родитель — читающий конец трубы остаётся открытым, иначе
     запись в трубу упадёт. *)
  let pid = Unix.create_process "python3" argv devnull out_w devnull in
  Unix.close out_w;
  Unix.close devnull;
  let port =
    read_line out_r |> String.trim
  in
  Unix.close out_r;
  at_exit (fun () -> try Unix.kill pid Sys.sigkill with _ -> ());
  port

(* ------------------------------------------------------- окружение --- *)

let () =
  let port = start_stub () in
  Unix.putenv "DOSKA_MATTERMOST_URL" ("http://127.0.0.1:" ^ port);
  Unix.putenv "DOSKA_MATTERMOST_OAUTH_CLIENT_ID" "doska-test";
  Unix.putenv "DOSKA_MATTERMOST_OAUTH_SECRET" "secret-test";
  Unix.putenv "DOSKA_PUBLIC_URL" "https://doska.test";
  Unix.putenv "DOSKA_AUTH_RETURN_ORIGINS" "https://sova.test"

(* --------------------------------------------------------- запросы --- *)

let client = Dream.test Api.Server.handler

let call ?(headers = []) target =
  let response = client (Dream.request ~method_:`GET ~target ~headers "") in
  let status = Dream.status_to_int (Dream.status response) in
  let text = Support.run (Dream.body response) in
  let header name =
    match Dream.headers response name with
    | value :: _ -> value
    | [] -> ""
  in
  (status, text, header)

(* Значение cookie [name] из заголовка Set-Cookie. *)
let cookie_of set_cookie name =
  set_cookie
  |> String.split_on_char ';'
  |> List.filter_map (fun part ->
         let part = String.trim part in
         match String.index_opt part '=' with
         | Some i when String.sub part 0 i = name ->
             Some (String.sub part (i + 1) (String.length part - i - 1))
         | _ -> None)
  |> List.fold_left (fun acc value -> match acc with "" -> value | _ -> acc) ""

(* Параметр [state] из адреса страницы согласия. *)
let state_of location =
  match String.index_opt location '?' with
  | None -> ""
  | Some i ->
      let query = String.sub location (i + 1) (String.length location - i - 1) in
      query
      |> String.split_on_char '&'
      |> List.filter_map (fun part ->
             match String.index_opt part '=' with
             | Some j when String.sub part 0 j = "state" ->
                 Some (String.sub part (j + 1) (String.length part - j - 1))
             | _ -> None)
      |> List.fold_left (fun acc value -> match acc with "" -> value | _ -> acc) ""

(* Токен из адреса возврата: «#token=dsk_…». *)
let token_of target =
  match String.index_opt target '#' with
  | None -> ""
  | Some i ->
      let fragment = String.sub target (i + 1) (String.length target - i - 1) in
      (match String.index_opt fragment '=' with
      | None -> ""
      | Some j -> String.sub fragment (j + 1) (String.length fragment - j - 1))

(* ----------------------------------------------------------- проверки --- *)

let test_start_redirects_to_consent () =
  let status, _text, header = call "/auth/mattermost" in
  Alcotest.(check int) "редирект на страницу согласия" 302 status;
  let location = header "location" in
  (* Адрес — публичный: браузер идёт к Mattermost, а не к 127.0.0.1. *)
  Alcotest.(check bool) "редирект ведёт на публичный адрес Mattermost"
    (String.starts_with ~prefix:"https://chat.example.org/oauth/authorize" location)
    true;
  Alcotest.(check bool) "внутреннего адреса в редиректе нет"
    (not (Support.has_sub location "127.0.0.1")) true;
  Alcotest.(check bool) "в адресе есть состояние" (state_of location <> "") true;
  Alcotest.(check bool) "состояние лежит в cookie"
    (cookie_of (header "set-cookie") "doska_login_state" <> "") true

let test_callback_issues_token () =
  let _status, _text, header = call "/auth/mattermost" in
  let state = state_of (header "location") in
  let cookie = cookie_of (header "set-cookie") "doska_login_state" in
  let status, _text, target_header =
    call
      ~headers:[ ("cookie", "doska_login_state=" ^ cookie) ]
      ("/auth/mattermost/callback?code=stub-code&state=" ^ state)
  in
  Alcotest.(check int) "редирект в приложение" 302 status;
  let target = target_header "location" in
  let token = token_of target in
  Alcotest.(check bool) "токен во фрагменте"
    (Support.has_sub target "#token=dsk_") true;
  Alcotest.(check bool) "токен не пуст" (String.length token > 4) true;
  (* Токен достаётся тому, кто вошёл: актёр по логину из Mattermost. *)
  let status, _text, _header =
    call ~headers:[ ("authorization", "Bearer " ^ token) ] "/api/v1/tasks/mine"
  in
  Alcotest.(check int) "токен работает" 200 status;
  match Support.run (Db.Repo_actor.by_handle conn "mmuser") with
  | Ok (Some _actor) -> Alcotest.(check bool) "актёр заведён" true true
  | Ok None -> Alcotest.(check bool) "актёр заведён" true false
  | Error e -> Alcotest.failf "актёр: %s" e

let test_start_rejects_foreign_return () =
  let status, text, _header =
    call "/auth/mattermost?return_to=https%3A%2F%2Fevil.example.org"
  in
  Alcotest.(check int) "чужой возврат отвергнут" 403 status;
  Alcotest.(check bool) "причина видна человеку"
    (Support.has_sub text "не разрешён") true

let test_callback_returns_token_to_allowed_origin () =
  let _status, _text, header =
    call "/auth/mattermost?return_to=https%3A%2F%2Fsova.test"
  in
  let state = state_of (header "location") in
  let cookie =
    "doska_login_state=" ^ cookie_of (header "set-cookie") "doska_login_state"
    ^ "; doska_login_return=https://sova.test"
  in
  let status, _text, target_header =
    call ~headers:[ ("cookie", cookie) ]
      ("/auth/mattermost/callback?code=stub-code&state=" ^ state)
  in
  Alcotest.(check int) "вход завершён" 302 status;
  let target = target_header "location" in
  Alcotest.(check bool) "токен возвращён в Sova"
    (String.starts_with ~prefix:"https://sova.test/#token=dsk_" target) true;
  Alcotest.(check bool) "токен не попал в Doska URL"
    (not (Support.has_sub target "doska.test/#token=")) true

let test_callback_rejects_foreign_state () =
  let _status, _text, header = call "/auth/mattermost" in
  let cookie = cookie_of (header "set-cookie") "doska_login_state" in
  let status, _text, _header =
    call
      ~headers:[ ("cookie", "doska_login_state=" ^ cookie) ]
      "/auth/mattermost/callback?code=stub-code&state=чужое"
  in
  Alcotest.(check int) "подделанное состояние отвергнуто" 400 status

let test_callback_rejects_bad_code () =
  let _status, _text, header = call "/auth/mattermost" in
  let state = state_of (header "location") in
  let cookie = cookie_of (header "set-cookie") "doska_login_state" in
  let status, text, _header =
    call
      ~headers:[ ("cookie", "doska_login_state=" ^ cookie) ]
      ("/auth/mattermost/callback?code=bad-code&state=" ^ state)
  in
  (* Код, который Mattermost отверг, — это отказ (401), а не поломка (500):
     человек должен увидеть «код не принят», а не «500». *)
  Alcotest.(check int) "отвергнутый код — 401" 401 status;
  Alcotest.(check bool) "в ответе есть причина"
    (Support.has_sub text "код авторизации не принят") true

let () =
  Alcotest.run "вход через Mattermost"
    [
      ( "маршруты",
        [
          Alcotest.test_case "вход начинается согласием" `Quick
            test_start_redirects_to_consent;
          Alcotest.test_case "код возвращает токен" `Quick
            test_callback_issues_token;
          Alcotest.test_case "чужой возврат не проходит" `Quick
            test_start_rejects_foreign_return;
          Alcotest.test_case "токен возвращается в Sova" `Quick
            test_callback_returns_token_to_allowed_origin;
          Alcotest.test_case "чужое состояние не проходит" `Quick
            test_callback_rejects_foreign_state;
          Alcotest.test_case "отвергнутый код — не поломка" `Quick
            test_callback_rejects_bad_code;
        ] );
    ]
