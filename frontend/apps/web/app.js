// Входная точка веб-интерфейса: токен → клиент ядра → экраны.
// Без сборщика: ядро подключается собранными ES-модулями (D4-R).

import { DoskaClient } from "./core/src/index.js";
import { renderMyTasks } from "./tasks-view.js";
import { renderCard } from "./card-view.js";
import { renderBoard } from "./board-view.js";
import { renderOverview } from "./overview-view.js";
import { renderGoals } from "./goals-view.js";
import { renderProjects } from "./projects-view.js";
import { renderGraph } from "./graph-view.js";
import { renderProject } from "./project-view.js";
import { destroyActiveGraph } from "./graph-render.js";

const TOKEN_KEY = "doska_token";
const view = document.getElementById("view");

export const state = {
  get token() { return localStorage.getItem(TOKEN_KEY) ?? ""; },
  set token(value) {
    if (value === "") localStorage.removeItem(TOKEN_KEY);
    else localStorage.setItem(TOKEN_KEY, value);
  },
  client: null,
  screen: "mine",
  tasks: [],
  projects: [],
  project: "",
  assignee: "",
  kind: "",
  overview: null,
  // Дерево проектов: фильтры, свёрнутые ветки и загруженные данные.
  tree: {
    filters: { hideClosed: true },
    collapsed: null,
    data: null,
  },
  // Граф работ: проект фильтра — состояние экрана, данные каждый раз с сервера.
  graph: { project: "" },
  // Борт проекта: ключ выбранного проекта, данные каждый раз с сервера.
  projectView: { key: "" },
};

export function client() {
  if (!state.client) {
    state.client = new DoskaClient({ baseUrl: window.location.origin, token: state.token });
  }
  return state.client;
}

export function render(html) {
  // Уход с экрана останавливает симуляцию графа: иначе тики продолжаются
  // на узлах, оторванных от DOM, и тратят заряд телефона.
  destroyActiveGraph();
  view.innerHTML = html;
}
export function showError(error) {
  const box = document.createElement("div");
  box.className = "error";
  box.textContent = error.message ?? String(error);
  view.appendChild(box);
}

function tokenScreen(message = "") {
  state.client = null;
  render(`
    <h2>Токен доступа</h2>
    <p>Токен выдаёт администратор: POST /api/v1/credentials. Вставьте его сюда.</p>
    <input id="token" placeholder="dsk_…" />
    <button class="primary" id="save">Сохранить</button>
    <button id="mattermost-login" hidden>Войти через Mattermost</button>
    <div class="error">${message}</div>
  `);
  document.getElementById("save").onclick = async () => {
    state.token = document.getElementById("token").value.trim();
    state.client = null;
    await enter();
  };
  document.getElementById("mattermost-login").onclick = () => {
    window.location.href = "/auth/mattermost";
  };
  mattermost_login_available().then((available) => {
    document.getElementById("mattermost-login").hidden = !available;
  });
}

// Включён ли вход через Mattermost: сервер знает по своей настройке.
async function mattermost_login_available() {
  try {
    const response = await fetch("/version");
    if (!response.ok) return false;
    const info = await response.json();
    return info.mattermost_login === true;
  } catch {
    return false;
  }
}

// Токен может прийти во фрагменте адреса: так его возвращает вход через
// Mattermost. Фрагмент не уходит на сервер, поэтому секрет не попадает в
// журналы; из адреса его убираем сразу.
function token_from_fragment() {
  const hash = window.location.hash ?? "";
  const match = /^#token=(.+)$/.exec(hash);
  if (!match) return "";
  return decodeURIComponent(match[1]);
}

async function myTasksScreen() {
  const result = await client().myTasks();
  if (!result.ok) return showError(result.error);
  renderMyTasks(view, {
    page: result.value,
    actor: state.actor,
    onOpen: (ref) => cardScreen(ref),
    onRefresh: myTasksScreen,
  });
}

async function cardScreen(ref) {
  const result = await client().getTask(ref);
  if (!result.ok) return showError(result.error);
  renderCard(view, {
    details: result.value,
    client: client(),
    onBack: () => {
      if (state.screen === "board") return boardScreen();
      if (state.screen === "projects") return projectsScreen();
      if (state.screen === "graph") return graphScreen();
      if (state.screen === "project") return projectScreen(state.projectView.key);
      return myTasksScreen();
    },
    onChanged: () => cardScreen(ref),
    onError: showError,
  });
}

/** Задачи одного проекта: курсорная пагинация, как у дерева проектов. */
async function loadProjectTasks(key) {
  const items = [];
  let cursor = undefined;
  let truncated = false;
  for (let page = 0; page < 5; page += 1) {
    const result = await client().listTasks({
      limit: 200,
      project: key,
      ...(cursor === undefined ? {} : { cursor }),
    });
    if (!result.ok) return { items, truncated, error: result.error };
    items.push(...result.value.items);
    cursor = result.value.next_cursor ?? undefined;
    if (cursor === undefined) break;
    if (page === 4) truncated = true;
  }
  return { items, truncated };
}

/** Борт проекта: задачи, цели и граф одним входом — три запроса параллельно. */
async function projectScreen(key) {
  await loadProjects();
  if (key === "" || key === undefined) {
    const first = state.projects[0];
    if (first === undefined) return showError({ message: "проектов нет" });
    key = first.key;
  }
  state.projectView.key = key;
  const project = state.projects.find((p) => p.key === key);
  if (project === undefined) {
    return showError({ message: `проект ${key} не найден` });
  }
  const [tasks, goals, graph] = await Promise.all([
    loadProjectTasks(key),
    client().goals(key),
    client().graph({ project: key }),
  ]);
  if (tasks.error !== undefined) return showError(tasks.error);
  if (!goals.ok) return showError(goals.error);
  if (!graph.ok) return showError(graph.error);
  renderProject(view, {
    project,
    projects: state.projects,
    tasks: tasks.items,
    goals: goals.value.items,
    graph: graph.value,
    truncated: tasks.truncated,
    onOpenTask: (ref) => cardScreen(ref),
    onProject: (nextKey) => projectScreen(nextKey),
    onBack: () => show("projects"),
    onRefresh: () => projectScreen(key),
  });
}

async function loadBoard() {
  const filters = {
    limit: 100,
    ...(state.project ? { project: state.project } : {}),
    ...(state.assignee ? { assignee: state.assignee } : {}),
    ...(state.kind ? { kind: state.kind } : {}),
  };
  const result = await client().listTasks(filters);
  if (!result.ok) {
    showError(result.error);
    return null;
  }
  state.tasks = result.value.items;
  // Задачи возвращаются вызывающему: экран рисует доску только когда
  // данные пришли. Молчаливый возврат без задач оставлял оболочку на
  // прежнем экране — переключение на доску ничего не меняло.
  return state.tasks;
}

async function boardScreen() {
  const [, tasks] = await Promise.all([loadProjects(), loadBoard()]);
  if (!tasks) return;
  renderBoard(view, {
    client: client(),
    state,
    onRefresh: boardScreen,
    onOpenTask: (ref) => cardScreen(ref),
  });
}

async function loadProjects() {
  if (state.projects.length > 0) return;
  const result = await client().projects();
  if (result.ok) state.projects = result.value;
}

async function overviewScreen() {
  const result = await client().overview();
  if (!result.ok) return showError(result.error);
  state.overview = result.value;
  renderOverview(view, {
    overview: result.value,
    onOpenTask: (ref) => cardScreen(ref),
  });
}

async function goalsScreen() {
  const result = await client().goals();
  if (!result.ok) return showError(result.error);
  renderGoals(view, {
    goals: result.value.items,
    onOpenTask: (ref) => cardScreen(ref),
  });
}

/** Граф работ: узлы и рёбра одним запросом; D3 раскладывает, сервер считает. */
async function graphScreen() {
  await loadProjects();
  const result = await client().graph(
    state.graph.project === "" ? {} : { project: state.graph.project },
  );
  if (!result.ok) return showError(result.error);
  renderGraph(view, {
    data: result.value,
    projects: state.projects,
    project: state.graph.project,
    onOpenTask: (ref) => cardScreen(ref),
    onProject: (key) => {
      state.graph.project = key;
      graphScreen();
    },
    onRefresh: graphScreen,
  });
}

/** Все задачи трекера: дерево показывает проекты целиком, а не страницу. */
async function loadAllTasks() {
  const items = [];
  let cursor = undefined;
  let truncated = false;
  for (let page = 0; page < 5; page += 1) {
    const result = await client().listTasks({
      limit: 200,
      ...(cursor === undefined ? {} : { cursor }),
    });
    if (!result.ok) return { items, truncated, error: result.error };
    items.push(...result.value.items);
    cursor = result.value.next_cursor ?? undefined;
    if (cursor === undefined) break;
    if (page === 4) truncated = true;
  }
  return { items, truncated };
}

/** Данные дерева: цели с работами и все задачи. */
async function loadTreeData(force) {
  if (state.tree.data !== null && !force) return state.tree.data;
  const [goals, tasks] = await Promise.all([client().goals(), loadAllTasks()]);
  if (!goals.ok) return { goals: [], tasks: [], truncated: false, error: goals.error };
  if (tasks.error !== undefined) {
    return { goals: [], tasks: [], truncated: false, error: tasks.error };
  }
  state.tree.data = {
    goals: goals.value.items,
    tasks: tasks.items,
    truncated: tasks.truncated,
  };
  return state.tree.data;
}

async function projectsScreen(options = {}) {
  await loadProjects();
  const data = await loadTreeData(options.force === true);
  if (data.error !== undefined) return showError(data.error);
  // Проекты свёрнуты по умолчанию: список проектов — это вход в дерево,
  // а не простыня из тысяч строк.
  if (state.tree.collapsed === null) {
    state.tree.collapsed = new Set(state.projects.map((p) => `p:${p.key}`));
    state.tree.collapsed.add("p:");
  }
  renderProjects(view, {
    projects: state.projects,
    goals: data.goals,
    tasks: data.tasks,
    filters: state.tree.filters,
    collapsed: state.tree.collapsed,
    note: data.truncated ? `показаны первые ${data.tasks.length} задач` : "",
    onOpenTask: (ref) => cardScreen(ref),
    onOpenProject: (key) => {
      state.projectView.key = key;
      show("project");
    },
    onFilters: (filters) => {
      state.tree.filters = filters;
      projectsScreen();
    },
    onToggle: (id, payload) => {
      if (id === "expand") {
        state.tree.collapsed = new Set();
        return projectsScreen();
      }
      if (id === "collapse") {
        state.tree.collapsed = new Set(payload);
        return projectsScreen();
      }
      if (payload === true) state.tree.collapsed.add(id);
      else state.tree.collapsed.delete(id);
      return undefined;
    },
    onRefresh: () => projectsScreen({ force: true }),
  });
}

export const screens = {
  mine: myTasksScreen,
  board: boardScreen,
  overview: overviewScreen,
  goals: goalsScreen,
  projects: projectsScreen,
  graph: graphScreen,
  project: () => projectScreen(state.projectView.key),
};

function show(screen) {
  state.screen = screen;
  for (const link of document.querySelectorAll("#nav a")) {
    link.classList.toggle("active", link.dataset.screen === screen);
  }
  return screens[screen]().catch((e) => showError({ message: String(e) }));
}

async function enter() {
  const probe = await client().projects();
  if (!probe.ok) {
    tokenScreen(probe.error.message === "" ? "" : probe.error.message);
    return;
  }
  state.projects = probe.value;
  await show(state.screen);
}

document.getElementById("nav").addEventListener("click", (event) => {
  const link = event.target.closest("a[data-screen]");
  if (!link) return;
  event.preventDefault();
  show(link.dataset.screen).catch((e) => showError({ message: String(e) }));
});

document.getElementById("logout").onclick = () => { state.token = ""; tokenScreen(); };

const from_fragment = token_from_fragment();
if (from_fragment !== "") {
  state.token = from_fragment;
  window.history.replaceState(null, "", window.location.pathname + window.location.search);
}

if (state.token === "") tokenScreen();
else enter().catch((e) => showError({ message: String(e) }));
