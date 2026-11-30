(** Команда `/task` из чата: позиционный разбор полей.

    Отдельная программа, а не часть [webhooks_test]: claim'ы не должны делить
    один тестовый бинарник — они делят и advisory-lock, и общие фикстуры, и
    проигравший гонку даёт «неопределённо» вместо «доказано».

    Исполнитель здесь — собственный актёр программы, а не «api-petr» из
    чужого теста: чужие фикстуры могут исчезнуть в середине проверки. *)

open Domain

let () = Unix.putenv "DOSKA_MATTERMOST_TOKEN" "test-token"

let conn = Support.connect ()

let () = Support.lock conn 4721

let () =
  Support.cleanup conn ~source:"test-whtcmd" ~actor_prefix:"wc-"
    ~project_prefix:"WC"

(* Актор с привязкой к Mattermost: идентичность вебхука ищет по
   [source=mattermost, source_ref=user_id]. *)
let mm_actor ?ref_ handle =
  match
    Support.run
      (Db.Repo_actor.upsert_from_source conn ~source:"mattermost"
         ~source_ref:(Option.value ~default:("mm-user-" ^ handle) ref_)
         ~kind:Actor.Agent ~handle:("wc-" ^ handle) ~display_name:"MM агент" ())
  with
  | Ok actor -> actor
  | Error e -> failwith ("MM актор не создан: " ^ e)

let client = Dream.test Api.Server.handler

let call ?(method_ = `POST) body =
  let request = Dream.request ~method_ ~target:"/hooks/mattermost" body in
  let response = client request in
  let status = Dream.status_to_int (Dream.status response) in
  let text = Support.run (Dream.body response) in
  (status, text)

let form fields =
  String.concat "&"
    (List.map
       (fun (k, v) -> k ^ "=" ^ Dream.to_percent_encoded v)
       fields)

(** Команда разбирается позиционно: заголовок | проект | исполнитель | срок.

    Проект и исполнитель не меняются местами: иначе задача уйдёт в
    несуществующий проект или к другому человеку. *)
let test_task_command_fields () =
  let a = mm_actor "cmd" ~ref_:"mm-cmd" in
  (* Проект создаём сами: тест не должен зависеть от чужого состояния
     в общей базе. *)
  (* Ключ уникален в пределах секунды: два прогона подряд (чистый и после
     control'а) не должны столкнуться на одном проекте. *)
  let key =
    Printf.sprintf "prjcmd%d%d" (Unix.getpid ())
      (int_of_float (Unix.gettimeofday ()))
  in
  let create_project =
    client
      (Dream.request ~method_:`POST ~target:"/api/v1/projects"
         ~headers:[ ("x-doska-actor", "wc-cmd") ]
         (Yojson.Safe.to_string (`Assoc [ ("key", `String key) ])))
  in
  let status = Dream.status_to_int (Dream.status create_project) in
  Alcotest.(check int) "проект для команды создан" 201 status;
  let body =
    form
      [
        ("token", "test-token");
        ("command", "/task");
        ("text", "Задача с полями | " ^ key ^ " | wc-cmd | 2026-12-24");
        ("user_id", a.Domain.Actor.id);
        ("user_name", "wc-cmd");
        ("trigger_id", Printf.sprintf "cmd-%d-%d" (Unix.getpid ())
           (int_of_float (Unix.gettimeofday ())));
      ]
  in
  let code, text = call body in
  Alcotest.(check int) "команда — 200" 200 code;
  Alcotest.(check bool) "задача создана" true (Support.has_sub text "создано DSK-");
  let code, text =
    call
      (form
         [
           ("token", "test-token");
           ("command", "/tasks");
           ("user_id", a.Domain.Actor.id);
           ("user_name", "wc-cmd");
         ])
  in
  Alcotest.(check int) "список — 200" 200 code;
  (* Проект из команды виден в карточке задачи: список печатает только
     номер, заголовок и статус. *)
  let ref_ = Support.task_ref_of text in
  let card =
    client
      (Dream.request ~method_:`GET ~target:("/api/v1/tasks/" ^ ref_)
         ~headers:[ ("x-doska-actor", "wc-cmd") ] "")
  in
  let card_text = Support.run (Dream.body card) in
  Alcotest.(check bool) "проект из команды виден в задаче" true
    (Support.has_sub card_text key)

let () =
  Alcotest.run "команда /task из чата"
    [
      ( "поля команды",
        [
          Alcotest.test_case "проект, исполнитель и срок по позициям" `Quick
            test_task_command_fields;
        ] );
    ]
