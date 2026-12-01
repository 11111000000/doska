// Дерево проектов: проект → цели → работы.
//
// В домене doska две иерархии, и дерево их не смешивает:
//   • parent_id — декомпозиция обязательства («родителя закрывают после детей»);
//   • implements — путь к цели (работа ведёт к цели).
//
// Проект — рамка: у задачи свой project_id, но работа, ведущая к цели,
// принадлежит проекту цели — иначе она была бы показана дважды.
//
// Дерево — проекция фактов, а не своё состояние: прогресс цели и её
// блокеры считает сервер (ADR §6.1), клиент только складывает факты в вид.

import type { GoalItem, Project, Task, TaskStatus } from "../types.js";

/** Закрытые задачи: они не в счёте прогресса и не в открытых работах. */
const CLOSED: ReadonlySet<string> = new Set(["done", "cancelled"]);

export interface TreeFilters {
  /** Ключ проекта: пусто — все проекты. */
  project?: string;
  /** Идентификатор исполнителя. */
  assignee?: string;
  status?: TaskStatus;
  kind?: Task["kind"];
  priority?: Task["priority"];
  label?: string;
  /** Поиск по номеру и заголовку. */
  query?: string;
  /** Скрывать закрытые. */
  hideClosed?: boolean;
}

export interface GoalProgress {
  /** Закрытые работы. */
  done: number;
  /** Работы в пути. */
  total: number;
  /** Процент выполнения. */
  percent: number;
}

export interface TreeNode {
  task: Task;
  /** Дети: декомпозиция (parent_id) и работы цели. */
  children: TreeNode[];
  /** Прогресс цели — считает сервер. */
  progress?: GoalProgress;
  /** Открытые блокеры пути цели — считает сервер. */
  blockers?: Task[];
}

export interface ProjectBranch {
  /** Ключ проекта; пустая строка — ветка «без проекта». */
  key: string;
  /** Проект; null у ветки «без проекта». */
  project: Project | null;
  /** Цели проекта с их работами. */
  goals: TreeNode[];
  /** Работы, не связанные ни с одной целью. */
  loose: TreeNode[];
  counts: {
    /** Цели в ветке. */
    goals: number;
    /** Работы в ветке (без целей). */
    works: number;
    /** Открытые работы. */
    open: number;
  };
}

interface BranchAcc {
  key: string;
  project: Project | null;
  goals: TreeNode[];
  loose: TreeNode[];
}

interface Filtered {
  /** Узлы, прошедшие фильтр. */
  kept: TreeNode[];
  /** Подходящие дети узлов, которые фильтр отбросил: они всплывают выше. */
  lifted: TreeNode[];
}

/** Отвечает ли задача фильтру. Пустой фильтр отвечает всем. */
export function matchesFilters(task: Task, filters: TreeFilters): boolean {
  if (filters.hideClosed === true && CLOSED.has(task.status)) return false;
  if (filters.assignee !== undefined && task.assignee_id !== filters.assignee) return false;
  if (filters.status !== undefined && task.status !== filters.status) return false;
  if (filters.kind !== undefined && task.kind !== filters.kind) return false;
  if (filters.priority !== undefined && task.priority !== filters.priority) return false;
  if (filters.label !== undefined && !task.labels.includes(filters.label)) return false;
  if (filters.query !== undefined) {
    const needle = filters.query.trim().toLowerCase();
    if (needle !== "") {
      const haystack = `${task.ref} ${task.title}`.toLowerCase();
      if (!haystack.includes(needle)) return false;
    }
  }
  return true;
}

/** Работы под фильтром: неподходящий узел не прячет подходящих детей. */
function filterLevel(nodes: TreeNode[], matches: (task: Task) => boolean): Filtered {
  const kept: TreeNode[] = [];
  const lifted: TreeNode[] = [];
  for (const node of nodes) {
    const children = filterLevel(node.children, matches);
    if (matches(node.task)) {
      kept.push({ ...node, children: children.kept });
      lifted.push(...children.lifted);
    } else {
      lifted.push(...children.kept, ...children.lifted);
    }
  }
  return { kept, lifted };
}

/** Цели под фильтром: цель — это рамка, поэтому открытая цель остаётся,
    если хоть одна её работа подходит. Закрытая цель при «скрыть закрытые»
    уходит целиком, а её открытые работы всплывают в корень ветки. */
function filterGoals(
  goals: TreeNode[],
  filters: TreeFilters,
): { goals: TreeNode[]; lifted: TreeNode[] } {
  const kept: TreeNode[] = [];
  const lifted: TreeNode[] = [];
  for (const goal of goals) {
    const works = filterLevel(goal.children, (task) => matchesFilters(task, filters));
    const hiddenClosed = filters.hideClosed === true && CLOSED.has(goal.task.status);
    if (!hiddenClosed && (matchesFilters(goal.task, filters) || works.kept.length > 0)) {
      kept.push({ ...goal, children: works.kept });
      lifted.push(...works.lifted);
    } else {
      lifted.push(...works.kept, ...works.lifted);
    }
  }
  return { goals: kept, lifted };
}

/** Счётчики ветки: работы и открытые работы под целями и вне их. */
function countWorks(nodes: TreeNode[]): { works: number; open: number } {
  let works = 0;
  let open = 0;
  for (const node of nodes) {
    works += 1;
    if (!CLOSED.has(node.task.status)) open += 1;
    const nested = countWorks(node.children);
    works += nested.works;
    open += nested.open;
  }
  return { works, open };
}

/** Порядок детей: сначала срочное, потом по номеру — предсказуемо. */
const PRIORITY_ORDER: Record<Task["priority"], number> = { p0: 0, p1: 1, p2: 2, p3: 3 };

function sortNodes(nodes: TreeNode[]): TreeNode[] {
  return [...nodes].sort((a, b) => {
    const byPriority = PRIORITY_ORDER[a.task.priority] - PRIORITY_ORDER[b.task.priority];
    if (byPriority !== 0) return byPriority;
    return a.task.ref.localeCompare(b.task.ref, "ru");
  });
}

/**
    Дерево проектов по фактам.

    Проекты — корень, цели — их ветки, работы — листья. Работа без цели
    лежит в ветке проекта отдельной группой: иначе часть обязательств была
    бы не видна.
 */
export function buildProjectTree(
  projects: Project[],
  goals: GoalItem[],
  tasks: Task[],
  filters: TreeFilters = {},
): ProjectBranch[] {
  const projectByKey = new Map<string, Project>();
  for (const project of projects) projectByKey.set(project.key, project);

  const nodes = new Map<string, TreeNode>();
  const goalNodes = new Map<string, TreeNode>();
  /** Работа → цели, которым она ведёт (связь implements). */
  const goalOfWork = new Map<string, TreeNode[]>();
  /** Узел → ветка проекта. */
  const branchOfNode = new Map<string, string>();

  for (const item of goals) {
    const node: TreeNode = {
      task: item.goal,
      children: [],
      progress: { done: item.done, total: item.total, percent: item.percent },
      blockers: item.blockers,
    };
    nodes.set(item.goal.id, node);
    goalNodes.set(item.goal.id, node);
    branchOfNode.set(item.goal.id, item.goal.project ?? "");
  }

  for (const item of goals) {
    const goalNode = goalNodes.get(item.goal.id);
    if (goalNode === undefined) continue;
    for (const work of item.implementing) {
      const known = goalOfWork.get(work.id);
      if (known === undefined) goalOfWork.set(work.id, [goalNode]);
      else known.push(goalNode);
      if (!nodes.has(work.id)) nodes.set(work.id, { task: work, children: [] });
    }
  }

  // Цель, которой нет в ответе /goals, всё равно цель: корень ветки.
  for (const task of tasks) {
    if (nodes.has(task.id)) continue;
    const node: TreeNode = { task, children: [] };
    nodes.set(task.id, node);
    if (task.kind === "initiative") {
      goalNodes.set(task.id, node);
      branchOfNode.set(task.id, task.project ?? "");
    } else {
      branchOfNode.set(task.id, task.project ?? "");
    }
  }

  const acc = new Map<string, BranchAcc>();
  const branchAcc = (key: string): BranchAcc => {
    const existing = acc.get(key);
    if (existing !== undefined) return existing;
    const created: BranchAcc = { key, project: projectByKey.get(key) ?? null, goals: [], loose: [] };
    acc.set(key, created);
    return created;
  };

  // Проект без задач — тоже факт: без него ветка исчезла бы из списка,
  // и «проекты» перестали бы быть видны.
  for (const project of projects) branchAcc(project.key);

  for (const [id, node] of goalNodes) {
    branchAcc(branchOfNode.get(id) ?? node.task.project ?? "").goals.push(node);
  }

  // Декомпозиция важнее «корзины»: ребёнок живёт под родителем, даже если
  // родитель — работа другой цели. Иначе структура обязательств рассыпается.
  for (const [id, node] of nodes) {
    if (goalNodes.has(id)) continue;
    const parentId = node.task.parent_id;
    const parent = parentId === null ? undefined : nodes.get(parentId);
    if (parent !== undefined && parent !== node) {
      parent.children.push(node);
      continue;
    }
    const goals = goalOfWork.get(id);
    if (goals !== undefined && goals.length > 0) {
      for (const goal of goals) goal.children.push(node);
      continue;
    }
    branchAcc(branchOfNode.get(id) ?? node.task.project ?? "").loose.push(node);
  }

  const matches = (task: Task): boolean => matchesFilters(task, filters);
  const branches: ProjectBranch[] = [];
  for (const a of acc.values()) {
    const filteredGoals = filterGoals(a.goals, filters);
    const filteredLoose = filterLevel(a.loose, matches);
    const loose = [...filteredLoose.kept, ...filteredLoose.lifted, ...filteredGoals.lifted];
    const goals = filteredGoals.goals.map((goal) => ({ ...goal, children: sortNodes(goal.children) }));
    const looseSorted = sortNodes(loose);
    const underGoals = countWorks(goals.flatMap((goal) => goal.children));
    const outsideGoals = countWorks(looseSorted);
    branches.push({
      key: a.key,
      project: a.project,
      goals,
      loose: looseSorted,
      counts: {
        goals: goals.length,
        works: underGoals.works + outsideGoals.works,
        open: underGoals.open + outsideGoals.open,
      },
    });
  }

  const wanted = filters.project;
  const visible = wanted === undefined ? branches : branches.filter((b) => b.key === wanted);
  return visible.sort((a, b) => {
    if (a.key === "") return 1;
    if (b.key === "") return -1;
    return a.key.localeCompare(b.key, "ru");
  });
}

/** Исполнители, которых видно в дереве: подпись — имя, значение — id. */
export function assigneesOf(tasks: Task[]): Array<{ id: string; name: string }> {
  const names = new Map<string, string>();
  for (const task of tasks) {
    if (task.assignee_id === null) continue;
    if (!names.has(task.assignee_id)) names.set(task.assignee_id, task.assignee ?? task.assignee_id);
  }
  return [...names.entries()]
    .map(([id, name]) => ({ id, name }))
    .sort((a, b) => a.name.localeCompare(b.name, "ru"));
}

/** Метки, которые встречаются в дереве. */
export function labelsOf(tasks: Task[]): string[] {
  const labels = new Set<string>();
  for (const task of tasks) for (const label of task.labels) labels.add(label);
  return [...labels].sort((a, b) => a.localeCompare(b, "ru"));
}
