(** Адаптер REST для целей: [GET /api/v1/goals] (§6.1).

    Цель читается как задача, прогресс — как числа. Правил здесь нет: правило
    приёмки цели живёт в домене, форма ответа — здесь, потому что она часть
    контракта HTTP. *)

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

(** Цель с прогрессом: сама цель — общий вид задачи, работы и блокеры —
    тоже задачи, чтобы клиенту не нужно было догружать их по одной. *)
let item_json (g : Service.Goal.t) : Yojson.Safe.t =
  `Assoc
    [
      ("goal", View.task g.Service.Goal.goal);
      ("done", `Int g.Service.Goal.done_count);
      ("total", `Int g.Service.Goal.total);
      ("percent", `Int g.Service.Goal.percent);
      ("implementing", `List (List.map View.task g.Service.Goal.implementing));
      ("blockers", `List (List.map View.task g.Service.Goal.blockers));
    ]

let list req =
  Context.with_actor req (fun conn _actor ->
      answer
        (Service.Goal.list conn ~project_key:(Dream.query req "project"))
        (fun (items : Service.Goal.t list) ->
          ok (`Assoc [ ("items", `List (List.map item_json items)) ])))
