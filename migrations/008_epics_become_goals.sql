-- Инициативы Teamboard становятся целями: вид задачи меняется с decision на
-- initiative. Отдельным файлом, потому что новое значение перечисления нельзя
-- использовать в той же транзакции, где оно объявлено (миграция 007).

UPDATE task SET kind = 'initiative'
 WHERE source = 'teamboard' AND source_ref LIKE 'epic:%';
