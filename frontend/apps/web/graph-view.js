// Экран «Граф»: как работы связаны сейчас.
//
// Силовая раскладка — только картинка: узлы, рёбра и их виды приходят
// с сервера одним ответом (/api/v1/graph), D3 раскладывает точки.
// Ребро без узла сервер не присылает, buildGraph не доверяет форме —
// симуляция не получает ссылок в пустоту.
//
// Цвет узла — статус задачи, размер — степень: чем больше связей,
// тем заметнее задача на экране. Клик по узлу открывает карточку.

import { buildGraph, STATUS_LABELS } from "./core/src/index.js";

const esc = (s) =>
  String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

const STATUS_COLORS = {
  backlog: "#8a93a6",
  todo: "#4f8cff",
  in_progress: "#f5c542",
  blocked: "#ff6b6b",
  needs_input: "#c792ea",
  in_review: "#4dd0e1",
};

const KIND_COLORS = {
  blocks: "#ff6b6b",
  blocked_by: "#ff9e64",
  implements: "#7ad97a",
  split_from: "#c792ea",
  follows_up: "#4dd0e1",
  duplicates: "#8a93a6",
  relates_to: "#566b8a",
};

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

  const svg = d3.select(root.querySelector("#graph-canvas"));
  svg.selectAll("*").remove();
  const width = Math.max(640, root.clientWidth || 960);
  const height = 560;
  svg.attr("viewBox", `0 0 ${width} ${height}`).attr("width", "100%").attr("height", height);

  // d3.forceLink разрешает рёбра по полям source/target: ядро отдаёт
  // from/to, поэтому форма переводится здесь, на границе с D3.
  const d3Edges = edges.map((edge) => ({
    source: edge.from,
    target: edge.to,
    kind: edge.kind,
  }));

  const simulation = d3
    .forceSimulation(nodes)
    .force("link", d3.forceLink(d3Edges).id((d) => d.task.ref).distance(90).strength(0.4))
    .force("charge", d3.forceManyBody().strength(-240))
    .force("center", d3.forceCenter(width / 2, height / 2))
    .force("collide", d3.forceCollide(24));

  const link = svg
    .append("g")
    .selectAll("line")
    .data(d3Edges)
    .join("line")
    .attr("stroke", (d) => KIND_COLORS[d.kind] ?? "#566b8a")
    .attr("stroke-width", 1.5)
    .attr("stroke-opacity", 0.8);
  link.append("title").text((d) => kindLabel(d.kind));

  const node = svg
    .append("g")
    .selectAll("g")
    .data(nodes)
    .join("g")
    .attr("cursor", "pointer")
    .call(
      d3
        .drag()
        .on("start", (event, d) => {
          if (!event.active) simulation.alphaTarget(0.3).restart();
          d.fx = d.x;
          d.fy = d.y;
        })
        .on("drag", (event, d) => {
          d.fx = event.x;
          d.fy = event.y;
        })
        .on("end", (event, d) => {
          if (!event.active) simulation.alphaTarget(0);
          d.fx = null;
          d.fy = null;
        }),
    );

  node
    .append("circle")
    .attr("r", (d) => 6 + Math.min(10, d.degree * 2))
    .attr("fill", (d) => STATUS_COLORS[d.task.status] ?? "#8a93a6");
  node
    .append("text")
    .text((d) => d.task.ref)
    .attr("font-size", 10)
    .attr("fill", "#8a93a6")
    .attr("dx", 12)
    .attr("dy", 4);
  node.append("title").text(
    (d) => `${d.task.ref} — ${d.task.title} (${STATUS_LABELS[d.task.status] ?? d.task.status})`,
  );
  node.on("click", (event, d) => onOpenTask(d.task.ref));

  simulation.on("tick", () => {
    link
      .attr("x1", (d) => d.source.x)
      .attr("y1", (d) => d.source.y)
      .attr("x2", (d) => d.target.x)
      .attr("y2", (d) => d.target.y);
    node.attr("transform", (d) => `translate(${d.x},${d.y})`);
  });
}
