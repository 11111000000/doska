(** Цели: задачи вида [Task.Initiative] и всё, что о них известно.

    Цель — не обязательство, а верхняя единица: к ней ведут работы. Работы
    связаны с целью связью [implements] (работа → цель), поэтому прогресс
    цели считается по работам, а путь — по рёбрам блокировок. *)

open Domain

let ( let* ) t f = Lwt.bind t f

(** Задача читается той же формой, что и везде: цель — это тоже задача,
    только другого вида. *)
let task_select = Repo_task.task_select

(** Все цели: задачи вида «initiative». Пустой проект — пустой список. *)
let goals conn ~project_key : (Task.t list, string) result Lwt.t =
  let project_clause =
    match project_key with
    | None -> ""
    | Some key -> Printf.sprintf " AND p.key = %s" (Conn.quote key)
  in
  Conn.query_json_rows conn
    (Printf.sprintf
       "%s WHERE t.kind = 'initiative'::task_kind AND t.deleted_at IS NULL%s \
        ORDER BY t.ref) x"
       task_select project_clause)
  |> Lwt_result.map (List.map Repo_task.of_json)

(** Работы, реализующие цель: связь [implements] идёт от работы к цели. *)
let implementing conn ~goal_id : (Task.t list, string) result Lwt.t =
  match Conn.uuid_literal goal_id with
  | None -> Lwt_result.lift (Ok [])
  | Some literal ->
      Conn.query_json_rows conn
        (Printf.sprintf
           "%s WHERE t.id IN (SELECT l.from_id FROM task_link l \
             WHERE l.to_id = %s AND l.kind = 'implements') \
            AND t.deleted_at IS NULL ORDER BY t.ref) x"
           task_select literal)
      |> Lwt_result.map (List.map Repo_task.of_json)

(** Сколько работ цели ещё открыто: цель закрывают после работ (ADR §4.2). *)
let open_implementing_count conn ~goal_id : (int, string) result Lwt.t =
  match Conn.uuid_literal goal_id with
  | None -> Lwt_result.lift (Ok 0)
  | Some literal ->
      Conn.query_int64s conn
        (Printf.sprintf
           "SELECT count(*) FROM task_link l JOIN task t ON t.id = l.from_id \
            WHERE l.to_id = %s AND l.kind = 'implements' AND t.deleted_at IS NULL \
            AND t.status NOT IN ('done','cancelled')"
           literal)
      |> Lwt_result.map (fun counts ->
             match counts with [] -> 0 | count :: _ -> Int64.to_int count)

(** Открытые блокеры пути: задачи, которые мешают работам цели.

    Ребро блокировки записано с двух сторон ([blocks] и [blocked_by] — одно
    отношение), поэтому путь собирается из обоих обозначений. *)
let blockers conn ~goal_id : (Task.t list, string) result Lwt.t =
  match Conn.uuid_literal goal_id with
  | None -> Lwt_result.lift (Ok [])
  | Some literal ->
      Conn.query_json_rows conn
        (Printf.sprintf
           "%s WHERE t.id IN ( \
              SELECT b.from_id FROM task_link b \
                JOIN task_link i ON i.from_id = b.to_id AND i.kind = 'implements' \
               WHERE b.kind = 'blocks' AND i.to_id = %s \
              UNION \
              SELECT b.to_id FROM task_link b \
                JOIN task_link i ON i.from_id = b.from_id AND i.kind = 'implements' \
               WHERE b.kind = 'blocked_by' AND i.to_id = %s) \
            AND t.deleted_at IS NULL AND t.status NOT IN ('done','cancelled') \
            ORDER BY t.ref) x"
           task_select literal literal)
      |> Lwt_result.map (List.map Repo_task.of_json)
