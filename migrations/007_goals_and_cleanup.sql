-- Цели: вид задачи «initiative» и связь «implements» (работа реализует цель).
--
-- Новое значение перечисления здесь только объявляется: PostgreSQL не даёт
-- использовать новое значение enum в той же транзакции, где оно добавлено.
-- Поэтому перенос инициатив в цели — отдельным файлом (008).

ALTER TYPE task_kind ADD VALUE IF NOT EXISTS 'initiative';

-- Чистка мёртвой схемы. Правила переходов живут в коде (src/domain/rules.ml),
-- а таблица status_rule не читалась ни разу; оценки трудозатрат в коде тоже
-- не использовались. Применённый файл не правится — удаляем новым файлом.

DROP TABLE IF EXISTS status_rule;

ALTER TABLE task DROP COLUMN IF EXISTS estimate_minutes;

ALTER TABLE task DROP COLUMN IF EXISTS spent_minutes;

-- Связи «инициатива → карточка» (relates_to) становятся «работа → цель»
-- (implements): направление переворачивается, потому что «реализует» читается
-- от работы к цели. Переворачиваются только связи инициатив Teamboard —
-- прочие relates_to (например, из тестов) не трогаются.

UPDATE task_link l
   SET kind = 'implements', from_id = l.to_id, to_id = l.from_id
 WHERE l.kind = 'relates_to'
   AND EXISTS (SELECT 1 FROM task g
                WHERE g.id = l.from_id
                  AND g.source = 'teamboard'
                  AND g.source_ref LIKE 'epic:%');
