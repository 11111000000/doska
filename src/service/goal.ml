(** Цели и прогресс к ним.

    Цель — задача вида [Task.Initiative]. Работы, ведущие к цели, связаны с
    ней связью [implements] (работа → цель), поэтому:

    - прогресс цели — доля закрытых работ среди работ, реализующих цель;
      отменённые работы в знаменатель не входят: они не часть пути;
    - путь — рёбра блокировок: открытые задачи, которые мешают работам цели
      (связь [blocks]/[blocked_by]).

    Правил здесь нет: правило приёмки цели живёт в домене
    ([Rules.check_goal_closed]), число считает владелец факта (репозиторий). *)

open Domain

let ( let* ) t f = Lwt.bind t f

(** Связка для result-промисов: успешное значение разбирается в ветке. *)
let ( let*! ) (r : ('a, string) result Lwt.t) (f : 'a -> ('b, string) result Lwt.t) :
    ('b, string) result Lwt.t =
  Lwt.bind r (fun v ->
      match v with
      | Ok x -> f x
      | Error e -> Lwt_result.lift (Error e))

type t = {
  goal : Task.t;
  (** Работы, реализующие цель. *)
  implementing : Task.t list;
  (** Закрытые работы. *)
  done_count : int;
  (** Работы в пути (отменённые не в счёт). *)
  total : int;
  (** Процент выполнения: 0…100. *)
  percent : int;
  (** Открытые блокеры пути: из-за них цель сейчас недостижима. *)
  blockers : Task.t list;
}

(** Процент выполнения: путь без работ — ноль, а не деление на ноль. *)
let percent_of ~closed ~total = if total <= 0 then 0 else (closed * 100) / total

let count_of tasks ~status =
  List.fold_left
    (fun acc (task : Task.t) ->
      match task.Task.status with
      | s when s = status -> acc + 1
      | _ -> acc)
    0 tasks

let one conn (goal : Task.t) : (t, string) result Lwt.t =
  let*! implementing = Db.Repo_goal.implementing conn ~goal_id:goal.Task.id in
  let*! blockers = Db.Repo_goal.blockers conn ~goal_id:goal.Task.id in
  let counted = List.filter (fun (t : Task.t) -> t.Task.status <> Status.Cancelled) implementing in
  let done_count = count_of counted ~status:Status.Done in
  let total = List.length counted in
  Lwt_result.lift
    (Ok
       {
         goal;
         implementing;
         done_count;
         total;
         percent = percent_of ~closed:done_count ~total;
         blockers;
       })

(** Список целей с прогрессом. Пусто — не ошибка: целей может не быть. *)
let list conn ~project_key : (t list, Failure.t) result Lwt.t =
  Db.Conn.with_transaction conn (fun () ->
      let*! goals = Db.Repo_goal.goals conn ~project_key in
      (* Цели читаются по очереди: каждая тянет за собой свои работы и
         блокеры, и все числа должны ответить на один вопрос «а когда?» —
         поэтому сборка идёт внутри одной транзакции. *)
      let rec collect acc = function
        | [] -> Lwt_result.lift (Ok acc)
        | goal :: rest ->
            let*! one = one conn goal in
            collect (acc @ [ one ]) rest
      in
      collect [] goals)
  |> Lwt_result.map_error (fun e -> Failure.Storage { message = e })
