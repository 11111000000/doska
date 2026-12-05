// Проверка экрана «Граф»: контракт между экраном и D3.
//
// Настоящий D3 в node не рисует — нужен документ. Библиотека подменена
// цепочкой: проверяется не красота раскладки, а то, что экран отдал D3
// узел холста, узлы и рёбра, и нарисовал легенду и предупреждение об
// усечении. Рёбра без узлов ловит ядро (core/test/graph.test.ts), а
// форму рёбер — этот тест: d3.forceLink разрешает связи по source/target,
// и ребро с from/to вместо них роняет симуляцию с «node not found».

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] ?? "dist");
const copy = fs.mkdtempSync("/tmp/doska-graph-");
const vendored = path.join(copy, "vendor", "zod", "index.js");

const walk = (dir) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(path.join(dir, entry.name)) : [path.join(dir, entry.name)],
  );

for (const file of walk(root)) {
  const target = path.join(copy, path.relative(root, file));
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(
    target,
    fs.readFileSync(file, "utf8").replace(/from\s+"zod"/g, `from "${vendored}"`),
  );
}

const calls = [];
let linkEdges = null;

/** Бесконечная цепочка: любой метод зовётся и возвращает себя же.
    Силовые настройки D3 вызываются по разу в произвольном порядке —
    проверке важен факт вызова, а не порядок. */
const endless = new Proxy(function () {}, {
  get: (_target, prop) => {
    if (prop === Symbol.toPrimitive) return () => 0;
    return endless;
  },
  apply: () => endless,
});

const makeNode = (id = "") => ({ id, tagName: "div" });

const makeSelection = (data = []) => {
  const selection = {
    selectAll(selector) {
      calls.push({ method: "selectAll", selector });
      return makeSelection([]);
    },
    data(values) {
      calls.push({ method: "data", length: values.length });
      selection._data = values;
      return selection;
    },
    join(tag) {
      calls.push({ method: "join", tag });
      return selection;
    },
    append(tag) {
      calls.push({ method: "append", tag });
      return makeSelection([]);
    },
    attr(name) {
      calls.push({ method: "attr", name });
      return selection;
    },
    text() {
      calls.push({ method: "text" });
      return selection;
    },
    remove() {
      calls.push({ method: "remove" });
      return selection;
    },
    on(name) {
      calls.push({ method: "on", name });
      return selection;
    },
    call(callback) {
      callback(selection);
      return selection;
    },
    _data: data,
  };
  return selection;
};

const fakeD3 = {
  select(node) {
    calls.push({ method: "select", node });
    return makeSelection([]);
  },
  forceSimulation(nodes) {
    calls.push({ method: "forceSimulation", nodes: nodes.length });
    return endless;
  },
  forceLink(edges) {
    calls.push({ method: "forceLink", edges: edges.length });
    linkEdges = edges;
    return endless;
  },
  forceManyBody: () => endless,
  forceCenter: () => endless,
  forceCollide: () => endless,
  drag: () => endless,
};

globalThis.window = { d3: fakeD3 };

const nodesById = new Map();
const rootNode = {
  innerHTML: "",
  clientWidth: 900,
  querySelector(selector) {
    if (!nodesById.has(selector)) nodesById.set(selector, makeNode(selector));
    return nodesById.get(selector);
  },
};

const task = (ref, extra = {}) => ({
  ref,
  id: ref,
  title: `Задача ${ref}`,
  description: "",
  status: "in_progress",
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
  created_at: "2026-12-02T00:00:00Z",
  updated_at: "2026-12-02T00:00:00Z",
  started_at: null,
  completed_at: null,
  ...extra,
});

const goal = task("DSK-1", { kind: "initiative", title: "Цель" });
const work = task("DSK-2");
const blocked = task("DSK-3", { status: "blocked" });

const data = {
  tasks: [goal, work, blocked],
  links: [
    { from: "DSK-2", to: "DSK-1", kind: "implements" },
    { from: "DSK-3", to: "DSK-2", kind: "blocked_by" },
  ],
  limit: 2,
  project: null,
  truncated: true,
};

const { renderGraph } = await import(path.join(copy, "graph-view.js"));

renderGraph(rootNode, {
  data,
  projects: [{ id: "p1", key: "doska", name: "Doska", autonomy: "human_gate" }],
  project: "",
  onOpenTask() {},
  onProject() {},
  onRefresh() {},
});

const selected = calls.filter((call) => call.method === "select").map((call) => call.node.id);
assert.ok(
  selected.includes("#graph-canvas"),
  `экран не отдал D3 узел холста: ${selected.join(", ")}`,
);
assert.ok(
  calls.some((call) => call.method === "forceSimulation" && call.nodes === 3),
  "силовая симуляция получила не все узлы",
);
assert.ok(
  calls.some((call) => call.method === "forceLink" && call.edges === 2),
  "силовая связка получила не все рёбра",
);
assert.ok(
  linkEdges !== null && linkEdges.every((edge) =>
    typeof edge.source === "string" &&
    typeof edge.target === "string" &&
    (edge.source === "DSK-2" || edge.source === "DSK-3") &&
    (edge.target === "DSK-1" || edge.target === "DSK-2"),
  ),
  "рёбра пришли в d3.forceLink без полей source/target — симуляция упадёт",
);
assert.ok(
  calls.some((call) => call.method === "append" && call.tag === "g"),
  "экран ничего не нарисовал в холсте",
);
assert.match(
  rootNode.innerHTML,
  /показана часть/,
  "усечение набора не объявлено на экране",
);
assert.match(rootNode.innerHTML, /реализует/, "видов связей нет в легенде");
assert.match(rootNode.innerHTML, /data-screen|все проекты/, "фильтр проекта не на месте");

console.log("экран графа отдаёт D3 холст, узлы и рёбра, легенду и усечение");
