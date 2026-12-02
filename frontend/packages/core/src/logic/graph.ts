// Граф работ: проекция рабочего набора в узлы и рёбра.
//
// Сервер отбирает узлы и рёбра одним условием, но клиент всё равно не
// верит форме: ребро, чей конец не пришёл, не рисуется — иначе force-
// симуляция получит ссылку в пустоту и уронит экран. Степень узла нужна
// виду для размера точки: чем больше связей, тем заметнее задача.

import type { GraphData, GraphLink, Task } from "../types.js";

export interface GraphNode {
  task: Task;
  /** Сколько рёбер трогают задачу. */
  degree: number;
}

export interface GraphEdge {
  from: string;
  to: string;
  kind: GraphLink["kind"];
}

export interface Graph {
  nodes: GraphNode[];
  edges: GraphEdge[];
}

/** Граф без висящих рёбер: узел без степени остаётся, ребро без узла — нет. */
export function buildGraph(data: GraphData): Graph {
  const refs = new Set(data.tasks.map((task) => task.ref));
  const nodes: GraphNode[] = data.tasks.map((task) => ({ task, degree: 0 }));
  const degreeOf = new Map(nodes.map((node) => [node.task.ref, node]));
  const edges: GraphEdge[] = [];
  for (const link of data.links) {
    if (!refs.has(link.from) || !refs.has(link.to)) continue;
    const from = degreeOf.get(link.from);
    const to = degreeOf.get(link.to);
    if (from === undefined || to === undefined) continue;
    from.degree += 1;
    to.degree += 1;
    edges.push({ from: link.from, to: link.to, kind: link.kind });
  }
  return { nodes, edges };
}
