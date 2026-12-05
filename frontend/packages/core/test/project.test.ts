// Борт проекта: метрики и группы фокуса — проекция фактов, не суждение.

import test from "node:test";
import assert from "node:assert/strict";
import { focusGroups, projectMetrics } from "../src/logic/project.js";
import type { Task } from "../src/types.js";

const NOW = new Date("2026-12-05T12:00:00Z");

const task = (fields: Partial<Task>): Task => ({
  ref: "DSK-1",
  id: "u1",
  title: "задача",
  description: "",
  status: "todo",
  kind: "task",
  priority: "p2",
  project: "doska",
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
  created_at: "2026-11-20T00:00:00Z",
  updated_at: "2026-11-20T00:00:00Z",
  started_at: null,
  completed_at: null,
  ...fields,
});

test("метрики считают открытые задачи и просрочку", () => {
  const tasks = [
    task({ ref: "DSK-1", status: "in_progress", assignee_id: "a1" }),
    task({ ref: "DSK-2", status: "blocked", due_at: "2026-12-01T00:00:00Z" }),
    task({ ref: "DSK-3", status: "needs_input", due_at: "2026-12-10T00:00:00Z" }),
    task({ ref: "DSK-4", status: "in_review" }),
    task({ ref: "DSK-5", status: "todo" }),
    task({ ref: "DSK-6", status: "done" }),
    task({ ref: "DSK-7", status: "cancelled", due_at: "2026-11-01T00:00:00Z" }),
  ];
  const metrics = projectMetrics(tasks, NOW);
  assert.equal(metrics.open, 5);
  assert.equal(metrics.in_progress, 1);
  assert.equal(metrics.blocked, 1);
  assert.equal(metrics.needs_input, 1);
  assert.equal(metrics.in_review, 1);
  assert.equal(metrics.unassigned, 4, "DSK-1 назначен, остальные — нет");
  assert.equal(metrics.overdue, 1, "просрочен только DSK-2");
});

test("фокус идёт блок → работа → ответ → приёмка, внутри — приоритет и срок", () => {
  const tasks = [
    task({ ref: "DSK-10", status: "in_progress", priority: "p2" }),
    task({ ref: "DSK-11", status: "in_progress", priority: "p0" }),
    task({ ref: "DSK-12", status: "blocked", priority: "p3" }),
    task({ ref: "DSK-13", status: "needs_input" }),
    task({ ref: "DSK-14", status: "in_review" }),
    task({ ref: "DSK-15", status: "todo" }),
    task({ ref: "DSK-16", status: "done" }),
  ];
  const groups = focusGroups(tasks);
  assert.deepEqual(
    groups.map((group) => group.status),
    ["blocked", "in_progress", "needs_input", "in_review"],
  );
  const byStatus = Object.fromEntries(groups.map((group) => [group.status, group.tasks]));
  assert.deepEqual(
    byStatus.blocked?.map((t) => t.ref),
    ["DSK-12"],
  );
  assert.deepEqual(
    byStatus.in_progress?.map((t) => t.ref),
    ["DSK-11", "DSK-10"],
    "p0 важнее p2",
  );
  assert.equal(byStatus.needs_input?.length, 1);
  assert.equal(byStatus.in_review?.length, 1);
});

test("в фокус не попадают закрытые и backlog-задачи", () => {
  const tasks = [
    task({ ref: "DSK-1", status: "backlog" }),
    task({ ref: "DSK-2", status: "done" }),
    task({ ref: "DSK-3", status: "cancelled" }),
  ];
  for (const group of focusGroups(tasks)) {
    assert.equal(group.tasks.length, 0, `группа ${group.status} должна быть пуста`);
  }
});
