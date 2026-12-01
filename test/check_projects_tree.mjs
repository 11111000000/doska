// Проверка дерева проектов: сборка дерева и разметка экрана.
//
// Фикстура вместо живой базы: проверка должна падать от формы дерева,
// а не от данных трекера. Разметка собирается настоящим экраном —
// «проекты видны» означает, что в разметке есть проект, цель и работа.

import assert from "node:assert/strict";
import { buildProjectTree } from "../frontend/packages/core/dist/src/logic/tree.js";
import { renderProjects } from "../frontend/apps/web/dist/projects-view.js";

const task = (ref, extra = {}) => ({
  ref,
  id: ref,
  title: `Задача ${ref}`,
  description: "",
  status: "todo",
  kind: "task",
  priority: "p2",
  project: null,
  parent_id: null,
  assignee_id: null,
  assignee: null,
  requester_id: null,
  reporter_id: null,
  due_at: null,
  labels: [],
  source: null,
  source_ref: null,
  blocked_reason: null,
  question: null,
  asked_to_id: null,
  asked_to: null,
  answer: null,
  answered_at: null,
  version: 1,
  created_at: "2026-12-01T00:00:00Z",
  updated_at: "2026-12-01T00:00:00Z",
  started_at: null,
  completed_at: null,
  ...extra,
});

const project = { id: "p1", key: "doska", name: "Doska", autonomy: "human_gate" };

const goal = task("DSK-1", { kind: "initiative", project: "doska", title: "Цель" });
const work = task("DSK-2", { project: "doska", assignee_id: "a1", assignee: "Пётр" });
const child = task("DSK-3", { project: "doska", parent_id: "DSK-2" });
const loose = task("DSK-4", { project: "doska", assignee_id: "a2", assignee: "Вася" });
const goals = [
  { goal, done: 0, total: 1, percent: 0, implementing: [work], blockers: [] },
];
const tasks = [goal, work, child, loose];

// Проект — корень, цель — ветка, работа — лист, подзадача — под работой.
const tree = buildProjectTree([project], goals, tasks, {});
assert.equal(tree.length, 1, "одна ветка проекта");
const branch = tree[0];
assert.equal(branch.key, "doska");
assert.equal(branch.goals.length, 1, "цель видна в ветке проекта");
const goalNode = branch.goals[0];
assert.equal(goalNode.children.length, 1, "работа висит под целью");
assert.equal(goalNode.children[0].task.ref, "DSK-2");
assert.equal(goalNode.children[0].children[0].task.ref, "DSK-3", "подзадача под работой");
assert.equal(branch.loose.length, 1, "работа вне целей не потеряна");
assert.equal(branch.loose[0].task.ref, "DSK-4");

// Фильтр по исполнителю отбирает работы, но рамку цели оставляет.
const byAssignee = buildProjectTree([project], goals, tasks, { assignee: "a1" });
assert.equal(byAssignee[0].goals.length, 1, "цель остаётся рамкой");
assert.deepEqual(
  byAssignee[0].goals[0].children.map((c) => c.task.ref),
  ["DSK-2"],
  "фильтр оставил только работу выбранного исполнителя",
);
assert.equal(byAssignee[0].loose.length, 0, "чужая работа отфильтрована");

// Поиск по номеру и заголовку.
const byQuery = buildProjectTree([project], goals, tasks, { query: "DSK-4" });
assert.equal(byQuery[0].loose.length, 1, "поиск нашёл задачу по номеру");

// Экран: в разметке есть проект, цель, работа и фильтры.
const stub = () => ({
  value: "",
  checked: false,
  textContent: "",
  dataset: {},
  hidden: false,
  onclick: null,
  onchange: null,
  addEventListener() {},
});
const root = {
  html: "",
  set innerHTML(value) {
    this.html = value;
  },
  get innerHTML() {
    return this.html;
  },
  querySelector: () => stub(),
  querySelectorAll: () => [],
};
renderProjects(root, {
  projects: [project],
  goals,
  tasks,
  filters: { hideClosed: true },
  collapsed: new Set(),
  note: "",
  onOpenTask() {},
  onFilters() {},
  onToggle() {},
  onRefresh() {},
});
const html = root.html;
assert.match(html, /Doska/, "в разметке есть проект");
assert.match(html, /DSK-1/, "в разметке есть цель");
assert.match(html, /DSK-2/, "в разметке есть работа");
assert.match(html, /id="tree-project"/, "есть фильтр по проекту");
assert.match(html, /id="tree-assignee"/, "есть фильтр по исполнителю");
assert.match(html, /id="tree-status"/, "есть фильтр по статусу");
assert.match(html, /id="tree-query"/, "есть поиск");
assert.match(html, /Вне целей/, "работы вне целей показаны отдельной группой");

console.log("дерево проектов: проект → цели → работы, фильтры отбирают");
