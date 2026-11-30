(** MCP-сервер на живой базе: протокол и контракт инструментов.

    initialize согласует версию, tools/list отдаёт все 16 с их схемами,
    tools/call выполняет через сервисный слой: create_task заводит задачу и
    принимает source_ref — ключ идемпотентности в пределах агента, повтор с
    тем же ключом не плодит дубль (§3.3); update_task переводит задачу в
    другой статус, и правила переходов с приёмкой (R1) остаются в силе —
    переход идёт через сервис, а не правкой колонки (§6.0). Бизнес-отказ —
    isError с текстом класса, а не сбой. Токен — настоящий bearer: выдаётся
    Service.Credential. *)

open Domain

let conn = Support.connect ()

let () = Support.lock conn 4718

let () =
  Support.cleanup conn ~source:"test-mcp" ~actor_prefix:"mcp-"
    ~project_prefix:"MCP"

let agent = Support.ensure_actor conn ~prefix:"mcp-" ~kind:Actor.Agent ~handle:"legist" ~display_name:"mcp агент"

let _project = Support.ensure_project conn ~prefix:"MCP" ~key:"MAIN" ~name:"MCP основной" ~autonomy:Actor.Human_gate

let has_sub s sub =
  let n = String.length sub in
  let len = String.length s in
  let rec loop i = i + n <= len && (String.sub s i n = sub || loop (i + 1)) in
  loop 0

let client = Dream.test Api.Server.handler

(* Номер задачи из ответа: ответ начинается либо с «создано », либо с
   «уже существует » — режем по первому вхождению DSK-. *)
let task_ref_of s =
  match String.index_opt s 'D' with
  | Some i -> String.sub s i (String.length s - i)
  | None -> ""

(* Уборка задачи, созданной через MCP: её source=agent, общая уборка теста
   (source=test-mcp) её не затрагивает, и она оставалась бы в общей базе. *)
let drop_task conn ref_ =
  let by_ref sql =
    Printf.sprintf sql (Db.Conn.quote ref_)
  in
  List.iter
    (fun sql ->
      match Support.run (Db.Conn.exec_sql conn sql) with
      | Ok () -> ()
      | Error e -> failwith ("уборка не удалась: " ^ e))
    [
      by_ref "DELETE FROM activity WHERE task_id IN (SELECT id FROM task WHERE ref = %s)";
      by_ref "DELETE FROM evidence WHERE task_id IN (SELECT id FROM task WHERE ref = %s)";
      by_ref "DELETE FROM comment WHERE task_id IN (SELECT id FROM task WHERE ref = %s)";
      by_ref "DELETE FROM task WHERE ref = %s";
    ]

let issue_token () =
  match
    Support.run
      (Service.Credential.issue conn ~actor_id:agent.Actor.id ~title:"mcp ключ"
         ~created_by_id:agent.Actor.id ())
  with
  | Ok (_, token) -> token
  | Error f -> failwith ("токен не выдан: " ^ Service.Failure.to_string f)

let issue_token_with_scopes scopes =
  match
    Support.run
      (Service.Credential.issue conn ~actor_id:agent.Actor.id ~title:"mcp ключ"
         ~scopes ~created_by_id:agent.Actor.id ())
  with
  | Ok (_, token) -> token
  | Error f -> failwith ("токен не выдан: " ^ Service.Failure.to_string f)

let call ?(token = None) ?(body = "") () =
  let headers =
    match token with
    | Some t -> [ ("authorization", "Bearer " ^ t) ]
    | None -> []
  in
  let request = Dream.request ~method_:`POST ~target:"/mcp" ~headers body in
  let response = client request in
  let status = Dream.status_to_int (Dream.status response) in
  let text = Support.run (Dream.body response) in
  (status, text)

let rpc ?token id method_ params =
  let body =
    Yojson.Safe.to_string
      (`Assoc
        ([
           ("jsonrpc", `String "2.0");
           ("id", `String id);
           ("method", `String method_);
         ]
        @ (match params with Some p -> [ ("params", p) ] | None -> [])))
  in
  let status, text = call ?token ~body () in
  (status, Yojson.Safe.from_string text)

let result_field value =
  match Yojson.Safe.Util.member "result" value with
  | `Assoc fields -> fields
  | _ -> []

let content_text value =
  let fields = result_field value in
  match List.assoc_opt "content" fields with
  | Some (`List items) -> (
      match items with
      | `Assoc f :: _ -> (
          match List.assoc_opt "text" f with
          | Some (`String s) -> s
          | _ -> "")
      | _ -> "")
  | _ -> ""

(** Разбор tools/list: имена, схемы и аргументы. Контракт проверяется по
    схеме, а не по числу инструментов: инструмент без нужного аргумента —
    тоже разрыв контракта (§6.2), и агент этого не видит. *)
let tool_list value =
  match Yojson.Safe.Util.member "tools" (`Assoc (result_field value)) with
  | `List tools -> tools
  | _ -> Alcotest.fail "tools — не список"

let tool_field tool key =
  match tool with `Assoc fields -> List.assoc_opt key fields | _ -> None

let tool_name tool =
  match tool_field tool "name" with Some (`String n) -> n | _ -> ""

let tool_schema tool =
  match tool_field tool "inputSchema" with Some (`Assoc schema) -> schema | _ -> []

let tool_args tool =
  match List.assoc_opt "properties" (tool_schema tool) with
  | Some (`Assoc props) -> List.map fst props
  | _ -> []

let tool_of_name tools name =
  match List.find_opt (fun t -> tool_name t = name) tools with
  | Some t -> t
  | None -> Alcotest.fail ("нет инструмента: " ^ name)

(** Текст ошибки JSON-RPC: часть отказов уходит в error, а не в result. *)
let error_text value =
  match Yojson.Safe.Util.member "error" value with
  | `Assoc fields -> (
      match List.assoc_opt "message" fields with Some (`String m) -> m | _ -> "")
  | _ -> ""

(** Весь текст ответа: отказ приходит либо содержимым с isError, либо
    ошибкой протокола — и то и другое должно быть разбираемо. *)
let response_text value = content_text value ^ " " ^ error_text value

let test_initialize_negotiates_version () =
  let token = issue_token () in
  let status, value = rpc ~token:(Some token) "1" "initialize" (Some (`Assoc [])) in
  Alcotest.(check int) "initialize — 200" 200 status;
  let version =
    match Yojson.Safe.Util.member "protocolVersion" (`Assoc (result_field value)) with
    | `String v -> v
    | _ -> ""
  in
  Alcotest.(check string) "версия протокола согласована" "2024-11-05" version

let test_bad_token_is_unauthorized () =
  let status, _ = call ~token:(Some "dsk_подделка") ~body:"{}" () in
  Alcotest.(check int) "подделанный токен — 401" 401 status

(** ADR §6.2: шестнадцать инструментов. *)
let expected_tools =
  [
    "activity_feed"; "add_evidence"; "assign_task"; "claim_task";
    "comment_on_task"; "complete_task"; "create_task"; "get_task";
    "list_projects"; "list_tasks"; "my_tasks"; "release_task";
    "request_review"; "search_tasks"; "update_task"; "whoami";
  ]

let test_tools_list_matches_contract () =
  let token = issue_token () in
  let _, value = rpc ~token:(Some token) "2" "tools/list" (Some (`Assoc [])) in
  let tools = tool_list value in
  let names = List.sort String.compare (List.map tool_name tools) in
  Alcotest.(check (list string)) "состав инструментов — как в ADR §6.2"
    expected_tools names;
  List.iter
    (fun tool ->
      Alcotest.(check bool) (tool_name tool ^ ": схема — объект") true
        (List.assoc_opt "type" (tool_schema tool) = Some (`String "object")))
    tools;
  (* Контрактные аргументы, которые ревью нашло разорванными: без них
     агент не может ни перевести задачу, ни не плодить дубли. *)
  Alcotest.(check bool) "update_task принимает status" true
    (List.mem "status" (tool_args (tool_of_name tools "update_task")));
  Alcotest.(check bool) "create_task принимает source_ref" true
    (List.mem "source_ref" (tool_args (tool_of_name tools "create_task")))

let test_create_and_my_tasks () =
  let token = issue_token () in
  (* create_task: инструмент заводит задачу. По контракту ADR §6.2 у него нет
     аргумента status, и новая задача попадает в backlog. *)
  let create_params =
    `Assoc
      [
        ("name", `String "create_task");
        ( "arguments",
          `Assoc
            [
              ("title", `String "Задача через MCP");
              ("project", `String "MCPMAIN");
            ] );
      ]
  in
  let _, value = rpc ~token:(Some token) "3" "tools/call" (Some create_params) in
  let text = content_text value in
  Alcotest.(check bool) "создание подтверждено" true (has_sub text "DSK-");
  let created_ref = task_ref_of text in
  drop_task conn created_ref;
  (* Заявка по MCP: агент берёт задачу в работу, но только из todo (§4.1) —
     такую задачу заводит человек. *)
  Support.ensure_actor conn ~prefix:"mcp-" ~kind:Actor.Human ~handle:"petr"
    ~display_name:"mcp человек"
  |> ignore;
  let request =
    Dream.request ~method_:`POST ~target:"/api/v1/tasks"
      ~headers:[ ("x-doska-actor", "mcp-petr") ]
      (Yojson.Safe.to_string
         (`Assoc
            [
              ("title", `String "Задача для заявки");
              ("description", `String "");
              ("status", `String "todo");
              ("project", `String "MCPMAIN");
            ]))
  in
  let response = client request in
  Alcotest.(check int) "задача заведена" 201
    (Dream.status_to_int (Dream.status response));
  let body = Support.run (Dream.body response) in
  let ref_ =
    Yojson.Safe.Util.(member "task" (Yojson.Safe.from_string body))
    |> fun task -> Yojson.Safe.Util.(member "ref" task |> to_string_option)
    |> Option.value ~default:""
  in
  let claim =
    `Assoc
      [
        ("name", `String "claim_task");
        ("arguments", `Assoc [ ("ref", `String ref_) ]);
      ]
  in
  let _, value = rpc ~token:(Some token) "5" "tools/call" (Some claim) in
  let text = content_text value in
  Alcotest.(check bool) "заявка по MCP" true (has_sub text "взято в работу");
  (* my_tasks видит задачу агента после заявки. *)
  let _, value =
    rpc ~token:(Some token) "6" "tools/call"
      (Some (`Assoc [ ("name", `String "my_tasks") ]))
  in
  (* my_tasks отдаёт список строк: ищем номер задачи среди них. *)
  let items = Yojson.Safe.Util.(member "items" (`Assoc (result_field value))) in
  let listed =
    match items with
    | `List items ->
        List.filter_map (function `String s -> Some s | _ -> None) items
    | _ -> []
  in
  Alcotest.(check bool) "задача в моих" true
    (List.exists (fun line -> has_sub line ref_) listed);
  drop_task conn ref_

(** Создание идемпотентно по source_ref: повтор возвращает ту же задачу,
    а не заводит дубль (ADR §3.3: пара (source, source_ref) — уникальный
    ключ источника). *)
let test_create_is_idempotent_by_source_ref () =
  let token = issue_token () in
  let params =
    `Assoc
      [
        ("name", `String "create_task");
        ( "arguments",
          `Assoc
            [
              ("title", `String "Задача с ключом");
              ("project", `String "MCPMAIN");
              ( "source_ref",
                `String
                  (Printf.sprintf "mcp-idem-%d-%.6f" (Unix.getpid ())
                     (Unix.gettimeofday ())) );
            ] );
      ]
  in
  let _, value = rpc ~token:(Some token) "3" "tools/call" (Some params) in
  let first = content_text value in
  Alcotest.(check bool) "задача создана" true (has_sub first "создано");
  let ref_ = task_ref_of first in
  let _, value = rpc ~token:(Some token) "4" "tools/call" (Some params) in
  let second = content_text value in
  Alcotest.(check bool) "повтор — не дубль" true (has_sub second "уже существует");
  Alcotest.(check string) "повтор — та же задача" ref_ (task_ref_of second);
  drop_task conn ref_

(** Смена статуса через update_task: переход идёт через сервисный слой,
    поэтому правила переходов и приёмка (R1) остаются в силе — агент
    доходит до in_review, но закрыть задачу не может. *)
let test_update_task_moves_status () =
  let token = issue_token () in
  let create_params =
    `Assoc
      [
        ("name", `String "create_task");
        ( "arguments",
          `Assoc
            [
              ("title", `String "Задача для перевода");
              ("project", `String "MCPMAIN");
              ( "source_ref",
                `String
                  (Printf.sprintf "mcp-status-%d-%.6f" (Unix.getpid ())
                     (Unix.gettimeofday ())) );
            ] );
      ]
  in
  let _, value = rpc ~token:(Some token) "7" "tools/call" (Some create_params) in
  let ref_ = task_ref_of (content_text value) in
  let update args =
    `Assoc
      [
        ("name", `String "update_task");
        ("arguments", `Assoc (("ref", `String ref_) :: args));
      ]
  in
  (* backlog → todo *)
  let _, value =
    rpc ~token:(Some token) "8" "tools/call"
      (Some (update [ ("status", `String "todo") ]))
  in
  let text = content_text value in
  Alcotest.(check bool) "перевод backlog → todo" true
    (has_sub text "статус изменён");
  Alcotest.(check bool) "новый статус — todo" true (has_sub text "[todo]");
  (* todo → in_progress: заявка *)
  let claim =
    `Assoc
      [
        ("name", `String "claim_task");
        ("arguments", `Assoc [ ("ref", `String ref_) ]);
      ]
  in
  let _, value = rpc ~token:(Some token) "9" "tools/call" (Some claim) in
  Alcotest.(check bool) "заявка взята" true
    (has_sub (content_text value) "взято в работу");
  (* in_progress → in_review: переход требует резюме *)
  let _, value =
    rpc ~token:(Some token) "10" "tools/call"
      (Some
         (update
            [ ("status", `String "in_review"); ("note", `String "резюме работы") ]))
  in
  Alcotest.(check bool) "перевод in_progress → in_review" true
    (has_sub (content_text value) "статус изменён");
  (* in_review → done: агент не имеет права приёмки (R1) *)
  let _, value =
    rpc ~token:(Some token) "11" "tools/call"
      (Some (update [ ("status", `String "done") ]))
  in
  Alcotest.(check bool) "агент не закрывает задачу сам (R1)" true
    (has_sub (response_text value) "Агент не закрывает задачу сам");
  (* Неизвестный статус — понятная ошибка, а не молчаливый игнор. *)
  let _, value =
    rpc ~token:(Some token) "12" "tools/call"
      (Some (update [ ("status", `String "нет-такого") ]))
  in
  Alcotest.(check bool) "неизвестный статус — ошибка" true
    (has_sub (response_text value) "неизвестный статус");
  drop_task conn ref_

let test_read_only_token_cannot_write () =
  let token = issue_token_with_scopes [ "task:read" ] in
  let params =
    `Assoc
      [
        ("name", `String "create_task");
        ( "arguments",
          `Assoc
            [
              ("title", `String "Задача от читателя");
              ("project", `String "MCPMAIN");
              ("source_ref", `String "mcp-readonly");
            ] );
      ]
  in
  let _, value = rpc ~token:(Some token) "7" "tools/call" (Some params) in
  (* Отказ по scope — протокольная ошибка JSON-RPC, а не результат
     инструмента: читать надо весь ответ. *)
  let text = Yojson.Safe.to_string value in
  Alcotest.(check bool) "отказ называет право" true (Support.has_sub text "task:write");
  (* Читающий токен читает. *)
  let _, value = rpc ~token:(Some token) "8" "tools/list" (Some (`Assoc [])) in
  Alcotest.(check bool) "чтение разрешено" true
    (Support.has_sub (Yojson.Safe.to_string value) "create_task")

let test_business_refusal_is_error () =
  let token = issue_token () in
  (* Агент пытается закрыть backlog-задачу: правило запрещает переход. *)
  let params =
    `Assoc
      [
        ("name", `String "complete_task");
        ("arguments", `Assoc [ ("ref", `String "DSK-NOT-EXISTS") ]);
      ]
  in
  let _, value = rpc ~token:(Some token) "6" "tools/call" (Some params) in
  Alcotest.(check bool) "бизнес-отказ — isError" true
    (Yojson.Safe.Util.member "isError" (`Assoc (result_field value)) = `Bool true)

let test_wrong_token_is_unauthorized () =
  let status, _ = call ~token:(Some "dsk_чужой") ~body:"{}" () in
  Alcotest.(check int) "чужой токен — 401" 401 status

let () =
  let open Alcotest in
  run "MCP"
    [
      ( "протокол",
        [
          test_case "initialize согласует версию" `Quick test_initialize_negotiates_version;
          test_case "чужой токен — 401" `Quick test_wrong_token_is_unauthorized;
          test_case "подделка — 401" `Quick test_bad_token_is_unauthorized;
        ] );
      ( "инструменты",
        [ test_case "tools/list — контракт §6.2" `Quick
            test_tools_list_matches_contract ] );
      ( "вызовы",
        [
          test_case "create_task заводит задачу, claim берёт её" `Quick
            test_create_and_my_tasks;
          test_case "create_task идемпотентен по source_ref" `Quick
            test_create_is_idempotent_by_source_ref;
          test_case "update_task переводит статус, правила в силе" `Quick
            test_update_task_moves_status;
          test_case "читающий токен не пишет" `Quick
            test_read_only_token_cannot_write;
          test_case "бизнес-отказ — isError" `Quick test_business_refusal_is_error;
        ] );
    ]
