// Граф: контракт ответа и сборка узлов/рёбер.
//
// Сервер режет набор по limit; клиент обязан не рисовать рёбра, чьи
// концы не дошли. Проверка — на форме, без базы.

import test from "node:test";
import assert from "node:assert/strict";
import { graphSchema } from "../src/schemas.js";
import { buildGraph } from "../src/logic/graph.js";
import type { GraphData, Task } from "../src/types.js";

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
    created_at: "2026-12-02T00:00:00Z",
    updated_at: "2026-12-02T00:00:00Z",
    started_at: null,
    completed_at: null,
  });

const data = (tasks: Task[], links: GraphData["links"]): GraphData => ({
  tasks,
  links,
  limit: 500,
  project: null,
  truncated: false,
});

test("ответ графа разбирается по схеме", () => {
  const work = task("DSK-1");
  const goal = task("DSK-2", "initiative");
  const parsed = graphSchema.parse(
    data([work, goal], [{ from: "DSK-1", to: "DSK-2", kind: "implements" }]),
  );
  assert.equal(parsed.tasks.length, 2);
  assert.equal(parsed.links[0]?.kind, "implements");
});

test("схема роняет неизвестный вид связи", () => {
  const work = task("DSK-1");
  const goal = task("DSK-2", "initiative");
  assert.equal(
    graphSchema.safeParse(data([work, goal], [{ from: "DSK-1", to: "DSK-2", kind: "causes" as never }]))
      .success,
    false,
  );
});

test("ребро с чужим концом не рисуется", () => {
  const work = task("DSK-1");
  const goal = task("DSK-2", "initiative");
  const graph = buildGraph(
    data([work, goal], [
      { from: "DSK-1", to: "DSK-2", kind: "implements" },
      { from: "DSK-1", to: "DSK-99", kind: "blocks" },
    ]),
  );
  assert.equal(graph.nodes.length, 2);
  assert.equal(graph.edges.length, 1, "усечённое ребро выброшено");
  assert.equal(graph.nodes[0]?.degree, 1);
  assert.equal(graph.nodes[1]?.degree, 1);
});

test("степень узла считает оба конца", () => {
  const a = task("DSK-1");
  const b = task("DSK-2");
  const c = task("DSK-3");
  const graph = buildGraph(
    data([a, b, c], [
      { from: "DSK-2", to: "DSK-1", kind: "blocks" },
      { from: "DSK-3", to: "DSK-1", kind: "relates_to" },
    ]),
  );
  const center = graph.nodes.find((node) => node.task.ref === "DSK-1");
  assert.equal(center?.degree, 2);
});
