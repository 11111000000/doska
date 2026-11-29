// Экран «Цели»: достижение целей, а не движение карточек.
//
// Здесь показывается прогресс: сколько работ цели закрыто, какие работы
// остались и где путь перекрыт. Прогресс считает сервер (ADR §6.1) —
// экран его показывает, а не считает заново.

import { STATUS_LABELS } from "./core/src/index.js";

const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

function bar(percent) {
  const value = Math.max(0, Math.min(100, percent));
  return `<span class="goal-bar"><span class="goal-fill" style="width:${value}%"></span></span>`;
}

function workLine(task) {
  return `<li><a data-ref="${esc(task.ref)}">${esc(task.ref)}</a> — ${esc(task.title)}
    <span class="muted">${STATUS_LABELS[task.status] ?? task.status}</span></li>`;
}

export function renderGoals(root, { goals, onOpenTask }) {
  if (goals.length === 0) {
    root.innerHTML = "<h2>Цели</h2><p>Целей нет. Цель — задача вида «цель»; работы привязываются к ней связью «реализует».</p>";
    return;
  }
  let html = `<h2>Цели — ${goals.length}</h2>`;
  for (const item of goals) {
    const goal = item.goal;
    html += `<section class="goal">
      <h3><a data-ref="${esc(goal.ref)}">${esc(goal.ref)}</a> — ${esc(goal.title)}</h3>
      <div class="goal-head">${bar(item.percent)}
        <span class="muted">${item.percent}% · закрыто ${item.done} из ${item.total} работ · ${STATUS_LABELS[goal.status] ?? goal.status}${goal.project ? " · " + esc(goal.project) : ""}</span>
      </div>`;
    if (item.blockers.length > 0) {
      html += `<p class="goal-blocked">Путь перекрыт:</p><ul>`;
      for (const blocker of item.blockers) html += workLine(blocker);
      html += "</ul>";
    }
    if (item.implementing.length > 0) {
      html += `<details><summary>Работы — ${item.implementing.length}</summary><ul>`;
      for (const work of item.implementing) html += workLine(work);
      html += "</ul></details>";
    }
    html += "</section>";
  }
  root.innerHTML = html;
  root.querySelectorAll("a[data-ref]").forEach((link) => {
    link.onclick = () => onOpenTask(link.dataset.ref);
  });
}
