// Экран «Проекты»: дерево «проект → цели → работы».
//
// На доске проект был только фильтром: карточка задачи его не показывала,
// и взглянуть на проект целиком было негде. Здесь проект — корень дерева,
// цель — его ветка, работа — лист.
//
// Дерево собирает ядро (@doska/core): клиент показывает факты, но не
// считает их заново — прогресс цели и блокеры приходят с сервера.

import {
  assigneesOf,
  buildProjectTree,
  labelsOf,
  STATUS_LABELS,
  KIND_LABELS,
  PRIORITY_LABELS,
  TASK_KINDS,
  TASK_PRIORITIES,
  TASK_STATUSES,
} from "./core/src/index.js";

const esc = (s) =>
  String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

const option = (value, label, current) =>
  `<option value="${esc(value)}"${value === current ? " selected" : ""}>${esc(label)}</option>`;

const anyOption = (current) => option("", "любой", current);

/** Одна строка дерева: номер, заголовок, статус и кто ведёт. */
function taskRow(node) {
  const task = node.task;
  const meta = [
    STATUS_LABELS[task.status] ?? task.status,
    KIND_LABELS[task.kind] ?? task.kind,
    task.assignee ?? "не назначен",
    PRIORITY_LABELS[task.priority] ?? task.priority,
  ];
  return `<span class="tree-ref">${esc(task.ref)}</span>
    <a class="tree-title" data-ref="${esc(task.ref)}">${esc(task.title)}</a>
    <span class="tree-meta">${esc(meta.join(" · "))}</span>`;
}

/** Узел дерева вместе с детьми (декомпозиция и работы цели). */
function nodeHtml(node, collapsed, depth) {
  const children = node.children ?? [];
  const id = `t:${node.task.id}`;
  const isCollapsed = collapsed.has(id);
  const progress = node.progress;
  const blockers = node.blockers ?? [];
  const blockersHtml =
    blockers.length > 0
      ? `<div class="tree-blocked">путь перекрыт: ${blockers
          .map((b) => `<a data-ref="${esc(b.ref)}">${esc(b.ref)}</a>`)
          .join(", ")}</div>`
      : "";
  const bar =
    progress === undefined
      ? ""
      : `<span class="tree-bar"><span class="tree-fill" style="width:${Math.max(
          0,
          Math.min(100, progress.percent),
        )}%"></span></span><span class="tree-meta">${progress.percent}% · ${progress.done} из ${
          progress.total
        } работ</span>`;
  return `<li class="tree-item">
    <div class="tree-row">
      <button class="tree-toggle" data-id="${esc(id)}" title="свернуть">${children.length > 0 ? (isCollapsed ? "▸" : "▾") : "·"}</button>
      ${taskRow(node)}
      ${bar}
    </div>
    ${blockersHtml}
    ${
      children.length > 0
        ? `<ul class="tree-list tree-children" data-body="${esc(id)}"${isCollapsed ? " hidden" : ""}>${children
            .map((child) => nodeHtml(child, collapsed, depth + 1))
            .join("")}</ul>`
        : ""
    }
  </li>`;
}

/** Ветка проекта: цели и работы вне целей. */
function branchHtml(branch, collapsed) {
  const id = `p:${branch.key}`;
  const isCollapsed = collapsed.has(id);
  const name = branch.project === null ? "Без проекта" : branch.project.name;
  const key = branch.project === null ? "задачи без проекта" : branch.project.key;
  const counts = `${branch.counts.goals} ${plural(branch.counts.goals, "цель", "цели", "целей")} · ${
    branch.counts.works
  } ${plural(branch.counts.works, "работа", "работы", "работ")} · ${branch.counts.open} открыто`;
  const looseHtml =
    branch.loose.length > 0
      ? `<div class="tree-group">Вне целей — ${branch.loose.length}</div>
         <ul class="tree-list">${branch.loose.map((node) => nodeHtml(node, collapsed, 1)).join("")}</ul>`
      : "";
  return `<section class="tree-project">
    <div class="tree-project-head">
      <button class="tree-toggle" data-id="${esc(id)}" title="свернуть">${isCollapsed ? "▸" : "▾"}</button>
      ${
        branch.project === null
          ? `<strong>${esc(name)}</strong>`
          : `<a class="tree-project-name" data-project="${esc(branch.key)}" title="борт проекта">${esc(name)}</a>`
      }
      <span class="tree-key">${esc(key)}</span>
      <span class="tree-meta">${esc(counts)}</span>
    </div>
    <div class="tree-project-body" data-body="${esc(id)}"${isCollapsed ? " hidden" : ""}>
      ${
        branch.goals.length > 0
          ? `<ul class="tree-list">${branch.goals.map((node) => nodeHtml(node, collapsed, 1)).join("")}</ul>`
          : ""
      }
      ${looseHtml}
      ${
        branch.goals.length === 0 && branch.loose.length === 0
          ? `<div class="tree-meta">В проекте нет задач.</div>`
          : ""
      }
    </div>
  </section>`;
}

/** Русское склонение по числу: 1 цель, 2 цели, 5 целей. */
function plural(count, one, few, many) {
  const mod10 = count % 10;
  const mod100 = count % 100;
  if (mod10 === 1 && mod100 !== 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) return few;
  return many;
}

export function renderProjects(
  root,
  { projects, goals, tasks, filters, collapsed, note, onOpenTask, onOpenProject, onFilters, onToggle, onRefresh },
) {
  const branches = buildProjectTree(projects, goals, tasks, filters);
  const withContent = branches.filter((b) => b.counts.goals > 0 || b.counts.works > 0);
  const empty = branches.filter((b) => b.counts.goals === 0 && b.counts.works === 0);
  const works = withContent.reduce((sum, b) => sum + b.counts.works, 0);
  const open = withContent.reduce((sum, b) => sum + b.counts.open, 0);

  // Идентификаторы всех свёрток: «свернуть всё» знает, что именно свернуть.
  const toggleIds = [];
  const collect = (node) => {
    toggleIds.push(`t:${node.task.id}`);
    for (const child of node.children ?? []) collect(child);
  };
  for (const branch of branches) {
    toggleIds.push(`p:${branch.key}`);
    for (const goal of branch.goals) collect(goal);
    for (const node of branch.loose) collect(node);
  }

  const assignees = assigneesOf(tasks);
  const labels = labelsOf(tasks);

  root.innerHTML = `
    <h2>Проекты</h2>
    <div class="tree-filters">
      <select id="tree-project">
        ${option("", "все проекты", filters.project ?? "")}
        ${projects.map((p) => option(p.key, p.name, filters.project ?? "")).join("")}
      </select>
      <select id="tree-assignee">
        ${anyOption(filters.assignee ?? "")}
        ${assignees.map((a) => option(a.id, a.name, filters.assignee ?? "")).join("")}
      </select>
      <select id="tree-status">
        ${anyOption(filters.status ?? "")}
        ${TASK_STATUSES.map((s) => option(s, STATUS_LABELS[s], filters.status ?? "")).join("")}
      </select>
      <select id="tree-kind">
        ${anyOption(filters.kind ?? "")}
        ${TASK_KINDS.map((k) => option(k, KIND_LABELS[k], filters.kind ?? "")).join("")}
      </select>
      <select id="tree-priority">
        ${anyOption(filters.priority ?? "")}
        ${TASK_PRIORITIES.map((p) => option(p, PRIORITY_LABELS[p], filters.priority ?? "")).join("")}
      </select>
      ${
        labels.length > 0
          ? `<select id="tree-label">${anyOption(filters.label ?? "")}${labels
              .map((l) => option(l, l, filters.label ?? ""))
              .join("")}</select>`
          : ""
      }
      <input id="tree-query" placeholder="номер или название" value="${esc(filters.query ?? "")}" />
      <label class="tree-check">
        <input type="checkbox" id="tree-hide-closed"${filters.hideClosed ? " checked" : ""} /> скрыть закрытые
      </label>
      <button id="tree-refresh">Обновить</button>
      <button id="tree-expand">Развернуть</button>
      <button id="tree-collapse">Свернуть</button>
    </div>
    <p class="muted">Проектов с задачами: ${withContent.length} · работ в дереве: ${works} · открыто: ${open}${
      note === undefined || note === "" ? "" : ` · ${note}`
    }</p>
    <div class="tree">${withContent.map((branch) => branchHtml(branch, collapsed)).join("")}</div>
    ${emptyBlock(empty)}`;

  root.querySelectorAll("a[data-ref]").forEach((link) => {
    link.onclick = () => onOpenTask(link.dataset.ref);
  });
  if (onOpenProject !== undefined) {
    root.querySelectorAll(".tree-project-name").forEach((link) => {
      link.onclick = () => onOpenProject(link.dataset.project);
    });
  }

  const read = () => ({
    project: root.querySelector("#tree-project").value || undefined,
    assignee: root.querySelector("#tree-assignee").value || undefined,
    status: root.querySelector("#tree-status").value || undefined,
    kind: root.querySelector("#tree-kind").value || undefined,
    priority: root.querySelector("#tree-priority").value || undefined,
    label: root.querySelector("#tree-label")?.value || undefined,
    query: root.querySelector("#tree-query").value.trim() || undefined,
    hideClosed: root.querySelector("#tree-hide-closed").checked,
  });

  const change = () => onFilters(read());
  for (const id of ["#tree-project", "#tree-assignee", "#tree-status", "#tree-kind", "#tree-priority"]) {
    root.querySelector(id).onchange = change;
  }
  root.querySelector("#tree-label")?.addEventListener("change", change);
  root.querySelector("#tree-hide-closed").onchange = change;
  root.querySelector("#tree-query").onchange = change;
  root.querySelector("#tree-refresh").onclick = () => onRefresh();
  root.querySelector("#tree-expand").onclick = () => onToggle("expand", toggleIds);
  root.querySelector("#tree-collapse").onclick = () => onToggle("collapse", toggleIds);

  root.querySelectorAll(".tree-toggle").forEach((button) => {
    button.onclick = () => {
      const id = button.dataset.id;
      const body = root.querySelector(`[data-body="${CSS.escape(id)}"]`);
      if (body === null) return;
      body.hidden = !body.hidden;
      button.textContent = body.hidden ? "▸" : "▾";
      onToggle(id, body.hidden);
    };
  });
}

/** Проекты без задач: список длинный, поэтому показываем начало и счёт. */
function emptyBlock(empty) {
  if (empty.length === 0) return "";
  const shown = empty.slice(0, 100);
  const rest = empty.length - shown.length;
  return `<details class="tree-empty"><summary>Проекты без задач — ${empty.length}</summary>
    <div class="tree-empty-list">${shown
      .map((b) => `<span class="tree-chip">${esc(b.project === null ? "без проекта" : b.project.name)}</span>`)
      .join("")}</div>
    ${rest > 0 ? `<p class="muted">показаны первые ${shown.length} из ${empty.length}</p>` : ""}
  </details>`;
}
