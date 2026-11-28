(** Цели и прогресс к ним на живой базе.

    Проверяется ровно то, ради чего в трекере появился слой целей:

    - прогресс цели считается по работам, связанным с ней ([implements]);
    - закрытая цель с открытыми работами — отказ (правило приёмки);
    - путь показывает блокеры: кто мешает работам цели.

    База — общая: числа здесь считаются по конкретной цели, а не по всему
    трекеру, поэтому чужие задачи на ответ не влияют. Фикстуры — свои
    (префиксы [gl-] и [GL]), уборка — по источнику. *)

open Domain

let () = Support.lock (Support.connect ()) 4717

let conn = Db.Conn.get_current () |> Option.get

let () =
  Support.cleanup conn ~source:"test-goal" ~actor_prefix:"gl-"
    ~project_prefix:"GL"

(* --------------------------------------------------------------- фикстуры --- *)

let petr =
  Support.ensure_actor conn ~prefix:"gl-" ~kind:Actor.Human ~handle:"petr"
    ~display_name:"Пётр"

let project =
  Support.ensure_project conn ~prefix:"GL" ~key:"MAIN" ~name:"Цели"
    ~autonomy:Actor.Human_gate

let counter = ref 0

let next_ref () =
  incr counter;
  Printf.sprintf "gl-%d" !counter

let create ~title ~kind ~status ~assignee () =
  let input : Service.Task.create_input =
    {
      title;
      description = "описание";
      kind;
      status;
      priority = Task.P2;
      due_at = None;
      labels = [];
      source = Some "test-goal";
      source_ref = Some (next_ref ());
      project = Some project.Project.key;
      assignee;
      requester = None;
      parent = None;
    }
  in
  match
    Support.run
      (Service.Task.create conn ~actor:petr ~interface_:Interface.Api input)
  with
  | Ok (Db.Repo_task.Created task) -> task
  | Ok (Db.Repo_task.Existing _) -> Alcotest.fail "задача уже существовала"
  | Error e ->
      Alcotest.fail ("задача не создана: " ^ Service.Failure.to_string e)

(** Связать работу с целью: связь [implements] идёт от работы к цели. *)
let link ~from_ref ~to_ref ~kind () =
  match
    Support.run
      (Service.Task.link conn ~actor:petr ~interface_:Interface.Api ~ref_:from_ref
         ~to_ref ~kind)
  with
  | Ok link -> link
  | Error e ->
      Alcotest.fail ("связь не создана: " ^ Service.Failure.to_string e)

(** Текущий статус задачи: каждый шаг читает задачу заново.

    Локальная копия устаревает после первого перехода, а правила смотрят на
    статус и версию в базе: читать заново — единственный честный способ. *)
let current task =
  match Support.run (Service.Task.find conn ~ref_:task.Task.ref_) with
  | Ok found -> found
  | Error e -> Alcotest.fail ("задача не прочитана: " ^ Service.Failure.to_string e)

(** Перевести задачу по цепочке [todo → in_progress → in_review → done].

    Шаги зависят от текущего статуса: повторный шаг «тот же статус» правилами
    не предусмотрен, и такой переход — ошибка проверки, а не проверка. *)
let advance task target =
  let step to_ note =
    let current_task = current task in
    match
      Support.run
        (Service.Task.transition conn ~actor:petr ~interface_:Interface.Api
           ~ref_:task.Task.ref_ ~target:to_ ~version:current_task.Task.version
           ~note)
    with
    | Ok updated -> updated
    | Error e ->
        Alcotest.fail
          (Printf.sprintf "переход %s → %s не удался: %s" task.Task.ref_
             (Status.to_string to_) (Service.Failure.to_string e))
  in
  (match (current task).Task.status with
  | Status.Todo -> ignore (step Status.In_progress None)
  | Status.In_progress -> ()
  | _ -> ());
  (match (current task).Task.status with
  | Status.In_review -> ()
  | _ -> ignore (step Status.In_review (Some "работа сделана")));
  (* Целевой статус — только если задача ещё не в нём: повторный шаг
     «тот же статус» правилами не предусмотрен. *)
  (match (current task).Task.status with
  | status when status = target -> ()
  | _ -> ignore (step target None))

let goal =
  create ~title:"Цель: довести до релиза" ~kind:Task.Initiative
    ~status:Status.Todo ~assignee:(Some petr.Actor.handle) ()

let work_a =
  create ~title:"Работа A" ~kind:Task.Task ~status:Status.Todo
    ~assignee:(Some petr.Actor.handle) ()

let work_b =
  create ~title:"Работа B" ~kind:Task.Task ~status:Status.Todo
    ~assignee:(Some petr.Actor.handle) ()

let blocker =
  create ~title:"Блокер пути" ~kind:Task.Task ~status:Status.Todo
    ~assignee:(Some petr.Actor.handle) ()

let () = ignore (link ~from_ref:work_a.Task.ref_ ~to_ref:goal.Task.ref_ ~kind:Link.Implements ())
let () = ignore (link ~from_ref:work_b.Task.ref_ ~to_ref:goal.Task.ref_ ~kind:Link.Implements ())

(** Блокер мешает работе A, а работа A реализует цель: блокер попадает в
    путь цели. *)
let () = ignore (link ~from_ref:blocker.Task.ref_ ~to_ref:work_a.Task.ref_ ~kind:Link.Blocks ())

(* ------------------------------------------------------------------ цели --- *)

let goals () =
  match Support.run (Service.Goal.list conn ~project_key:(Some project.Project.key)) with
  | Ok items -> items
  | Error e -> Alcotest.fail ("цели не прочитаны: " ^ Service.Failure.to_string e)

let goal_item () =
  match List.find_opt (fun g -> g.Service.Goal.goal.Task.ref_ = goal.Task.ref_) (goals ()) with
  | Some item -> item
  | None -> Alcotest.fail "цель не найдена в списке целей"

let tests_goals =
  [
    Alcotest.test_case "цель видна в списке целей" `Quick (fun () ->
        Alcotest.(check int) "целей в проекте" 1 (List.length (goals ())));
    Alcotest.test_case "прогресс цели — по работам, а не по статусу цели" `Quick (fun () ->
        let item = goal_item () in
        Alcotest.(check int) "работ у цели" 2 item.Service.Goal.total;
        Alcotest.(check int) "закрытых работ" 0 item.Service.Goal.done_count;
        Alcotest.(check int) "процент" 0 item.Service.Goal.percent);
    Alcotest.test_case "закрытая работа поднимает прогресс цели" `Quick (fun () ->
        ignore (advance work_a Status.Done);
        let item = goal_item () in
        Alcotest.(check int) "закрытых работ" 1 item.Service.Goal.done_count;
        Alcotest.(check int) "процент" 50 item.Service.Goal.percent);
    Alcotest.test_case "блокер пути виден у цели" `Quick (fun () ->
        let item = goal_item () in
        let refs =
          List.map (fun (t : Task.t) -> t.Task.ref_) item.Service.Goal.blockers
        in
        Alcotest.(check (list string)) "блокеры цели" [ blocker.Task.ref_ ] refs);
    Alcotest.test_case "цель не закрывается, пока открыты её работы" `Quick (fun () ->
        ignore (advance work_b Status.In_review);
        (* цель доводим до приёмки *)
        ignore (advance goal Status.In_review);
        let version = (current goal).Task.version in
        (* теперь попытка закрыть цель при открытой работе B *)
        match
          Support.run
            (Service.Task.transition conn ~actor:petr ~interface_:Interface.Api
               ~ref_:goal.Task.ref_ ~target:Status.Done ~version ~note:None)
        with
        | Ok _ -> Alcotest.fail "цель закрылась при открытой работе"
        | Error failure ->
            Alcotest.(check bool) "отказ называет открытые работы"
              true
              (let text = Service.Failure.to_string failure in
               let needle = "открытых работ" in
               let rec has i =
                 i + String.length needle <= String.length text
                 && (String.sub text i (String.length needle) = needle || has (i + 1))
               in
               has 0));
    Alcotest.test_case "цель закрывается, когда её работы закрыты" `Quick (fun () ->
        ignore (advance work_b Status.Done);
        let item = goal_item () in
        Alcotest.(check int) "процент" 100 item.Service.Goal.percent;
        (* и теперь цель закрывается *)
        ignore (advance goal Status.Done);
        Alcotest.(check bool) "цель закрыта" true
          ((current goal).Task.status = Status.Done));
  ]

let () = Alcotest.run "цели и прогресс" [ ("цели", tests_goals) ]
