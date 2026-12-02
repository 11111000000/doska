(** Параллельные запросы к API.

    Сервер обслуживает веб, бота Mattermost, MCP и агентов одновременно, а
    веб-экран «Проекты» тянет цели и работы параллельными запросами. Если
    весь процесс держит одно соединение с PostgreSQL, второй из двух
    одновременных запросов падает: драйвер отвергает параллельное
    использование соединения. Пул обязан выдавать каждому запросу своё.

    Здесь запросы вызываются напрямую, без [Dream.test]: он ждёт каждый
    ответ до конца, и параллельности не остаётся. *)

let conn = Support.connect ()

(* Фикстуры этого теста общие с другим его прогоном: блокируемся, чтобы
   уборка одного прогона не удалила фикстуры другого. *)
let () = Support.lock conn 4718

let () =
  Support.cleanup conn ~source:"test-parallel" ~actor_prefix:"par-"
    ~project_prefix:"PAR"

let () =
  ignore
    (Support.ensure_actor conn ~prefix:"par-" ~kind:Domain.Actor.Human
       ~handle:"petr" ~display_name:"Пётр")

let handler = Api.Server.handler

(** Один запрос: промисс ответа, как его видит HTTP-сервер. *)
let request () =
  let req =
    Dream.request ~method_:`GET ~target:"/api/v1/tasks"
      ~headers:[ ("x-doska-actor", "par-petr") ] ""
  in
  Lwt.catch
    (fun () -> handler req)
    (* Сбой превращается в ответ, а не в падение теста: считать надо все
       запросы, а не только первый неудачный. *)
    (fun _exn -> Dream.json ~status:`Internal_Server_Error "{}")

(** Сколько запросов идёт одновременно. *)
let concurrent = 8

let bad_responses responses =
  List.filter
    (fun response -> Dream.status_to_int (Dream.status response) <> 200)
    responses

let test_parallel_reads () =
  (* Разогрев: один запрос до залпа. Он же делает детерминированным
     отрицательный контроль — общее соединение успевает закрепиться. *)
  let warmup = Support.run (request ()) in
  Alcotest.(check int) "разогрев" 200 (Dream.status_to_int (Dream.status warmup));
  let burst = List.init concurrent (fun _ -> request ()) in
  let responses = Support.run (Lwt.all burst) in
  Alcotest.(check int) "параллельные запросы обслужены" 0
    (List.length (bad_responses responses))

let () =
  Alcotest.run "параллельные запросы"
    [ ( "запросы",
        [ Alcotest.test_case "параллельные чтения" `Quick test_parallel_reads ] ) ]
