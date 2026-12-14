-- ============================================================================
-- Файл: 03_triggers_procedures.sql
-- Описание: Триггерные функции, триггеры, хранимые процедуры, функции и представления
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. ТРИГГЕРНАЯ ФУНКЦИЯ: автоматическое обновление поля updated_at
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_watchlist_set_updated_at
BEFORE UPDATE ON watchlist_items
FOR EACH ROW
EXECUTE FUNCTION fn_set_updated_at();

CREATE TRIGGER trg_reviews_set_updated_at
BEFORE UPDATE ON reviews
FOR EACH ROW
EXECUTE FUNCTION fn_set_updated_at();

-- ----------------------------------------------------------------------------
-- 2. ТРИГГЕРНАЯ ФУНКЦИЯ: автоматический пересчёт рейтинга и числа отзывов фильма
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_recalc_movie_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_movie_id BIGINT;
BEGIN
    v_movie_id := COALESCE(NEW.movie_id, OLD.movie_id);

    UPDATE movies m
    SET
        avg_rating    = COALESCE((SELECT ROUND(AVG(r.rating)::NUMERIC, 2) FROM reviews r WHERE r.movie_id = v_movie_id), 0.00),
        reviews_count = (SELECT COUNT(*) FROM reviews r WHERE r.movie_id = v_movie_id)
    WHERE m.id = v_movie_id;

    -- Если при UPDATE изменилась привязка рецензии к фильму, пересчитываем прежний фильм
    IF TG_OP = 'UPDATE' AND OLD.movie_id <> NEW.movie_id THEN
        UPDATE movies m
        SET
            avg_rating    = COALESCE((SELECT ROUND(AVG(r.rating)::NUMERIC, 2) FROM reviews r WHERE r.movie_id = OLD.movie_id), 0.00),
            reviews_count = (SELECT COUNT(*) FROM reviews r WHERE r.movie_id = OLD.movie_id)
        WHERE m.id = OLD.movie_id;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_reviews_recalc_rating
AFTER INSERT OR UPDATE OR DELETE ON reviews
FOR EACH ROW
EXECUTE FUNCTION fn_recalc_movie_rating();

-- ----------------------------------------------------------------------------
-- 3. ТРИГГЕРНАЯ ФУНКЦИЯ: аудит изменений каталога фильмов (SECURITY DEFINER)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_audit_movies()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (table_name, operation, record_id, changed_by, new_data)
        VALUES ('movies', 'INSERT', NEW.id, SESSION_USER, to_jsonb(NEW));
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        -- Не логируем служебный пересчёт рейтинга без изменения метаданных фильма
        IF OLD.title = NEW.title
           AND COALESCE(OLD.original_title, '') = COALESCE(NEW.original_title, '')
           AND OLD.release_year = NEW.release_year
           AND OLD.duration_min = NEW.duration_min
           AND COALESCE(OLD.director_id, -1) = COALESCE(NEW.director_id, -1)
           AND COALESCE(OLD.description, '') = COALESCE(NEW.description, '') THEN
            RETURN NEW;
        END IF;

        INSERT INTO audit_log (table_name, operation, record_id, changed_by, old_data, new_data)
        VALUES ('movies', 'UPDATE', NEW.id, SESSION_USER, to_jsonb(OLD), to_jsonb(NEW));
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO audit_log (table_name, operation, record_id, changed_by, old_data)
        VALUES ('movies', 'DELETE', OLD.id, SESSION_USER, to_jsonb(OLD));
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_movies_audit
AFTER INSERT OR UPDATE OR DELETE ON movies
FOR EACH ROW
EXECUTE FUNCTION fn_audit_movies();

-- ----------------------------------------------------------------------------
-- 4. ХРАНИМАЯ ПРОЦЕДУРА: добавление или обновление позиции в списке просмотра
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_upsert_watchlist_item(
    p_user_id  BIGINT,
    p_movie_id BIGINT,
    p_status   VARCHAR(20) DEFAULT 'planned',
    p_priority INTEGER    DEFAULT 3
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_status NOT IN ('planned', 'watching', 'watched', 'dropped') THEN
        RAISE EXCEPTION 'Недопустимый статус просмотра: %', p_status;
    END IF;

    IF p_priority < 1 OR p_priority > 5 THEN
        RAISE EXCEPTION 'Приоритет должен находиться в диапазоне от 1 до 5 (получено: %)', p_priority;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_user_id AND is_active = TRUE) THEN
        RAISE EXCEPTION 'Активный пользователь с ID % не найден', p_user_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM movies WHERE id = p_movie_id) THEN
        RAISE EXCEPTION 'Фильм с ID % не найден в каталоге', p_movie_id;
    END IF;

    INSERT INTO watchlist_items (user_id, movie_id, status, priority)
    VALUES (p_user_id, p_movie_id, p_status, p_priority)
    ON CONFLICT (user_id, movie_id)
    DO UPDATE SET
        status   = EXCLUDED.status,
        priority = EXCLUDED.priority;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. ХРАНИМАЯ ПРОЦЕДУРА: отметка фильма просмотренным с выставлением оценки
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_complete_and_rate_movie(
    p_user_id  BIGINT,
    p_movie_id BIGINT,
    p_rating   INTEGER,
    p_comment  TEXT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_rating < 1 OR p_rating > 10 THEN
        RAISE EXCEPTION 'Оценка должна находиться в диапазоне от 1 до 10 (получено: %)', p_rating;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_user_id AND is_active = TRUE) THEN
        RAISE EXCEPTION 'Активный пользователь с ID % не найден', p_user_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM movies WHERE id = p_movie_id) THEN
        RAISE EXCEPTION 'Фильм с ID % не найден в каталоге', p_movie_id;
    END IF;

    -- 1. Устанавливаем статус watched в списке просмотра
    INSERT INTO watchlist_items (user_id, movie_id, status, priority)
    VALUES (p_user_id, p_movie_id, 'watched', 1)
    ON CONFLICT (user_id, movie_id)
    DO UPDATE SET status = 'watched';

    -- 2. Сохраняем оценку и комментарий (триггер trg_reviews_recalc_rating пересчитает avg_rating)
    INSERT INTO reviews (user_id, movie_id, rating, comment)
    VALUES (p_user_id, p_movie_id, p_rating, p_comment)
    ON CONFLICT (user_id, movie_id)
    DO UPDATE SET
        rating  = EXCLUDED.rating,
        comment = EXCLUDED.comment;
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. ТАБЛИЧНАЯ ФУНКЦИЯ: персональная статистика списка просмотра пользователя
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_user_watchlist_report(p_user_id BIGINT)
RETURNS TABLE (
    status           VARCHAR(20),
    movies_count     BIGINT,
    total_minutes    BIGINT,
    avg_user_rating  NUMERIC(4,2)
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        w.status,
        COUNT(*)                                     AS movies_count,
        COALESCE(SUM(m.duration_min), 0)             AS total_minutes,
        COALESCE(ROUND(AVG(r.rating)::NUMERIC, 2), 0.00) AS avg_user_rating
    FROM watchlist_items w
    JOIN movies m ON m.id = w.movie_id
    LEFT JOIN reviews r ON r.user_id = w.user_id AND r.movie_id = w.movie_id
    WHERE w.user_id = p_user_id
    GROUP BY w.status
    ORDER BY movies_count DESC;
$$;

-- ----------------------------------------------------------------------------
-- 7. ПРЕДСТАВЛЕНИЯ (VIEWS) для каталога и сводной аналитики
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_movie_catalog AS
SELECT
    m.id,
    m.title,
    m.original_title,
    m.release_year,
    m.duration_min,
    m.director_id,
    COALESCE(d.full_name, 'Не указан') AS director_name,
    COALESCE(STRING_AGG(g.name, ', ' ORDER BY g.name), 'Без жанра') AS genres_list,
    m.description,
    m.avg_rating,
    m.reviews_count,
    m.created_at
FROM movies m
LEFT JOIN directors d     ON d.id = m.director_id
LEFT JOIN movie_genres mg ON mg.movie_id = m.id
LEFT JOIN genres g        ON g.id = mg.genre_id
GROUP BY m.id, d.full_name;

CREATE OR REPLACE VIEW v_genre_statistics AS
SELECT
    g.id                                               AS genre_id,
    g.name                                             AS genre_name,
    COUNT(DISTINCT mg.movie_id)                        AS movies_count,
    COALESCE(ROUND(AVG(m.duration_min)::NUMERIC, 1), 0) AS avg_duration_min,
    COALESCE(ROUND(AVG(NULLIF(m.avg_rating, 0))::NUMERIC, 2), 0.00) AS avg_genre_rating,
    DENSE_RANK() OVER (ORDER BY COUNT(DISTINCT mg.movie_id) DESC, COALESCE(AVG(NULLIF(m.avg_rating, 0)), 0) DESC) AS popularity_rank
FROM genres g
LEFT JOIN movie_genres mg ON mg.genre_id = g.id
LEFT JOIN movies m        ON m.id = mg.movie_id
GROUP BY g.id, g.name;
