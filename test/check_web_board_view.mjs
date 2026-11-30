// Поведение веб-оболочки: переключение экрана приводит к отрисовке.
//
// DOM-библиотека не нужна: подменяются document, window, localStorage и
// fetch — те четыре поверхности, которых касается оболочка. Проверка
// отвечает на вопрос «экран нарисован», а не «как он выглядит»: форма
// HTML разбирается отдельно (claim про сборку веба).
//
// Ошибка, которую ловит проверка: список задач приходил, но экран доски
// не рисовался — оболочка уходила до проверки результата, и страница
// оставалась на прежнем экране.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] ?? "dist");
const copy = fs.mkdtempSync("/tmp/doska-board-");
const vendored = path.join(copy, "vendor", "zod", "index.js");

const walk = (dir) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(path.join(dir, entry.name)) : [path.join(dir, entry.name)],
  );

// Копия дистрибутива: bare-импорт zod заменяется на вендоренный, как это
// делает import map в браузере.
for (const file of walk(root)) {
  const target = path.join(copy, path.relative(root, file));
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(
    target,
    fs.readFileSync(file, "utf8").replace(/from\s+"zod"/g, `from "${vendored}"`),
  );
}

const makeElement = () => ({
  innerHTML: "",
  textContent: "",
  value: "",
  dataset: {},
  style: {},
  classList: { toggle() {}, add() {}, remove() {} },
  onclick: null,
  onchange: null,
  ondragstart: null,
  ondragover: null,
  ondrop: null,
  appendChild(child) {
    this.innerHTML += child.textContent ?? "";
  },
  querySelector() {
    return makeElement();
  },
  querySelectorAll() {
    return [];
  },
  addEventListener() {},
  setAttribute() {},
});

const elements = new Map();
const navLinks = ["mine", "board", "goals", "overview"].map((screen) => {
  const link = makeElement();
  link.dataset.screen = screen;
  return link;
});

globalThis.document = {
  getElementById(id) {
    if (!elements.has(id)) elements.set(id, makeElement());
    return elements.get(id);
  },
  createElement() {
    return makeElement();
  },
  querySelectorAll() {
    return navLinks;
  },
};

const storage = new Map();
globalThis.localStorage = {
  getItem: (key) => storage.get(key) ?? null,
  setItem: (key, value) => storage.set(key, value),
  removeItem: (key) => storage.delete(key),
};

globalThis.window = { location: { origin: "https://doska.test" } };

const task = {
  ref: "DSK-1",
  id: "11111111-1111-1111-1111-111111111111",
  title: "Задача для доски",
  description: "",
  status: "todo",
  kind: "task",
  priority: "p2",
  project: "demo",
  parent_id: null,
  assignee_id: null,
  assignee: "petr",
  requester_id: "22222222-2222-2222-2222-222222222222",
  reporter_id: "22222222-2222-2222-2222-222222222222",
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
  created_at: "2026-11-30T00:00:00Z",
  updated_at: "2026-11-30T00:00:00Z",
  started_at: null,
  completed_at: null,
};

const responses = {
  "/api/v1/projects": [
    { id: "33333333-3333-3333-3333-333333333333", key: "demo", name: "Demo", autonomy: "human_gate" },
  ],
  "/api/v1/tasks": { items: [task], next_cursor: null, limit: 100 },
};

const requests = [];
globalThis.fetch = async (url) => {
  const target = new URL(url).pathname;
  requests.push(target);
  const body = responses[target];
  if (body === undefined) {
    return {
      ok: false,
      status: 404,
      text: async () => JSON.stringify({ error: { code: "not_found", message: "нет такого" } }),
    };
  }
  return { ok: true, status: 200, text: async () => JSON.stringify(body) };
};

const app = await import(path.join(copy, "app.js"));
await app.screens.board();

const html = elements.get("view").innerHTML;
assert.ok(requests.includes("/api/v1/tasks"), `экран доски не спросил задачи: ${requests}`);
assert.ok(html.includes("Доска"), `экран доски не нарисован: ${html.slice(0, 200)}`);
assert.ok(html.includes("DSK-1"), `карточка задачи не попала на доску: ${html.slice(0, 200)}`);

console.log("экран доски рисуется по данным API");
