// Общий рендер силового графа: экран «Граф» и мини-граф борта проекта.
//
// D3 получает рёбра уже в своей форме: {source, target} — перевод из
// from/to происходит здесь, на границе с библиотекой. Размеры берутся
// из контейнера, а не из константы: минимальная ширина полотна на
// телефоне разъезжала узлы шире экрана. Навигация — d3.zoom: пинч и
// колесо меняют масштаб, палец по пустому месту тащит полотно, двойной
// тап приближает; кнопки поверх холста дублируют жесты. Цвет узла —
// статус, размер — степень связи.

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

// Активный граф ровно один: уход с экрана обязан остановить симуляцию
// и ResizeObserver, иначе тики продолжаются на узлах, оторванных от DOM.
let activeDestroy = null;
export function destroyActiveGraph() {
  if (activeDestroy) {
    activeDestroy();
    activeDestroy = null;
  }
}

const truncate = (text, max) => (text.length > max ? `${text.slice(0, max - 1)}…` : text);

/**
 * Нарисовать силовой граф на холсте.
 *
 * compact: мини-граф борта — ниже, подписи только у целей и связанных
 * узлов; полный экран подписывает каждый узел, при приближении —
 * заголовки задач.
 */
export function drawForceGraph(d3, canvas, { nodes, edges, onOpenTask, compact = false }) {
  // d3.forceLink разрешает рёбра по полям source/target: ядро отдаёт
  // from/to, поэтому форма переводится здесь, на границе с D3.
  const d3Edges = edges.map((edge) => ({
    source: edge.from,
    target: edge.to,
    kind: edge.kind,
  }));

  destroyActiveGraph();

  const svg = d3.select(canvas);
  svg.selectAll("*").remove();

  const wrap = document.createElement("div");
  wrap.className = "graph-wrap";
  canvas.replaceWith(wrap);
  wrap.append(canvas);

  const measure = () => {
    const w = Math.max(compact ? 240 : 300, Math.round(wrap.clientWidth || 360));
    const vh = window.visualViewport?.height ?? window.innerHeight;
    const cap = compact ? 300 : 520;
    const floor = compact ? 220 : 340;
    const h = Math.max(floor, Math.min(Math.round(vh * (compact ? 0.45 : 0.58)), cap));
    return { w, h };
  };

  let size = measure();
  svg.attr("viewBox", `0 0 ${size.w} ${size.h}`).style("height", `${size.h}px`);

  const radius = compact ? 9 : 11;
  const labelRadius = radius + (compact ? 6 : 10) + 26;

  const viewport = svg.append("g");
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
    .force("collide", d3.forceCollide(compact ? 20 : 24))
    // Мягкое притяжение к центру: раскладка не разъезжается за края
    // полотна, а вписывание подгоняет масштаб, когда связей много.
    .force("x", d3.forceX(size.w / 2).strength(0.05))
    .force("y", d3.forceY(size.h / 2).strength(0.05));

  const link = viewport
    .append("g")
    .selectAll("line")
    .data(d3Edges)
    .join("line")
    .attr("stroke", (d) => KIND_COLORS[d.kind] ?? "#566b8a")
    .attr("stroke-width", compact ? 1.2 : 1.5)
    .attr("stroke-opacity", 0.8);

  const drag = d3
    .drag()
    // Тап по узлу на телефоне дрожит на пару пикселей: порог держит
    // click живым, а настоящий драг его гасит.
    .clickDistance(8)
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
    });

  const node = viewport
    .append("g")
    .selectAll("g")
    .data(nodes)
    .join("g")
    .attr("cursor", "pointer")
    .call(drag);

  node
    .append("circle")
    .attr("r", (d) => radius + Math.min(compact ? 6 : 10, d.degree * 2))
    .attr("fill", (d) => STATUS_COLORS[d.task.status] ?? "#8a93a6")
    .attr("stroke", "#10141c")
    .attr("stroke-width", 1.5);

  const labels = node
    .append("text")
    .attr("class", "node-ref")
    .text((d) => d.task.ref)
    .attr("font-size", compact ? 9 : 10)
    .attr("fill", "#8a93a6")
    .attr("dx", 12)
    .attr("dy", 4)
    .attr("pointer-events", "none");

  const titles = node
    .append("text")
    .attr("class", "node-title")
    .text((d) => truncate(d.task.title, 34))
    .attr("font-size", 10)
    .attr("fill", "#e6e9ef")
    .attr("dx", 12)
    .attr("dy", 16)
    .attr("pointer-events", "none")
    .attr("display", "none");

  node.append("title").text(
    (d) => `${d.task.ref} — ${d.task.title} (${STATUS_LABELS[d.task.status] ?? d.task.status})`,
  );
  if (onOpenTask !== undefined) {
    node.on("click", (event, d) => {
      if (event.defaultPrevented) return;
      onOpenTask(d.task.ref);
    });
  }

  const applySemanticZoom = (k) => {
    labels.attr("display", (d) => {
      if (k < 0.8) return "none";
      if (compact && d.task.kind !== "initiative" && d.degree < 2) return "none";
      return null;
    });
    titles.attr("display", k >= 1.6 ? null : "none");
  };

  const zoomBehavior = d3
    .zoom()
    .scaleExtent([0.3, 4])
    .on("zoom", (event) => {
      viewport.attr("transform", event.transform);
      applySemanticZoom(event.transform.k);
    });
  svg.call(zoomBehavior);

  // Вписывание: масштаб по bbox узлов, полотно по центру. Пока человек
  // не тронул жестами, раскладка подгоняется сама; после — только кнопкой.
  let userAdjusted = false;
  svg.on("pointerdown.zoomguard", () => {
    userAdjusted = true;
  });

  const fitTransform = () => {
    if (nodes.length === 0) return undefined;
    let x0 = Infinity;
    let y0 = Infinity;
    let x1 = -Infinity;
    let y1 = -Infinity;
    for (const n of nodes) {
      if (n.x === undefined || n.y === undefined) return undefined;
      x0 = Math.min(x0, n.x);
      y0 = Math.min(y0, n.y);
      x1 = Math.max(x1, n.x);
      y1 = Math.max(y1, n.y);
    }
    const bw = Math.max(1, x1 - x0) + 2 * labelRadius;
    const bh = Math.max(1, y1 - y0) + 2 * labelRadius;
    const k = Math.min(Math.min(size.w / bw, size.h / bh), compact ? 1.2 : 1.5);
    return d3.zoomIdentity.translate(size.w / 2 - (k * (x0 + x1)) / 2, size.h / 2 - (k * (y0 + y1)) / 2).scale(k);
  };

  const fit = (animated) => {
    const t = fitTransform();
    if (!t) return;
    applyWorldBounds(t);
    if (animated) svg.transition().duration(350).call(zoomBehavior.transform, t);
    else svg.call(zoomBehavior.transform, t);
  };

  // Границы мира: пан и зум не уводят граф целиком за экран. Обновляются
  // и после жестов человека — на финале симуляции узлы могли дрейфовать
  // за замороженную границу и стать недостижимыми паном.
  const applyWorldBounds = (t) => {
    const [[x0, y0], [x1, y1]] = t.invert([
      [-labelRadius, -labelRadius],
      [size.w + labelRadius, size.h + labelRadius],
    ]);
    zoomBehavior.translateExtent([
      [x0, y0],
      [x1, y1],
    ]);
  };

  let ticks = 0;
  simulation.on("tick", () => {
    link
      .attr("x1", (d) => d.source.x)
      .attr("y1", (d) => d.source.y)
      .attr("x2", (d) => d.target.x)
      .attr("y2", (d) => d.target.y);
    node.attr("transform", (d) => `translate(${d.x},${d.y})`);
    ticks += 1;
    if (!userAdjusted && (ticks === 1 || ticks === 15 || ticks === 40)) fit(false);
  });
  simulation.on("end", () => {
    const t = fitTransform();
    if (!t) return;
    applyWorldBounds(t);
    if (!userAdjusted) svg.transition().duration(350).call(zoomBehavior.transform, t);
  });

  const controls = document.createElement("div");
  controls.className = "graph-controls";
  controls.innerHTML = `
    <button type="button" data-zoom="in" aria-label="Приблизить">+</button>
    <button type="button" data-zoom="out" aria-label="Отдалить">−</button>
    <button type="button" data-zoom="fit" aria-label="Вписать в экран">⤢</button>`;
  wrap.append(controls);
  const zoomBy = (factor) => svg.transition().duration(250).call(zoomBehavior.scaleBy, factor);
  controls.querySelector('[data-zoom="in"]').onclick = () => zoomBy(1.5);
  controls.querySelector('[data-zoom="out"]').onclick = () => zoomBy(1 / 1.5);
  controls.querySelector('[data-zoom="fit"]').onclick = () => fit(true);

  let resizeTimer = null;
  const ro = new ResizeObserver(() => {
    if (resizeTimer !== null) resizeTimer.stop();
    resizeTimer = d3.timeout(() => {
      resizeTimer = null;
      const next = measure();
      if (next.w === size.w && next.h === size.h) return;
      size = next;
      svg.attr("viewBox", `0 0 ${size.w} ${size.h}`).style("height", `${size.h}px`);
      simulation.force("x").x(size.w / 2);
      simulation.force("y").y(size.h / 2);
      fit(false);
    }, 150);
  });
  ro.observe(wrap);

  activeDestroy = () => {
    simulation.stop();
    ro.disconnect();
    if (resizeTimer !== null) resizeTimer.stop();
    svg.on(".zoom", null);
    svg.on("pointerdown.zoomguard", null);
  };
}
