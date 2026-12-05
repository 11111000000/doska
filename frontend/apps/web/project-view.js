// Экран «Борт проекта»: панель управления одним проектом.
//
// Борт отвечает на три вопроса одним взглядом: где проект, что
// перекрыто и что движется. Метрики и фокус считает ядро по фактам
// из GET /tasks?project=, цели — из GET /goals?project=, граф — из
// GET /graph?project=. Экран ничего не считает сам: он складывает
// ответы сервера в один вид (принцип «проекция фактов», ADR §6.4).
//
// Мини-граф сбоку — компактный режим общего рендера graph-render.js:
// цвет узла — статус, размер — степень, клик открывает карточку.

import {
  buildGraph,
  buildProjectTree,
  focusGroups,
  projectMetrics,
  KIND_LABELS,
  PRIORITY_LABELS,
  STATUS_LABELS,
} from "./core/src/index.js";
import { drawForceGraph, STATUS_COLORS } from "./graph-render.js";

const esc = (s) =>
  String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

const plural = (n, one, few, many) => {
  const mod10 = n % 10;
  const mod100 = n % 100;
  if (mod10 === 1 && mod100 !== 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) return few;
  return many;
};

const metricChip = (label, value, tone) =>
  `<span class="project-chip${tone ? " " + tone : ""}"><b>${value}</b> ${esc(label)}</span>`;

const bar = (percent) =>
  `<span class="goal-bar"><span class="goal-fill" style="width:${Math.max(0, Math.min(100, percent))}%"></span></span>`;

const taskLine = (task) =>
  `<li class="project-task">
    <a class="tree-ref" data-ref="${esc(task.ref)}">${esc(task.ref)}</a>
    <a class="tree-title" data-ref="${esc(task.ref)}">${esc(task.title)}</a>
    <span class="tree-meta">${esc(
      [
        task.assignee ?? "не назначен",
        PRIORITY_LABELS[task.priority] ?? task.priority,
        task.due_at ? new Date(task.due_at).toLocaleDateString("ru-RU") : "",
      ]
        .filter(Boolean)
        .join(" · "),
    )}</span>
  </li>`;

const focusLabel = {
  blocked: "Перекрыто",
  in_progress: "В работе",
  needs_input: "Ждут ответа",
  in_review: "На приёмке",
};

function focusSection(groups) {
  const nonEmpty = groups.filter((group) => group.tasks.length > 0);
  if (nonEmpty.length === 0) {
    return `<section class="project-section"><h3>В фокусе</h3>
      <p class="muted">Открытых работ в статусах внимания нет.</p></section>`;
  }
  return `<section class="project-section"><h3>В фокусе</h3><div class="project-focus">` +
    nonEmpty
      .map((group) => {
        const label = focusLabel[group.status] ?? group.status;
        const count = `${group.tasks.length} ${plural(group.tasks.length, "задача", "задачи", "задач")}`;
        return `<div class="project-focus-group project-focus-${group.status}">
          <h4><i style="background:${STATUS_COLORS[group.status] ?? "#8a93a6"}"></i>${label} — ${count}</h4>
          <ul>${group.tasks.map(taskLine).join("")}</ul>
        </div>`;
      })
      .join("") +
    `</div></section>`;
}

function goalSection(goals) {
  if (goals.length === 0) {
    return `<section class="project-section"><h3>Цели</h3>
      <p class="muted">Целей нет: цель — задача вида «инициатива», работы привязываются связью «реализует».</p></section>`;
  }
  return `<section class="project-section"><h3>Цели — ${goals.length}</h3>` +
    goals
      .map((goal) => {
        const blockers =
          goal.blockers.length > 0
            ? `<div class="tree-blocked">путь перекрыт: ${goal.blockers
                .map((b) => `<a data-ref="${esc(b.ref)}">${esc(b.ref)}</a>`)
                .join(", ")}</div>`
            : "";
        return `<div class="goal">
          <h3><a data-ref="${esc(goal.task.ref)}">${esc(goal.task.ref)}</a> — ${esc(goal.task.title)}</h3>
          <div class="goal-head">${bar(goal.progress.percent)}
            <span class="muted">${goal.progress.percent}% · закрыто ${goal.progress.done} из ${goal.progress.total} ${plural(
              goal.progress.total,
              "работы",
              "работ",
              "работ",
            )} · ${STATUS_LABELS[goal.task.status] ?? goal.task.status}</span>
          </div>
          ${blockers}
          ${
            goal.children.length > 0
              ? `<details><summary>Работы — ${goal.children.length}</summary>
                  <ul>${goal.children.map((node) => taskLine(node.task)).join("")}</ul></details>`
              : ""
          }
        </div>`;
      })
      .join("") +
    `</section>`;
}

function treeSection(branch) {
  const goals = branch.goals
    .map(
      (goal) => `<details class="project-tree-goal" open>
        <summary><span class="tree-ref">${esc(goal.task.ref)}</span> ${esc(goal.task.title)}
          <span class="tree-meta">${goal.progress.percent}% · ${goal.progress.done}/${goal.progress.total}</span></summary>
        <ul>${goal.children.map((node) => taskLine(node.task)).join("")}</ul>
      </details>`,
    )
    .join("");
  const loose =
    branch.loose.length > 0
      ? `<div class="tree-group">Вне целей — ${branch.loose.length}</div>
         <ul>${branch.loose.map((node) => taskLine(node.task)).join("")}</ul>`
      : "";
  return `<section class="project-section"><h3>Все работы — ${branch.counts.works}</h3>
    ${goals}${loose}
    ${branch.counts.works === 0 ? '<p class="muted">Открытых работ нет.</p>' : ""}
  </section>`;
}

export function renderProject(
  root,
  { project, projects, tasks, goals, graph, truncated, onOpenTask, onProject, onBack, onRefresh },
) {
  const metrics = projectMetrics(tasks);
  const focus = focusGroups(tasks);
  // Дерево одного проекта: цели — из /goals, работы — из /tasks.
  const branch = buildProjectTree([project], goals, tasks, { project: project.key })[0];
  const { nodes, edges } = buildGraph(graph);
  const options = projects
    .map((p) => `<option value="${esc(p.key)}"${p.key === project.key ? " selected" : ""}>${esc(p.name)}</option>`)
    .join("");

  root.innerHTML = `
    <div class="project-board">
      <header class="project-board-head">
        <button id="project-back" title="к списку проектов">← проекты</button>
        <h2>${esc(project.name)}</h2>
        <span class="tree-key">${esc(project.key)}</span>
        <select id="project-select" title="другой проект">${options}</select>
        <button id="project-refresh">Обновить</button>
      </header>
      <div class="project-metrics">
        ${metricChip("открыто", metrics.open)}
        ${metricChip("в работе", metrics.in_progress, "work")}
        ${metricChip("перекрыто", metrics.blocked, metrics.blocked > 0 ? "bad" : "")}
        ${metricChip("ждут ответа", metrics.needs_input, metrics.needs_input > 0 ? "warn" : "")}
        ${metricChip("на приёмке", metrics.in_review)}
        ${metricChip("без исполнителя", metrics.unassigned, metrics.unassigned > 0 ? "warn" : "")}
        ${metricChip("просрочено", metrics.overdue, metrics.overdue > 0 ? "bad" : "")}
      </div>
      <div class="project-board-body">
        <main class="project-board-main">
          ${goalSection(branch.goals)}
          ${focusSection(focus)}
          ${treeSection(branch)}
          ${truncated ? `<p class="muted">показаны первые ${tasks.length} задач</p>` : ""}
        </main>
        <aside class="project-board-side">
          <h3>Граф проекта</h3>
          <svg id="project-graph" role="img" aria-label="Мини-граф проекта"></svg>
          <p class="muted">${nodes.length} ${plural(nodes.length, "задача", "задачи", "задач")} · ${edges.length} ${plural(
            edges.length,
            "связь",
            "связи",
            "связей",
          )}</p>
        </aside>
      </div>
    </div>`;

  root.querySelector("#project-back").onclick = onBack;
  root.querySelector("#project-select").onchange = (event) => onProject(event.target.value);
  root.querySelector("#project-refresh").onclick = onRefresh;
  for (const link of root.querySelectorAll("a[data-ref]")) {
    link.onclick = () => onOpenTask(link.dataset.ref);
  }

  const d3 = window.d3;
  if (!d3) {
    const note = root.querySelector(".project-board-side .muted");
    if (note) note.textContent = "D3 не загрузился: сборка веба без vendor/d3.min.js";
    return;
  }
  drawForceGraph(d3, root.querySelector("#project-graph"), {
    nodes,
    edges,
    onOpenTask,
    width: 360,
    height: 420,
    compact: true,
  });
}
