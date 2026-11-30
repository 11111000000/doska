// Путь браузера: модули ядра грузятся с вендоренным zod.
//
// Проверка в node_modules ничего не доказывает: node разрешает bare-импорт
// «zod» из node_modules, а браузер — нет. Здесь bare-импорт заменяется на
// вендоренный (как это делает import map) и модуль грузится из копии
// дистрибутива — ровно так, как в браузере.
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] ?? "dist");
const copy = fs.mkdtempSync("/tmp/doska-dist-");
const vendored = path.join(copy, "vendor", "zod", "index.js");

const walk = (dir) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(path.join(dir, entry.name)) : [path.join(dir, entry.name)],
  );

for (const file of walk(root)) {
  const target = path.join(copy, path.relative(root, file));
  fs.mkdirSync(path.dirname(target), { recursive: true });
  const text = fs
    .readFileSync(file, "utf8")
    .replace(/from\s+"zod"/g, `from "${vendored}"`);
  fs.writeFileSync(target, text);
}

try {
  const core = await import(path.join(copy, "core", "src", "index.js"));
  if (typeof core.DoskaClient !== "function") {
    console.error("ядро загрузилось, но без DoskaClient");
    process.exit(1);
  }
  console.log("ядро грузится с вендоренным zod — путь браузера работает");
} catch (error) {
  console.error("ядро не грузится с вендоренным zod:", error.message);
  process.exit(1);
}
