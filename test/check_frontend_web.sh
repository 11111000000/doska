#!/bin/sh
# Сборка и целостность веб-приложения: зависимости из lockfile, dist
# собирается из исходников, index.html подключает входную точку, ядро,
# экраны и вендоренный D3 на месте. База не нужна.
# Работает из корня репозитория.
set -eu

root=$(pwd)
cd frontend
npm ci --no-audit --no-fund > /dev/null 2>&1
cd apps/web
sh build.sh > /dev/null 2>&1
test -f dist/index.html
grep -q 'src="./app.js"' dist/index.html
grep -q 'groupByUrgency' dist/tasks-view.js
test -f dist/core/src/client.js
# Доска и обзор: файлы на месте, D3 вендорен (ADR §6.4 — единственная
# runtime-зависимость веба), обзор рисует через d3, доска зовёт переходы.
test -f dist/board-view.js
test -f dist/overview-view.js
test -s dist/vendor/d3.min.js
grep -q 'd3.min.js' dist/index.html
grep -q 'window.d3' dist/overview-view.js
grep -q 'transitionTask' dist/board-view.js
# Экран проектов: собран, подключён к навигации и грузится.
test -f dist/projects-view.js
grep -q 'data-screen="projects"' dist/index.html
grep -q 'projects-view.js' dist/app.js
# zod вендорится и подключён import map: браузер не разрешает bare-импорты,
# а node_modules разрешает — поэтому проверка в node проходила, когда веб был
# сломан, и страница висела на «загрузка…».
test -s dist/vendor/zod/index.js
grep -q '"zod": "./vendor/zod/index.js"' dist/index.html
python3 - <<'PYEOF'
import json, pathlib, re

html = pathlib.Path("dist/index.html").read_text(encoding="utf-8")
match = re.search(r'<script type="importmap">(.*?)</script>', html, re.S)
assert match, "в index.html нет import map"
imports = json.loads(match.group(1)).get("imports", {})

bare = set()
for path in pathlib.Path("dist").rglob("*.js"):
    for found in re.finditer(r'from\s+"([^"./][^"]*)"', path.read_text(encoding="utf-8")):
        bare.add(found.group(1))
missing = sorted(bare - set(imports))
assert not missing, f"bare-импорты не покрыты import map: {missing}"
print(f"import map покрывает bare-импорты: {sorted(bare) or 'нет'}")
PYEOF

# Собранные модули должны грузиться: импорт и синтаксис — тоже контракт.
node --input-type=module -e "
import('./dist/board-view.js').then(() => import('./dist/overview-view.js')).then(
  () => import('./dist/projects-view.js'),
).then(
  () => console.log('модули доски, обзора и проектов грузятся'),
  (e) => { console.error(e); process.exit(1); },
);"

# Путь браузера: модули ядра грузятся с вендоренным zod.
node "$root/test/check_web_browser_path.mjs" dist

echo "frontend web: сборка, точка входа, доска и D3-обзор на месте"
