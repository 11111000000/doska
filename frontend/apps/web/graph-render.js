// Общий рендер силового графа: экран «Граф» и мини-граф борта проекта.
//
// D3 получает рёбра уже в своей форме: {source, target} — перевод из
// from/to происходит здесь, на границе с библиотекой. Рендер не знает
// про экран: размеры и обработчик клика приходят параметрами, а цвет
// узла — статус, размер — степень связи.

import { STATUS_LABELS } from "./core/src/index.js";

export const STATUS_COLORS = {
  backlog: "#8a93a6",
  todo: "#4f8cff",
  in_progress: "#f5c542",
  blocked: "#ff6b6b",
  needs_input: "#c792ea",
  in_review: "#4dd0e1",
};

export const KIND_COLORS = {
  blocks: "#ff6b6b",
  blocked_by: "#ff9e64",
  implements: "#7ad97a",
  split_from: "#c792ea",
  follows_up: "#4dd0e1",
  duplicates: "#8a93a6",
  relates_to: "#566b8a",
};

/**
 * Нарисовать силовой граф на холсте.
 *
 * compact: мини-граф борта — подписи только у целей и связанных узлов,
 * меньше отступы; полный экран подписывает каждый узел.
 */
export function drawForceGraph(
  d3,
  canvas,
  { nodes, edges, onOpenTask, width, height, compact = false },
) {
  // d3.forceLink разрешает рёбра по полям source/target: ядро отдаёт
  // from/to, поэтому форма переводится здесь, на границе с D3.
  const d3Edges = edges.map((edge) => ({
    source: edge.from,
    target: edge.to,
    kind: edge.kind,
  }));

  const svg = d3.select(canvas);
  svg.selectAll("*").remove();
  const viewWidth = Math.max(320, width || canvas.clientWidth || 640);
  const viewHeight = height;
  svg.attr("viewBox", `0 0 ${viewWidth} ${viewHeight}`)
    .attr("width", "100%")
    .attr("height", viewHeight);

  const radius = compact ? 9 : 11;
  const simulation = d3
    .forceSimulation(nodes)
    .force(
      "link",
      d3
        .forceLink(d3Edges)
        .id((d) => d.task.ref)
        .distance(compact ? 70 : 90)
        .strength(0.4),
    )
    .force("charge", d3.forceManyBody().strength(compact ? -180 : -240))
    .force("center", d3.forceCenter(viewWidth / 2, viewHeight / 2))
    .force("collide", d3.forceCollide(compact ? 20 : 24));

  const link = svg
    .append("g")
    .selectAll("line")
    .data(d3Edges)
    .join("line")
    .attr("stroke", (d) => KIND_COLORS[d.kind] ?? "#566b8a")
    .attr("stroke-width", compact ? 1.2 : 1.5)
    .attr("stroke-opacity", 0.8);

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
    .attr("r", (d) => radius + Math.min(compact ? 6 : 10, d.degree * 2))
    .attr("fill", (d) => STATUS_COLORS[d.task.status] ?? "#8a93a6");
  node
    .append("text")
    .text((d) => d.task.ref)
    .attr("font-size", compact ? 9 : 10)
    .attr("fill", "#8a93a6")
    .attr("dx", 12)
    .attr("dy", 4)
    .attr("display", (d) =>
      compact && d.task.kind !== "initiative" && d.degree < 2 ? "none" : null,
    );
  node.append("title").text(
    (d) => `${d.task.ref} — ${d.task.title} (${STATUS_LABELS[d.task.status] ?? d.task.status})`,
  );
  if (onOpenTask !== undefined) node.on("click", (event, d) => onOpenTask(d.task.ref));

  simulation.on("tick", () => {
    link
      .attr("x1", (d) => d.source.x)
      .attr("y1", (d) => d.source.y)
      .attr("x2", (d) => d.target.x)
      .attr("y2", (d) => d.target.y);
    node.attr("transform", (d) => `translate(${d.x},${d.y})`);
  });

  return simulation;
}
