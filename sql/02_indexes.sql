-- ============================================================================
-- Файл: 02_indexes.sql
-- Описание: Создание целевых индексов для ускорения поиска, JOIN и отчётов
-- ============================================================================

-- 1. Функциональный индекс для регистронезависимого поиска фильмов по названию
CREATE INDEX idx_movies_title_lower
    ON movies (LOWER(title));

-- 2. Составной индекс для фильтрации каталога по году выпуска и сортировки по рейтингу
CREATE INDEX idx_movies_year_rating
    ON movies (release_year DESC, avg_rating DESC);

-- 3. Индекс по внешнему ключу director_id для ускорения JOIN movies <-> directors
CREATE INDEX idx_movies_director_id
    ON movies (director_id);

-- 4. Индекс для обратного поиска фильмов по жанру в таблице M:N
CREATE INDEX idx_movie_genres_genre_id
    ON movie_genres (genre_id);

-- 5. Составной рабочий индекс списка просмотра: фильтрация по пользователю, статусу и приоритету
CREATE INDEX idx_watchlist_user_status
    ON watchlist_items (user_id, status, priority DESC);

-- 6. Индекс по внешнему ключу movie_id для быстрого пересчёта рейтинга в триггере и выборки рецензий
CREATE INDEX idx_reviews_movie_id
    ON reviews (movie_id);

-- 7. Индекс для хронологической выборки журнала аудита администратором
CREATE INDEX idx_audit_log_changed_at
    ON audit_log (changed_at DESC);
