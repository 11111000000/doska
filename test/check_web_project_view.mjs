// Проверка экрана «Борт проекта»: контракт между экраном, ядром и D3.
//
// D3 подменён цепочкой (настоящий в node не рисует — нужен документ):
// проверяется не раскладка, а то, что экран собрал из ответов сервера
// шапку с метриками, цели, фокус, дерево и отдал мини-графу узлы и
// рёбра в форме D3. Метрики и группы фокуса ловит ядро
// (core/test/project.test.ts).

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] ?? "dist");
const copy = fs.mkdtempSync("/tmp/doska-project-");
const vendored = path.join(copy, "vendor", "zod", "index.js");

const walkFiles = (dir) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walkFiles(path.join(dir, entry.name)) : [path.join(dir, entry.name)],
  );

for (const file of walkFiles(root)) {
  const target = path.join(copy, path.relative(root, file));
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(
    target,
    fs.readFileSync(file, "utf8").replace(/from\s+"zod"/g, `from "${vendored}"`),
  );
}

const calls = [];
let linkEdges = null;

// Бесконечная цепочка: любой метод зовётся и возвращает себя же —
// проверке важен факт вызова, а не порядок.
const endless = new Proxy(function () {}, {
  get: (_target, prop) => {
    if (prop === Symbol.toPrimitive) return () => 0;
    return endless;
  },
  apply: () => endless,
});

const makeNode = (id = "") => ({ id, tagName: "div" });

const makeSelection = () => ({
  selectAll() { return makeSelection(); },
  data(values) { calls.push({ method: "data", length: values.length }); return makeSelection(); },
  join() { return makeSelection(); },
  append(tag) { calls.push({ method: "append", tag }); return makeSelection(); },
  attr() { return makeSelection(); },
  text() { return makeSelection(); },
  remove() { return makeSelection(); },
  on() { return makeSelection(); },
  call(callback) { callback(makeSelection()); return makeSelection(); },
});

const fakeD3 = {
  select(node) {
    calls.push({ method: "select", node });
    return makeSelection();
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
  querySelectorAll() { return []; },
};

const task = (ref, extra = {}) => ({
  ref,
  id: ref,
  title: `Задача ${ref}`,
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
  created_at: "2026-12-02T00:00:00Z",
  updated_at: "2026-12-02T00:00:00Z",
  started_at: null,
  completed_at: null,
  ...extra,
});

const project = { id: "p1", key: "doska", name: "Doska", autonomy: "human_gate" };
const goal = task("DSK-1", { kind: "initiative", title: "Цель", status: "in_progress" });
const work = task("DSK-2", { status: "in_progress", assignee: "maria", assignee_id: "a1" });
const blocked = task("DSK-3", { status: "blocked", priority: "p0" });
const waiting = task("DSK-4", { status: "needs_input" });
const review = task("DSK-5", { status: "in_review" });
const loose = task("DSK-6", { status: "todo" });

const goals = [
  { goal, done: 0, total: 1, percent: 0, implementing: [work], blockers: [blocked] },
];
const tasks = [goal, work, blocked, waiting, review, loose];
const graph = {
  tasks: [goal, work, blocked],
  links: [
    { from: "DSK-2", to: "DSK-1", kind: "implements" },
    { from: "DSK-3", to: "DSK-2", kind: "blocked_by" },
  ],
  limit: 500,
  project: "doska",
  truncated: false,
};

const { renderProject } = await import(path.join(copy, "project-view.js"));

renderProject(rootNode, {
  project,
  projects: [project],
  tasks,
  goals,
  graph,
  truncated: false,
  onOpenTask() {},
  onProject() {},
  onBack() {},
  onRefresh() {},
});

const html = rootNode.innerHTML;
assert.match(html, /Doska/, "имя проекта не в шапке");
assert.match(html, /открыто/, "метрики не посчитаны");
assert.match(html, /перекрыто/, "метрика перекрытых задач не в шапке");
assert.match(html, /Цели — 1/, "раздел целей не собран");
assert.match(html, /путь перекрыт/, "блокеры цели не показаны");
assert.match(html, /В фокусе/, "раздел фокуса не собран");
assert.match(html, /DSK-3/, "заблокированная задача не в фокусе");
assert.match(html, /Все работы/, "раздел полного дерева не собран");
assert.match(html, /Вне целей — 4/, "работы вне целей не посчитаны");
assert.match(html, /Граф проекта/, "сайдбар мини-графа не собран");
assert.ok(
  calls.some((call) => call.method === "select" && call.node.id === "#project-graph"),
  "мини-граф не отдал D3 холст",
);
assert.ok(
  calls.some((call) => call.method === "forceSimulation" && call.nodes === 3),
  "мини-граф получил не все узлы",
);
assert.ok(
  calls.some((call) => call.method === "forceLink" && call.edges === 2),
  "мини-граф получил не все рёбра",
);
assert.ok(
  linkEdges !== null &&
    linkEdges.every(
      (edge) => typeof edge.source === "string" && typeof edge.target === "string",
    ),
  "рёбра мини-графа пришли без source/target — симуляция упадёт",
);

console.log("экран борта собирает метрики, цели, фокус, дерево и мини-граф");
