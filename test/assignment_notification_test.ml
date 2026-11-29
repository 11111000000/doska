(** Уведомление о назначении — на живой базе.

    Отдельная программа, а не часть [service_task_test]: два claim'а не должны
    делить один тестовый бинарник. Иначе они делят и advisory-lock, и общие
    фикстуры — и один из них проигрывает гонку, а доказательство становится
    «неопределённым» вместо «доказано».

    Проверяется ровно одно свойство: назначение кладёт уведомление в очередь
    доставки, и в уведомлении видны вид, адресат и то, что доставка не
    началась. *)

open Domain

let conn = Support.connect ()

(* Свой lock: этот бинарник не делит его ни с кем. *)
let () = Support.lock conn 4720

let () =
  Support.cleanup conn ~source:"test-assign" ~actor_prefix:"as-"
    ~project_prefix:"AS"

let human =
  Support.ensure_actor conn ~prefix:"as-" ~kind:Actor.Human ~handle:"petr"
    ~display_name:"Пётр"

let colleague =
  Support.ensure_actor conn ~prefix:"as-" ~kind:Actor.Human ~handle:"other"
    ~display_name:"Другой"

let project =
  Support.ensure_project conn ~prefix:"AS" ~key:"MAIN" ~name:"Уведомления"
    ~autonomy:Actor.Human_gate

let counter = ref 0

let next_source_ref () =
  incr counter;
  Printf.sprintf "as-%d" !counter

let create ?assignee () =
  let input : Service.Task.create_input =
    {
      title = "Задача с уведомлением";
      description = "описание";
      kind = Task.Task;
      status = Status.Backlog;
      priority = Task.P2;
      due_at = None;
      labels = [];
      source = Some "test-assign";
      source_ref = Some (next_source_ref ());
      project = Some project.Project.key;
      assignee;
      requester = None;
      parent = None;
    }
  in
  match
    Support.run
      (Service.Task.create conn ~actor:human ~interface_:Interface.Api input)
  with
  | Ok (Db.Repo_task.Created task) -> task
  | Ok (Db.Repo_task.Existing _) -> Alcotest.fail "задача уже существовала"
  | Error e ->
      Alcotest.fail ("задача не создана: " ^ Service.Failure.to_string e)

(** Уведомления задачи: outbox ждёт доставки, и в нём видно адресата. *)
let notifications_of ref_ =
  let sql =
    Printf.sprintf
      "SELECT row_to_json(n)::text FROM notification n \
       WHERE n.task_id = (SELECT id FROM task WHERE ref = %s) ORDER BY n.created_at, n.id"
      (Db.Conn.quote ref_)
  in
  match Support.run (Db.Conn.query_json_rows conn sql) with
  | Ok rows -> rows
  | Error e -> Alcotest.fail ("уведомления не прочитаны: " ^ e)

(** Одно уведомление о назначении: вид, адресат и не начатая доставка. *)
let test_assignment_notifies_assignee () =
  let task = create () in
  match
    Support.run
      (Service.Task.assign conn ~actor:human ~interface_:Interface.Cli
         ~ref_:task.Task.ref_ ~assignee:colleague.Actor.handle
         ~version:task.Task.version ~note:None)
  with
  | Ok _ -> ()
  | Error failure ->
      ignore
        (Alcotest.fail
           ("назначение не удалось: " ^ Service.Failure.to_string failure));
  let notifications = notifications_of task.Task.ref_ in
  let notification =
    match notifications with
    | [ one ] -> one
    | many ->
        Alcotest.fail
          ("ожидалось одно уведомление, а пришло "
          ^ string_of_int (List.length many))
  in
  Alcotest.(check string) "вид" "assigned"
    (Db.Row.string_ notification "kind" ~default:"");
  Alcotest.(check string) "получатель — исполнитель" colleague.Actor.id
    (Db.Row.string_ notification "actor_id" ~default:"");
  Alcotest.(check string) "доставка не начата" "pending"
    (Db.Row.string_ notification "delivery_state" ~default:"")

(** Задача, созданная с исполнителем, — тоже назначение: исполнитель должен
    узнать о ней. *)
let test_created_task_notifies_assignee () =
  let task = create ~assignee:colleague.Actor.handle () in
  let notifications = notifications_of task.Task.ref_ in
  let notification =
    match notifications with
    | [ one ] -> one
    | many ->
        Alcotest.fail
          ("ожидалось одно уведомление, а пришло "
          ^ string_of_int (List.length many))
  in
  Alcotest.(check string) "вид" "assigned"
    (Db.Row.string_ notification "kind" ~default:"");
  Alcotest.(check string) "получатель — исполнитель" colleague.Actor.id
    (Db.Row.string_ notification "actor_id" ~default:"")

let () =
  Alcotest.run "уведомление о назначении"
    [
      ( "назначение",
        [
          Alcotest.test_case "назначение уведомляет исполнителя" `Quick
            test_assignment_notifies_assignee;
          Alcotest.test_case "создание с исполнителем тоже уведомляет" `Quick
            test_created_task_notifies_assignee;
        ] );
    ]
