// Обзор трекера: нагрузка по людям и проектам, застрявшие, ждут ответа.
//
// Визуализации — на D3 (единственная runtime-зависимость веба, ADR §6.4):
// данные приходят из GET /api/v1/overview, D3 только рисует по ним и
// состояние не мутирует.

import { STATUS_LABELS } from "./core/src/index.js";

const esc = (s) =>
  String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

const COLORS = {
  open: "#4f8cff",
  in_progress: "#8b5cf6",
  needs_input: "#f59e0b",
  stuck: "#ff6b6b",
  muted: "#3a4356",
  text: "#8a93a6",
};

const truncate = (text, max) => (text.length > max ? `${text.slice(0, max - 1)}…` : text);

/** Фактическая ширина контейнера: viewBox совпадает с пикселями,
    поэтому текст не сжимается вместе с диаграммой на телефоне. */
const chartWidth = (svgNode) => Math.max(300, Math.round(svgNode.parentElement?.clientWidth || 620));

export function renderOverview(root, { overview, onOpenTask }) {
  const d3 = window.d3;
  if (!d3) {
    root.innerHTML = "<p class='error'>D3 не загрузился: сборка веба без vendor/d3.min.js</p>";
    return;
  }

  const totals = overview.totals;
  root.innerHTML = `
    <h2>Обзор</h2>
    <div class="metrics">
      ${metric("Открыто", totals.open_tasks)}
      ${metric("В работе", totals.in_progress)}
      ${metric("Заблокировано", totals.blocked)}
      ${metric("Ждут ответа", totals.needs_input)}
      ${metric("Без исполнителя", totals.unassigned)}
      ${metric("Без проекта", totals.without_project)}
    </div>
    <div class="charts">
      <figure><figcaption>Нагрузка по людям (открытые задачи)</figcaption>
        <svg id="wip-chart" role="img" aria-label="Нагрузка по людям"></svg></figure>
      <figure><figcaption>Нагрузка по проектам (топ-12 по открытым задачам)</figcaption>
        <svg id="project-chart" role="img" aria-label="Нагрузка по проектам"></svg></figure>
    </div>
    <div class="lists">
      <section><h3>Застряли (${overview.stuck.length})</h3>${agedList(overview.stuck, onOpenTask)}</section>
      <section><h3>Ждут ответа (${overview.needs_input.length})</h3>${agedList(overview.needs_input, onOpenTask)}</section>
    </div>`;

  drawWip(d3, root.querySelector("#wip-chart"), overview.wip_by_actor);
  drawProjects(d3, root.querySelector("#project-chart"), overview.by_project);
}

function metric(label, value) {
  return `<div class="metric"><div class="metric-value">${value}</div><div class="metric-label">${esc(label)}</div></div>`;
}

function agedList(items, onOpenTask) {
  if (items.length === 0) return "<p>пусто</p>";
  return `<ul>${items
    .map(
      (item) => `<li><a href="#" data-ref="${esc(item.task.ref)}">${esc(item.task.ref)}</a> — ${esc(
        item.task.title,
      )} <span class="muted">${esc(STATUS_LABELS[item.task.status] ?? item.task.status)} · ${item.age_days} дн</span></li>`,
    )
    .join("")}</ul>`;
}

function drawWip(d3, svgNode, actors) {
  // Рисуем через d3-выделение: DOM-узел сам не умеет ни selectAll, ни attr.
  const svg = d3.select(svgNode);
  svg.selectAll("*").remove();
  const width = chartWidth(svgNode);
  const rowHeight = 30;
  const height = Math.max(120, actors.length * rowHeight + 36);
  svg.attr("viewBox", `0 0 ${width} ${height}`).attr("width", "100%");

  const max = d3.max(actors, (a) => a.open_tasks) ?? 0;
  const x = d3.scaleLinear().domain([0, Math.max(1, max)]).range([140, width - 12]);
  const y = d3.scaleBand().domain(actors.map((a) => a.display_name || a.handle)).range([8, height - 28]).padding(0.16);

  const chart = svg.append("g");

  chart
    .selectAll("g.actor")
    .data(actors)
    .join("g")
    .attr("class", "actor")
    .attr("transform", (a) => `translate(0, ${y(a.display_name || a.handle)})`)
    .each(function (a) {
      const row = d3.select(this);
      const rest = Math.max(0, a.open_tasks - a.in_progress - a.needs_input);
      const segments = [
        { value: rest, color: COLORS.muted, title: "открытые" },
        { value: a.in_progress, color: COLORS.in_progress, title: "в работе" },
        { value: a.needs_input, color: COLORS.needs_input, title: "ждут ответа" },
      ];
      let offset = 0;
      segments.forEach((segment) => {
        if (segment.value <= 0) return;
        row
          .append("rect")
          .attr("x", x(offset))
          .attr("y", 0)
          .attr("height", y.bandwidth())
          .attr("width", Math.max(0, x(segment.value) - x(0)))
          .attr("fill", segment.color)
          .append("title")
          .text(`${segment.title}: ${segment.value}`);
        offset += segment.value;
      });
      row
        .append("text")
        // Имя стоит в левом поле (шкала начинается с 140), а не за полотном:
        // при x = -8 текст уезжал за границу svg, и столбцы оставались без
        // подписей — не видно, кто перегружен.
        .attr("x", 132)
        .attr("y", y.bandwidth() / 2 + 4)
        .attr("text-anchor", "end")
        .attr("fill", COLORS.text)
        .attr("font-size", 12)
        .text(a.display_name || a.handle);
    });

  svg
    .append("g")
    .attr("transform", `translate(0, ${height - 18})`)
    .call(d3.axisBottom(x).ticks(5))
    .call((g) => g.selectAll("text").attr("fill", COLORS.text))
    .call((g) => g.selectAll("line,path").attr("stroke", COLORS.border ?? "#263041"));
}

function drawProjects(d3, svgNode, projects) {
  const svg = d3.select(svgNode);
  svg.selectAll("*").remove();
  // Показываем верхушку: проектов больше сотни, и подписи каждого не
  // помещаются — длинный хвост нечего разглядывать, а полосы уезжают в
  // пиксельную ширину. Сортировка по нагрузке приходит с сервера.
  const shown = projects.slice(0, 12);
  const width = chartWidth(svgNode);
  if (width < 520) return drawProjectsNarrow(d3, svg, shown, width);

  const height = 240;
  svg.attr("viewBox", `0 0 ${width} ${height}`).attr("width", "100%");

  const x = d3.scaleBand().domain(shown.map((p) => p.key)).range([10, width - 10]).padding(0.25);
  const y = d3.scaleLinear().domain([0, d3.max(shown, (p) => p.open_tasks) ?? 1]).nice().range([height - 40, 10]);

  const chart = svg.append("g");
  chart
    .selectAll("rect.open")
    .data(shown)
    .join("rect")
    .attr("class", "open")
    .attr("x", (p) => x(p.key))
    .attr("y", (p) => y(p.open_tasks))
    .attr("width", x.bandwidth())
    .attr("height", (p) => height - 40 - y(p.open_tasks))
    .attr("fill", COLORS.open)
    .append("title")
    .text((p) => `${p.name}: ${p.open_tasks}`);

  chart
    .selectAll("rect.stuck")
    .data(shown.filter((p) => p.stuck > 0))
    .join("rect")
    .attr("class", "stuck")
    .attr("x", (p) => x(p.key) + x.bandwidth() * 0.62)
    .attr("y", (p) => y(p.stuck))
    .attr("width", x.bandwidth() * 0.38)
    .attr("height", (p) => height - 40 - y(p.stuck))
    .attr("fill", COLORS.stuck)
    .append("title")
    .text((p) => `${p.name}: застряло ${p.stuck}`);

  chart
    .selectAll("text.label")
    .data(shown)
    .join("text")
    .attr("class", "label")
    .attr("x", (p) => (x(p.key) ?? 0) + x.bandwidth() / 2)
    .attr("y", height - 22)
    // Подписи повёрнуты: ключи проектов длинные, и прямо они наезжают
    // друг на друга даже двенадцати штук.
    .attr("text-anchor", "end")
    .attr(
      "transform",
      (p) => `rotate(-45, ${(x(p.key) ?? 0) + x.bandwidth() / 2}, ${height - 22})`,
    )
    .attr("fill", COLORS.text)
    .attr("font-size", 11)
    .text((p) => p.key);

  svg
    .append("g")
    .attr("transform", "translate(0, 0)")
    .call(d3.axisLeft(y).ticks(4))
    .call((g) => g.selectAll("text").attr("fill", COLORS.text))
    .call((g) => g.selectAll("line,path").attr("stroke", "#263041"));
}

/** Узкий экран: горизонтальные полосы, подпись слева в пиксельном масштабе —
    повёрнутые подписи на телефоне нечитаемы. */
function drawProjectsNarrow(d3, svg, shown, width) {
  const labelW = 110;
  const rowH = 26;
  const height = shown.length * rowH + 16;
  svg.attr("viewBox", `0 0 ${width} ${height}`).attr("width", "100%").attr("height", height);

  const max = d3.max(shown, (p) => p.open_tasks) ?? 1;
  const x = d3.scaleLinear().domain([0, Math.max(1, max)]).range([labelW, width - 34]);
  const y = d3.scaleBand().domain(shown.map((p) => p.key)).range([6, height - 10]).padding(0.18);

  svg
    .selectAll("g.row")
    .data(shown)
    .join("g")
    .attr("class", "row")
    .attr("transform", (p) => `translate(0, ${y(p.key)})`)
    .each(function (p) {
      const row = d3.select(this);
      row
        .append("rect")
        .attr("x", x(0))
        .attr("y", 0)
        .attr("height", y.bandwidth())
        .attr("width", Math.max(0, x(p.open_tasks) - x(0)))
        .attr("fill", COLORS.open)
        .append("title")
        .text(`${p.name}: открытых ${p.open_tasks}`);
      if (p.stuck > 0) {
        row
          .append("rect")
          .attr("x", x(p.open_tasks - p.stuck))
          .attr("y", 0)
          .attr("height", y.bandwidth())
          .attr("width", Math.max(0, x(p.stuck) - x(0)))
          .attr("fill", COLORS.stuck)
          .append("title")
          .text(`${p.name}: застряло ${p.stuck}`);
      }
      row
        .append("text")
        .attr("x", 6)
        .attr("y", y.bandwidth() / 2 + 4)
        .attr("fill", COLORS.text)
        .attr("font-size", 11)
        .text(truncate(p.key, 13));
      row
        .append("text")
        .attr("x", x(p.open_tasks) + 4)
        .attr("y", y.bandwidth() / 2 + 4)
        .attr("fill", COLORS.text)
        .attr("font-size", 10)
        .text(p.open_tasks);
    });
}
