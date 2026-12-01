// Дерево проектов: проект → цели → работы.
//
// Дерево — проекция фактов, поэтому проверяем именно проекцию: цель с
// работами, декомпозиция по parent_id, работы вне целей и фильтры.

import test from "node:test";
import assert from "node:assert/strict";
import { assigneesOf, buildProjectTree, labelsOf, matchesFilters } from "../src/logic/tree.js";
import type { GoalItem, Project, Task } from "../src/types.js";

const task = (ref: string, extra: Partial<Task> = {}): Task =>
  ({
    ref,
    id: ref,
    title: ref,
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
  }) as Task;

const project = (key: string, name: string): Project =>
  ({ id: `id-${key}`, key, name, autonomy: "human_gate" }) as Project;

const goalItem = (goal: Task, implementing: Task[]): GoalItem =>
  ({
    goal,
    done: implementing.filter((t) => t.status === "done").length,
    total: implementing.length,
    percent: implementing.length === 0 ? 0 : Math.round((implementing.filter((t) => t.status === "done").length * 100) / implementing.length),
    implementing,
    blockers: [],
  }) as GoalItem;

test("проект — корень, цель — ветка, работа — лист", () => {
  const goal = task("DSK-1", { kind: "initiative", project: "doska" });
  const work = task("DSK-2", { project: "doska" });
  const tree = buildProjectTree(
    [project("doska", "Doska")],
    [goalItem(goal, [work])],
    [goal, work],
  );
  assert.equal(tree.length, 1);
  const branch = tree[0];
  assert.ok(branch);
  assert.equal(branch.key, "doska");
  assert.equal(branch.goals.length, 1);
  const goalNode = branch.goals[0];
  assert.ok(goalNode);
  assert.equal(goalNode.task.ref, "DSK-1");
  assert.equal(goalNode.progress?.percent, 0);
  assert.equal(goalNode.children.length, 1);
  assert.equal(goalNode.children[0]?.task.ref, "DSK-2");
  assert.equal(branch.loose.length, 0);
  assert.equal(branch.counts.goals, 1);
  assert.equal(branch.counts.works, 1);
  assert.equal(branch.counts.open, 1);
});

test("работа без цели лежит в ветке проекта отдельной группой", () => {
  const loose = task("DSK-9", { project: "doska" });
  const tree = buildProjectTree([project("doska", "Doska")], [], [loose]);
  const branch = tree[0];
  assert.ok(branch);
  assert.equal(branch.goals.length, 0);
  assert.equal(branch.loose.length, 1);
  assert.equal(branch.loose[0]?.task.ref, "DSK-9");
});

test("задача без проекта не пропадает: у неё своя ветка", () => {
  const orphan = task("DSK-9", { project: null });
  const tree = buildProjectTree([], [], [orphan]);
  assert.equal(tree.length, 1);
  const branch = tree[0];
  assert.ok(branch);
  assert.equal(branch.key, "");
  assert.equal(branch.project, null);
  assert.equal(branch.loose.length, 1);
});

test("декомпозиция: подзадача живёт под родителем", () => {
  const goal = task("DSK-1", { kind: "initiative", project: "doska" });
  const work = task("DSK-2", { project: "doska" });
  const child = task("DSK-3", { project: "doska", parent_id: "DSK-2" });
  const tree = buildProjectTree(
    [project("doska", "Doska")],
    [goalItem(goal, [work])],
    [goal, work, child],
  );
  const goalNode = tree[0]?.goals[0];
  assert.ok(goalNode);
  const workNode = goalNode.children[0];
  assert.ok(workNode);
  assert.equal(workNode.task.ref, "DSK-2");
  assert.equal(workNode.children.length, 1);
  assert.equal(workNode.children[0]?.task.ref, "DSK-3");
});

test("фильтр по исполнителю оставляет цель как рамку", () => {
  const goal = task("DSK-1", { kind: "initiative", project: "doska" });
  const mine = task("DSK-2", { project: "doska", assignee_id: "a1", assignee: "Пётр" });
  const other = task("DSK-3", { project: "doska", assignee_id: "a2", assignee: "Вася" });
  const tree = buildProjectTree(
    [project("doska", "Doska")],
    [goalItem(goal, [mine, other])],
    [goal, mine, other],
    { assignee: "a1" },
  );
  const goalNode = tree[0]?.goals[0];
  assert.ok(goalNode);
  assert.equal(goalNode.children.length, 1);
  assert.equal(goalNode.children[0]?.task.ref, "DSK-2");
  assert.equal(tree[0]?.counts.open, 1);
});

test("фильтр по статусу убирает закрытые работы, а «скрыть закрытые» — и их", () => {
  const goal = task("DSK-1", { kind: "initiative", project: "doska" });
  const open = task("DSK-2", { project: "doska", status: "in_progress" });
  const closed = task("DSK-3", { project: "doska", status: "done" });
  const tree = buildProjectTree(
    [project("doska", "Doska")],
    [goalItem(goal, [open, closed])],
    [goal, open, closed],
    { hideClosed: true },
  );
  const goalNode = tree[0]?.goals[0];
  assert.ok(goalNode);
  assert.deepEqual(
    goalNode.children.map((c) => c.task.ref),
    ["DSK-2"],
  );
  assert.equal(tree[0]?.counts.works, 1);
});

test("цель, чьи работы не подошли, уходит, а её работы всплывают в корень", () => {
  const goal = task("DSK-1", { kind: "initiative", project: "doska", status: "done" });
  const work = task("DSK-2", { project: "doska", status: "todo" });
  const tree = buildProjectTree(
    [project("doska", "Doska")],
    [goalItem(goal, [work])],
    [goal, work],
    { hideClosed: true },
  );
  const branch = tree[0];
  assert.ok(branch);
  assert.equal(branch.goals.length, 0);
  assert.equal(branch.loose.length, 1);
  assert.equal(branch.loose[0]?.task.ref, "DSK-2");
});

test("поиск ищет по номеру и заголовку", () => {
  const work = task("DSK-42", { title: "Починить дерево", project: "doska" });
  const other = task("DSK-43", { title: "Другое", project: "doska" });
  assert.equal(matchesFilters(work, { query: "dsk-42" }), true);
  assert.equal(matchesFilters(work, { query: "дерево" }), true);
  assert.equal(matchesFilters(other, { query: "дерево" }), false);
});

test("фильтр по проекту оставляет одну ветку", () => {
  const a = task("DSK-1", { project: "doska" });
  const b = task("DSK-2", { project: "paseo" });
  const tree = buildProjectTree(
    [project("doska", "Doska"), project("paseo", "Paseo")],
    [],
    [a, b],
    { project: "paseo" },
  );
  assert.equal(tree.length, 1);
  assert.equal(tree[0]?.key, "paseo");
});

test("исполнители и метки собираются из дерева", () => {
  const tasks = [
    task("DSK-1", { assignee_id: "a1", assignee: "Пётр", labels: ["веб"] }),
    task("DSK-2", { assignee_id: "a2", assignee: "Вася", labels: ["бд"] }),
    task("DSK-3", { assignee_id: null }),
  ];
  assert.deepEqual(assigneesOf(tasks), [
    { id: "a2", name: "Вася" },
    { id: "a1", name: "Пётр" },
  ]);
  assert.deepEqual(labelsOf(tasks), ["бд", "веб"]);
});
