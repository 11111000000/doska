// Экран обзора рисует графики: D3 получает выделение, а не DOM-узел.
//
// Настоящий D3 в node не рисует — нужен документ. Поэтому библиотека
// подменена цепочкой: проверяется не вид графика, а контракт между
// экраном и библиотекой — узел сначала превращается в выделение.
//
// Ошибка, которую ловит проверка: узел отдавался D3 как есть, и обзор
// падал с «svg.selectAll is not a function», оставляя графики пустыми.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] ?? "dist");
const copy = fs.mkdtempSync("/tmp/doska-overview-");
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

const makeNode = (id = "") => ({ id, tagName: "div" });

const makeSelection = (data = []) => {
  const selection = {
    selectAll(selector) {
      calls.push({ method: "selectAll", selector });
      return makeSelection([]);
    },
    data(values) {
      calls.push({ method: "data" });
      selection._data = values;
      return selection;
    },
    join(tag) {
      calls.push({ method: "join", tag });
      return selection;
    },
    each(callback) {
      for (const value of selection._data) callback.call(makeNode(), value);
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
    call(callback) {
      callback(selection);
      return selection;
    },
    _data: data,
  };
  return selection;
};

const makeScale = () => {
  const scale = () => 0;
  scale.domain = () => scale;
  scale.range = () => scale;
  scale.padding = () => scale;
  scale.nice = () => scale;
  scale.bandwidth = () => 10;
  return scale;
};

const fakeD3 = {
  select(node) {
    calls.push({ method: "select", node });
    return makeSelection([]);
  },
  max(values, accessor) {
    return values.length === 0 ? undefined : Math.max(...values.map(accessor));
  },
  scaleLinear: makeScale,
  scaleBand: makeScale,
  // Ось — функция: её зовут через call(), как это делает настоящий d3.
  axisBottom: () => ({ ticks: () => () => {} }),
  axisLeft: () => ({ ticks: () => () => {} }),
};

globalThis.window = { d3: fakeD3 };

const svgNodes = new Map();
const rootNode = {
  innerHTML: "",
  querySelector(selector) {
    if (!svgNodes.has(selector)) svgNodes.set(selector, makeNode(selector));
    return svgNodes.get(selector);
  },
};

const { renderOverview } = await import(path.join(copy, "overview-view.js"));

const overview = {
  generated_at: "2026-11-30T00:00:00Z",
  stuck_days: 3,
  limit: 50,
  totals: {
    open_tasks: 10,
    in_progress: 2,
    blocked: 1,
    needs_input: 1,
    unassigned: 4,
    without_project: 3,
  },
  wip_by_actor: [
    {
      actor_id: "a1",
      handle: "petr",
      display_name: "Пётр",
      kind: "human",
      open_tasks: 5,
      in_progress: 1,
      needs_input: 0,
    },
  ],
  by_project: [
    { project_id: "p1", key: "demo", name: "Demo", open_tasks: 4, stuck: 1 },
  ],
  stuck: [],
  needs_input: [],
};

renderOverview(rootNode, { overview, onOpenTask() {} });

const selected = calls.filter((call) => call.method === "select").map((call) => call.node.id);
assert.ok(
  selected.includes("#wip-chart"),
  `обзор не отдал D3 узел графика по людям: ${selected}`,
);
assert.ok(
  selected.includes("#project-chart"),
  `обзор не отдал D3 узел графика по проектам: ${selected}`,
);
assert.ok(
  calls.some((call) => call.method === "append" && call.tag === "g"),
  "обзор ничего не рисовал в графиках",
);

console.log("экран обзора рисует графики через D3-выделение");
