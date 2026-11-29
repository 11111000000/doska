// Цели: контракт ответа и подпись вида.
//
// Прогресс цели считает сервер (ADR §6.1); клиент проверяет, что ответ
// разбирается по схеме, а не тащит в UI что попало.

import test from "node:test";
import assert from "node:assert/strict";
import { goalsSchema } from "../src/schemas.js";
import { KIND_LABELS } from "../src/i18n/ru.js";
import type { Task } from "../src/types.js";

const task = (ref: string, kind: Task["kind"] = "task"): Task =>
  ({
    ref,
    id: ref,
    title: ref,
    description: "",
    status: "todo",
    kind,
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
    created_at: "2026-11-28T00:00:00Z",
    updated_at: "2026-11-28T00:00:00Z",
    started_at: null,
    completed_at: null,
  }) as Task;

test("цель разбирается по схеме: прогресс и работы", () => {
  const parsed = goalsSchema.parse({
    items: [
      {
        goal: task("DSK-1", "initiative"),
        done: 2,
        total: 5,
        percent: 40,
        implementing: [task("DSK-2"), task("DSK-3")],
        blockers: [task("DSK-9")],
      },
    ],
  });
  assert.equal(parsed.items.length, 1);
  const item = parsed.items[0];
  assert.ok(item);
  assert.equal(item.goal.kind, "initiative");
  assert.equal(item.percent, 40);
  assert.equal(item.implementing.length, 2);
  assert.equal(item.blockers.length, 1);
});

test("вид «цель» имеет русскую подпись", () => {
  assert.equal(KIND_LABELS.initiative, "Цель");
});

test("ответ без прогресса не проходит схему", () => {
  const result = goalsSchema.safeParse({ items: [{ goal: task("DSK-1", "initiative") }] });
  assert.equal(result.success, false);
});
