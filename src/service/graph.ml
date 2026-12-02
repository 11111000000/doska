(** Граф работ: [GET /graph] собирает узлы и рёбра одним ответом.

    Правил приёмки здесь нет — ресурс читает состояние, а не меняет его.
    Сервис проверяет границы выборки, репозиторий собирает числа в одной
    транзакции, форму ответа держит адаптер. *)

open Domain

let ( let*! ) (r : ('a, string) result Lwt.t) (f : 'a -> ('b, string) result Lwt.t) :
    ('b, string) result Lwt.t =
  Lwt.bind r (fun v ->
      match v with
      | Ok x -> f x
      | Error e -> Lwt_result.lift (Error e))

let default_limit = 500
let max_limit = 1000

type t = {
  tasks : Task.t list;
  (** Рёбра живого набора: концы — ссылки на задачи из [tasks]. *)
  links : Db.Repo_graph.link list;
  (** Задач больше [limit]: клиент рисует часть и знает об этом. *)
  truncated : bool;
  (** Применённый предел: возвращается клиенту, а не угадывается. *)
  limit : int;
  (** Ключ проекта фильтра: эхо запроса. *)
  project : string option;
}

(** Граница выборки: без значения — умолчание, вне диапазона — отказ, а не
    молчаливая подмена: клиент должен узнать, что его параметр не поняли. *)
let check_limit = function
  | None -> Ok default_limit
  | Some n when n >= 1 && n <= max_limit -> Ok n
  | Some n -> Error (Printf.sprintf "limit вне диапазона 1..%d: %d" max_limit n)

let run conn ~project_key ~limit =
  match check_limit limit with
  | Error message -> Lwt_result.lift (Error (Failure.Bad_request { message }))
  | Ok limit ->
      Db.Conn.with_transaction conn (fun () ->
          let*! graph = Db.Repo_graph.tasks conn ~project_key ~limit in
          let*! links = Db.Repo_graph.links conn ~project_key ~limit in
          Lwt_result.lift
            (Ok
               {
                 tasks = graph.tasks;
                 links;
                 truncated = graph.truncated;
                 limit;
                 project = project_key;
               }))
      |> Lwt_result.map_error (fun e -> Failure.Storage { message = e })
