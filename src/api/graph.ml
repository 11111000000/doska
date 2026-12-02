(** Адаптер REST для графа работ: [GET /api/v1/graph].

    Разбор строки — здесь, границы выборки — в сервисе, форма ответа —
    здесь, потому что она часть контракта HTTP. *)

open Domain

let ok payload = Dream.json (Yojson.Safe.to_string payload)

let send (p : 'a Lwt.t) : 'a Lwt.t = Lwt.bind p (fun x -> Lwt.return x)

let fail (failure : Service.Failure.t) : Dream.response Lwt.t =
  Errors.respond (Errors.of_failure failure)

let answer (r : ('a, Service.Failure.t) result Lwt.t)
    (build : 'a -> Dream.response Lwt.t) : Dream.response Lwt.t =
  Lwt.bind r (fun result ->
      match result with
      | Error failure -> fail failure
      | Ok value -> send (build value))

let bad_request message = fail (Service.Failure.Bad_request { message })

(* Неразобранное значение параметра — ошибка запроса, а не молчаливая
   замена: клиент должен узнать, что его параметр не поняли. *)
let int_param req name =
  match Dream.query req name with
  | None -> Ok None
 | Some raw -> (
      match int_of_string_opt (String.trim raw) with
      | Some n -> Ok (Some n)
      | None -> Error ("неизвестное значение параметра " ^ name ^ ": " ^ raw))

(** Ребро отвечает клиенту ссылками на задачи: веб рисует по номерам, а не
    по внутренним идентификаторам. *)
let link_json (l : Db.Repo_graph.link) : Yojson.Safe.t =
  `Assoc
    [
      ("from", `String l.Db.Repo_graph.from_ref);
      ("to", `String l.Db.Repo_graph.to_ref);
      ("kind", `String (Link.to_string l.Db.Repo_graph.kind));
    ]

let list req =
  Context.with_actor req (fun conn _actor ->
      match int_param req "limit" with
      | Error message -> bad_request message
      | Ok limit ->
          answer
            (Service.Graph.run conn ~project_key:(Dream.query req "project") ~limit)
            (fun (g : Service.Graph.t) ->
              ok
                (`Assoc
                  [
                    ("limit", `Int g.Service.Graph.limit);
                    ( "project",
                      match g.Service.Graph.project with
                      | Some p -> `String p
                      | None -> `Null );
                    ("truncated", `Bool g.Service.Graph.truncated);
                    ("tasks", `List (List.map View.task g.Service.Graph.tasks));
                    ( "links",
                      `List (List.map link_json g.Service.Graph.links) );
                  ])))
