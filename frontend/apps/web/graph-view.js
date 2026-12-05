// Экран «Граф»: как работы связаны сейчас.
//
// Силовая раскладка — только картинка: узлы, рёбра и их виды приходят
// с сервера одним ответом (/api/v1/graph), D3 раскладывает точки.
// Ребро без узла сервер не присылает, buildGraph не доверяет форме —
// симуляция не получает ссылок в пустоту.
//
// Цвет узла — статус задачи, размер — степень: чем больше связей,
// тем заметнее задача на экране. Клик по узлу открывает карточку.
// Сам рисунок — общий с бортом проекта (graph-render.js).

import { buildGraph, STATUS_LABELS } from "./core/src/index.js";
import { drawForceGraph, KIND_COLORS, STATUS_COLORS } from "./graph-render.js";

const esc = (s) =>
  String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

const kindLabel = (kind) =>
  ({ implements: "реализует", blocks: "блокирует", blocked_by: "ждёт", relates_to: "связана с", split_from: "выделена из", follows_up: "продолжает", duplicates: "дубль" }[kind] ?? kind);

const statusOption = (status) =>
  `<span class="graph-chip"><i style="background:${STATUS_COLORS[status] ?? "#8a93a6"}"></i>${esc(STATUS_LABELS[status] ?? status)}</span>`;

const kindOption = (kind) =>
  `<span class="graph-chip"><i style="background:${KIND_COLORS[kind] ?? "#566b8a"}"></i>${esc(kindLabel(kind))}</span>`;

export function renderGraph(root, { data, projects, project, onOpenTask, onProject, onRefresh }) {
  const { nodes, edges } = buildGraph(data);
  const options = projects
    .map((p) => `<option value="${esc(p.key)}"${p.key === project ? " selected" : ""}>${esc(p.name)}</option>`)
    .join("");
  const note = data.truncated
    ? `показана часть: ${nodes.length} задач, предел ${data.limit}`
    : `${nodes.length} задач · ${edges.length} связей`;

  root.innerHTML = `
    <h2>Граф — ${esc(note)}</h2>
    <div class="board-filters">
      <select id="graph-project">
        <option value="">все проекты</option>
        ${options}
      </select>
      <button id="graph-refresh">Обновить</button>
      <span id="graph-message" class="error"></span>
    </div>
    <div class="graph-legend">
      ${Object.keys(STATUS_COLORS).map(statusOption).join("")}
      ${Object.keys(KIND_COLORS).map(kindOption).join("")}
    </div>
    <svg id="graph-canvas" role="img" aria-label="Граф работ"></svg>`;

  const message = root.querySelector("#graph-message");
  root.querySelector("#graph-project").onchange = (event) => onProject(event.target.value);
  root.querySelector("#graph-refresh").onclick = () => onRefresh();

  const d3 = window.d3;
  if (!d3) {
    message.textContent = "D3 не загрузился: сборка веба без vendor/d3.min.js";
    return;
  }

  drawForceGraph(d3, root.querySelector("#graph-canvas"), {
    nodes,
    edges,
    onOpenTask,
    width: Math.max(640, root.clientWidth || 960),
    height: 560,
  });
}
