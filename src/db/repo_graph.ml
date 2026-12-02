(** Граф работ: открытые задачи и связи между них одним ответом.

    Граф — это то, что движется сейчас: закрытые задачи ([done],
    [cancelled]) не попадают в него ни узлами, ни концами рёбер — иначе
    экран рисовал бы историю вместо картины работ. Отбор узлов и отбор
    концов рёбер — одно и то же условие, поэтому ребро без узла на экране
    появиться не может. *)

open Domain

let ( let* ) t f = Lwt.bind t f

(** Условие «живой» задачи: общее для узлов и для концов рёбер. *)
let open_clause = "t.deleted_at IS NULL AND t.status NOT IN ('done','cancelled')"

type link = {
  from_ref : string;
  to_ref : string;
  kind : Link.kind;
}

let link_of_json (json : Yojson.Safe.t) : link =
  let kind =
    match Row.opt_string json "kind" with
    | Some s -> (
        match Link.of_string s with Some kind -> kind | None -> Link.Relates_to)
    | None -> Link.Relates_to
  in
  {
    from_ref = Row.string_ json "from_ref" ~default:"";
    to_ref = Row.string_ json "to_ref" ~default:"";
    kind;
  }

type t = {
  tasks : Task.t list;
  (** Задач в наборе больше [limit]: рёбра неполны, и клиенту об этом
      сказано явно, а не намёком по числу узлов. *)
  truncated : bool;
}

let project_clause = function
  | None -> ""
  | Some key -> Printf.sprintf " AND p.key = %s" (Conn.quote key)

(** Узлы: открытые задачи по номеру, не больше [limit]. *)
let tasks conn ~project_key ~limit =
  Conn.query_json_rows conn
    (Printf.sprintf "%s WHERE %s%s ORDER BY t.ref LIMIT %d) x"
       Repo_task.task_select open_clause
       (project_clause project_key)
       (limit + 1))
  |> Lwt_result.map (fun rows ->
         let all = List.map Repo_task.of_json rows in
         let truncated = List.length all > limit in
         let tasks =
           List.filteri (fun i _ -> i < limit) all
         in
         { tasks; truncated })

(** Рёбра: оба конца — из того же набора, из которого берутся узлы.
    Подзапрос повторяет отбор узлов, поэтому усечённый список задач не
    порождает рёбер в пустоту. *)
let links conn ~project_key ~limit =
  let node_set =
    Printf.sprintf
      "SELECT t.id FROM task t LEFT JOIN project p ON p.id = t.project_id \
       WHERE %s%s ORDER BY t.ref LIMIT %d"
      open_clause (project_clause project_key) limit
  in
  Conn.query_json_rows conn
    (Printf.sprintf
       "SELECT row_to_json(x)::text FROM (SELECT f.ref AS from_ref, g.ref AS to_ref, \
        l.kind::text AS kind FROM task_link l \
        JOIN task f ON f.id = l.from_id JOIN task g ON g.id = l.to_id \
        WHERE f.id IN (%s) AND g.id IN (%s) \
        ORDER BY f.ref, g.ref, l.kind) x"
       node_set node_set)
  |> Lwt_result.map (List.map link_of_json)
