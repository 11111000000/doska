(** Граф работ на живой базе через HTTP: [GET /api/v1/graph].

    Проверяется ровно то, ради чего ресурс появился: узлы и рёбра приходят
    одним ответом, закрытых задач в графе нет, рёбра не висят в пустоту,
    фильтр проекта и [limit] ведут себя как объявлено.

    Фикстуры — свои (префиксы [gr-] и [GR]), уборка — по источнику. *)

open Domain

let conn = Support.connect ()

let () = Support.lock conn 4718

let () =
  Support.cleanup conn ~source:"test-graph" ~actor_prefix:"gr-"
    ~project_prefix:"GR"

(* --------------------------------------------------------------- фикстуры --- *)

let petr =
  Support.ensure_actor conn ~prefix:"gr-" ~kind:Actor.Human ~handle:"petr"
    ~display_name:"Пётр"

let main_project =
  Support.ensure_project conn ~prefix:"GR" ~key:"MAIN" ~name:"Граф главный"
    ~autonomy:Actor.Human_gate

let other_project =
  Support.ensure_project conn ~prefix:"GR" ~key:"OTHER" ~name:"Граф другой"
    ~autonomy:Actor.Human_gate

let counter = ref 0

let next_ref () =
  incr counter;
  Printf.sprintf "gr-%d" !counter

let create ~project ~title ~kind () =
  let input : Service.Task.create_input =
    {
      title;
      description = "описание";
      kind;
      status = Status.Todo;
      priority = Task.P2;
      due_at = None;
      labels = [];
      source = Some "test-graph";
      source_ref = Some (next_ref ());
      project = Some project.Project.key;
      assignee = Some petr.Actor.handle;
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

let link ~from_ref ~to_ref ~kind () =
  match
    Support.run
      (Service.Task.link conn ~actor:petr ~interface_:Interface.Api ~ref_:from_ref
         ~to_ref ~kind)
  with
  | Ok link -> link
  | Error e ->
      Alcotest.fail ("связь не создана: " ^ Service.Failure.to_string e)

let current task =
  match Support.run (Service.Task.find conn ~ref_:task.Task.ref_) with
  | Ok found -> found
  | Error e -> Alcotest.fail ("задача не прочитана: " ^ Service.Failure.to_string e)

let advance task target =
  let step to_ note =
    let now = current task in
    match
      Support.run
        (Service.Task.transition conn ~actor:petr ~interface_:Interface.Api
           ~ref_:task.Task.ref_ ~target:to_ ~version:now.Task.version ~note)
    with
    | Ok updated -> updated
    | Error e ->
        Alcotest.fail
          (Printf.sprintf "переход %s → %s не удался: %s" task.Task.ref_
             (Status.to_string to_)
             (Service.Failure.to_string e))
  in
  (match (current task).Task.status with
  | Status.Todo -> ignore (step Status.In_progress None)
  | Status.In_progress -> ()
  | _ -> ());
  (match (current task).Task.status with
  | Status.In_review -> ()
  | _ -> ignore (step Status.In_review (Some "работа сделана")));
  (match (current task).Task.status with
  | status when status = target -> ()
  | _ -> ignore (step target None))

(* Порядок создания задаёт порядок ссылок: граф режет набор по [ref], и
    тест на усечение опирается на «первые две — работа и цель». *)
let work1 =
  create ~project:main_project ~title:"Работа 1" ~kind:Task.Task ()

let goal =
  create ~project:main_project ~title:"Цель графа" ~kind:Task.Initiative ()

let work2 =
  create ~project:main_project ~title:"Работа 2" ~kind:Task.Task ()

let foreign =
  create ~project:other_project ~title:"Чужая работа" ~kind:Task.Task ()

let closed =
  create ~project:main_project ~title:"Закрытая работа" ~kind:Task.Task ()

let () = ignore (link ~from_ref:work1.Task.ref_ ~to_ref:goal.Task.ref_ ~kind:Link.Implements ())
let () = ignore (link ~from_ref:work2.Task.ref_ ~to_ref:work1.Task.ref_ ~kind:Link.Blocks ())
(* Ребро из чужого проекта: при фильтре по [GRMAIN] один его конец вне набора. *)
let () = ignore (link ~from_ref:foreign.Task.ref_ ~to_ref:work1.Task.ref_ ~kind:Link.Relates_to ())
(* Ребро к закрытой задаче: в графе живых его быть не должно. *)
let () = ignore (link ~from_ref:work2.Task.ref_ ~to_ref:closed.Task.ref_ ~kind:Link.Blocked_by ())

let () = ignore (advance closed Status.Done)

(* ---------------------------------------------------------------- клиент --- *)

let client = Dream.test Api.Server.handler

let call ?(actor = None) target =
  let headers =
    match actor with
    | None -> []
    | Some handle -> [ ("x-doska-actor", handle) ]
  in
  let response = client (Dream.request ~target ~headers "") in
  let status = Dream.status_to_int (Dream.status response) in
  let text = Support.run (Dream.body response) in
  (status, text)

let json text =
  match Yojson.Safe.from_string text with
  | j -> j
  | exception Yojson.Json_error e -> Alcotest.fail ("ответ не JSON: " ^ e)
  | exception e -> Alcotest.fail ("ответ не JSON: " ^ Printexc.to_string e)

let field json name =
  match json with
  | `Assoc fields -> List.assoc_opt name fields
  | _ -> None

let refs_of json =
  match field json "tasks" with
  | Some (`List tasks) ->
      List.filter_map
        (fun t ->
          match field t "ref" with
          | Some (`String r) -> Some r
          | _ -> None)
        tasks
  | _ -> Alcotest.fail "в ответе нет tasks"

let edges_of json =
  match field json "links" with
  | Some (`List links) ->
      List.filter_map
        (fun l ->
          match (field l "from", field l "to", field l "kind") with
          | Some (`String f), Some (`String t), Some (`String k) -> Some (f, t, k)
          | _ -> None)
        links
  | _ -> Alcotest.fail "в ответе нет links"

let has_edge edges from to_ kind =
  List.exists (fun (f, t, k) -> f = from && t = to_ && k = kind) edges

let touches edge ref_ =
  let f, t, _ = edge in
  f = ref_ || t = ref_

let graph ?(query = "") () =
  let code, text = call ~actor:(Some petr.Actor.handle) ("/api/v1/graph" ^ query) in
  Alcotest.(check int) "код 200" 200 code;
  json text

(* ------------------------------------------------------------------ тесты --- *)

let tests =
  [
    Alcotest.test_case "граф отдаёт открытые задачи и их связи" `Quick (fun () ->
        (* Живая база шире умолчания: полный смотрим на границе диапазона. *)
        let g = graph ~query:"?limit=1000" () in
        let refs = refs_of g in
        Alcotest.(check bool) "работа 1 в графе" true
          (List.mem work1.Task.ref_ refs);
        Alcotest.(check bool) "цель в графе" true (List.mem goal.Task.ref_ refs);
        Alcotest.(check bool) "работа 2 в графе" true
          (List.mem work2.Task.ref_ refs);
        Alcotest.(check bool) "чужая работа в графе" true
          (List.mem foreign.Task.ref_ refs);
        Alcotest.(check bool) "закрытой задачи в графе нет" false
          (List.mem closed.Task.ref_ refs);
        let edges = edges_of g in
        Alcotest.(check bool) "ребро «работа реализует цель»" true
          (has_edge edges work1.Task.ref_ goal.Task.ref_ "implements");
        Alcotest.(check bool) "ребро блокировки" true
          (has_edge edges work2.Task.ref_ work1.Task.ref_ "blocks");
        Alcotest.(check bool) "ребро к закрытой задаче исчезло" false
          (List.exists (fun e -> touches e closed.Task.ref_) edges);
        Alcotest.(check bool) "усечения нет" false
          (match field g "truncated" with
          | Some (`Bool b) -> b
          | _ -> true);
        ignore (field g "limit"));
    Alcotest.test_case "фильтр по проекту оставляет рёбра внутри проекта" `Quick (fun () ->
        let g = graph ~query:("?project=" ^ main_project.Project.key) () in
        let refs = refs_of g in
        Alcotest.(check bool) "чужой работы нет" false
          (List.mem foreign.Task.ref_ refs);
        let edges = edges_of g in
        Alcotest.(check bool) "ребро из чужого проекта исчезло" false
          (List.exists
             (fun (f, _t, _k) -> f = foreign.Task.ref_)
             edges);
        Alcotest.(check bool) "рёбра главного проекта на месте" true
          (has_edge edges work1.Task.ref_ goal.Task.ref_ "implements");
        Alcotest.(check bool) "проект — эхо запроса" true
          (match field g "project" with
          | Some (`String k) -> String.equal k main_project.Project.key
          | _ -> false));
    Alcotest.test_case "limit усекает набор и говорит об этом" `Quick (fun () ->
        let g = graph ~query:"?limit=2" () in
        let refs = refs_of g in
        Alcotest.(check int) "задач по пределу" 2 (List.length refs);
        Alcotest.(check bool) "усечение объявлено" true
          (match field g "truncated" with
          | Some (`Bool b) -> b
          | _ -> false);
        List.iter
          (fun (f, t, _k) ->
            Alcotest.(check bool) "ребро не висит в пустоту" true
              (List.mem f refs && List.mem t refs))
          (edges_of g));
    Alcotest.test_case "limit вне диапазона и неразобранный — отказ" `Quick (fun () ->
        let code, _ = call ~actor:(Some petr.Actor.handle) "/api/v1/graph?limit=0" in
        Alcotest.(check int) "limit=0 — 400" 400 code;
        let code, _ = call ~actor:(Some petr.Actor.handle) "/api/v1/graph?limit=abc" in
        Alcotest.(check int) "limit=abc — 400" 400 code);
    Alcotest.test_case "граф требует опознавательный заголовок" `Quick (fun () ->
        let code, _ = call "/api/v1/graph" in
        Alcotest.(check int) "без актора — 401" 401 code);
  ]

let () = Alcotest.run "graph" [ ("graph", tests) ]
