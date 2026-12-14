-- ============================================================================
-- Файл: 06_reports_queries.sql
-- Описание: Комплекс аналитических и отчётных SQL-запросов системы
-- ============================================================================

-- Запрос 1. Поиск фильмов по подстроке названия с использованием функционального индекса
SELECT id, title, release_year, director_name, genres_list, avg_rating
FROM v_movie_catalog
WHERE LOWER(title) LIKE LOWER('%интер%')
ORDER BY avg_rating DESC;

-- Запрос 2. Отчёт №1 — Сводная статистика каталога по жанрам с оконным ранжированием
SELECT genre_name, movies_count, avg_duration_min, avg_genre_rating, popularity_rank
FROM v_genre_statistics
ORDER BY popularity_rank, genre_name;

-- Запрос 3. Отчёт №2 — Персональная статистика списка просмотра пользователя (табличная функция)
SELECT status, movies_count, total_minutes, ROUND(total_minutes / 60.0, 1) AS total_hours, avg_user_rating
FROM fn_user_watchlist_report(2);

-- Запрос 4. Отчёт №3 — Рейтинг фильмов с порогом числа рецензий и группировкой по режиссёрам
SELECT
    m.title,
    m.release_year,
    COALESCE(d.full_name, 'Не указан') AS director_name,
    m.avg_rating,
    m.reviews_count
FROM movies m
LEFT JOIN directors d ON d.id = m.director_id
WHERE m.release_year BETWEEN 1975 AND 2026
  AND m.reviews_count >= 1
ORDER BY m.avg_rating DESC, m.reviews_count DESC;

-- Запрос 5. Сводка по режиссёрам с использованием GROUP BY и HAVING
SELECT
    d.full_name,
    d.country,
    COUNT(m.id) AS films_count,
    ROUND(AVG(NULLIF(m.avg_rating, 0))::NUMERIC, 2) AS director_avg_rating
FROM directors d
JOIN movies m ON m.director_id = d.id
GROUP BY d.id, d.full_name, d.country
HAVING COUNT(m.id) >= 1
ORDER BY director_avg_rating DESC NULLS LAST, films_count DESC;

-- Запрос 6. Отчёт №4 — Журнал аудита изменений каталога (только для role_admin)
SELECT id, table_name, operation, record_id, changed_by, changed_at
FROM audit_log
ORDER BY changed_at DESC
LIMIT 50;
