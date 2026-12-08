// Борт проекта: метрики статуса и фокус внимания.
//
// Обязательство борта — ответить одним взглядом на три вопроса: где
// проект, что перекрыто и что движется. Числа — проекция фактов из
// GET /tasks?project=: экран складывает один ответ в вид и не считает
// на сервере ничего заново. Отметка «сейчас» приходит параметром —
// так проверка просрочки остаётся чистой функцией.

import { is_open, type Task, type TaskPriority, type TaskStatus } from "../types.js";

/** Статусы внимания: блок важнее работы, ответ и приёмка — после. */
export const FOCUS_STATUSES = ["blocked", "in_progress", "needs_input", "in_review"] as const;
export type FocusStatus = (typeof FOCUS_STATUSES)[number];

export interface ProjectMetrics {
  /** Открытые задачи: всё, что не done и не cancelled. */
  open: number;
  in_progress: number;
  blocked: number;
  needs_input: number;
  in_review: number;
  /** Открытые без исполнителя: их некому спросить. */
  unassigned: number;
  /** Открытые с прошедшим сроком. */
  overdue: number;
}

export interface FocusGroup {
  status: FocusStatus;
  tasks: Task[];
}

const priorityRank = (priority: TaskPriority): number =>
  ["p0", "p1", "p2", "p3"].indexOf(priority);

/** Порядок внутри группы фокуса: приоритет, затем срок, затем номер. */
const compareTasks = (a: Task, b: Task): number => {
  const byPriority = priorityRank(a.priority) - priorityRank(b.priority);
  if (byPriority !== 0) return byPriority;
  const byDue = (a.due_at ?? "").localeCompare(b.due_at ?? "");
  if (byDue !== 0) return byDue;
  return a.ref.localeCompare(b.ref);
};

const isOverdue = (task: Task, now: Date): boolean => {
  if (task.due_at === null) return false;
  const due = new Date(task.due_at).getTime();
  return !Number.isNaN(due) && due < now.getTime();
};

const countBy = (tasks: Task[], status: TaskStatus): number =>
  tasks.filter((task) => task.status === status && is_open(task.status)).length;

/** Сводка статуса проекта по открытым задачам. */
export function projectMetrics(tasks: Task[], now: Date = new Date()): ProjectMetrics {
  const open = tasks.filter((task) => is_open(task.status));
  return {
    open: open.length,
    in_progress: countBy(tasks, "in_progress"),
    blocked: countBy(tasks, "blocked"),
    needs_input: countBy(tasks, "needs_input"),
    in_review: countBy(tasks, "in_review"),
    unassigned: open.filter((task) => task.assignee_id === null).length,
    overdue: open.filter((task) => isOverdue(task, now)).length,
  };
}

/** Открытые задачи по статусам внимания, порядок групп — FOCUS_STATUSES. */
export function focusGroups(tasks: Task[]): FocusGroup[] {
  return FOCUS_STATUSES.map((status) => ({
    status,
    tasks: tasks
      .filter((task) => task.status === status && is_open(task.status))
      .sort(compareTasks),
  }));
}
