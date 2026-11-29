// Токен doska из файла: ~/.doska/token (0600).
//
// Файл кладёт команда `doska token create`: секрет не попадает ни в
// настройки плагина, ни в чат, ни в историю команд. Путь — по
// переменной HOME, чтобы тест подставлял временный каталог.

import fs from "node:fs";
import path from "node:path";

export function tokenFromFile(home: string): string {
  try {
    return fs.readFileSync(path.join(home, ".doska", "token"), "utf8").trim();
  } catch {
    return "";
  }
}
