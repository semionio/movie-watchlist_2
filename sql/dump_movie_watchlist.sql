-- ============================================================================

-- ДАМП БАЗЫ ДАННЫХ movie_watchlist (PostgreSQL 16)

-- Назначение: Полное восстановление схемы, индексов, триггеров, процедур, ролей и данных

-- Команда восстановления: psql -U postgres -d movie_watchlist -f sql/dump_movie_watchlist.sql

-- ============================================================================

-- ============================================================================
-- Файл: 01_schema.sql
-- Описание: DDL-скрипт создания таблиц и ограничений целостности БД movie_watchlist
-- СУБД: PostgreSQL 16
-- ============================================================================

DROP VIEW IF EXISTS v_genre_statistics CASCADE;
DROP VIEW IF EXISTS v_movie_catalog CASCADE;
DROP TABLE IF EXISTS audit_log CASCADE;
DROP TABLE IF EXISTS reviews CASCADE;
DROP TABLE IF EXISTS watchlist_items CASCADE;
DROP TABLE IF EXISTS movie_genres CASCADE;
DROP TABLE IF EXISTS movies CASCADE;
DROP TABLE IF EXISTS genres CASCADE;
DROP TABLE IF EXISTS directors CASCADE;
DROP TABLE IF EXISTS users CASCADE;

-- 1. Пользователи системы
CREATE TABLE users (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username      VARCHAR(50)  NOT NULL UNIQUE,
    email         VARCHAR(150) NOT NULL UNIQUE,
    password_hash TEXT         NOT NULL,
    app_role      VARCHAR(20)  NOT NULL DEFAULT 'operator'
                  CHECK (app_role IN ('admin', 'operator', 'guest')),
    is_active     BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE users IS 'Учётные записи пользователей информационной системы';

-- 2. Справочник режиссёров
CREATE TABLE directors (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name   VARCHAR(150) NOT NULL UNIQUE,
    birth_year  SMALLINT     CHECK (birth_year BETWEEN 1850 AND EXTRACT(YEAR FROM CURRENT_DATE)),
    country     VARCHAR(100) NOT NULL
);

COMMENT ON TABLE directors IS 'Справочник кинорежиссёров';

-- 3. Справочник жанров
CREATE TABLE genres (
    id          SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        VARCHAR(60)  NOT NULL UNIQUE,
    description TEXT
);

COMMENT ON TABLE genres IS 'Классификатор киножанров';

-- 4. Каталог фильмов
CREATE TABLE movies (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title          VARCHAR(200) NOT NULL,
    original_title VARCHAR(200),
    release_year   SMALLINT     NOT NULL CHECK (release_year BETWEEN 1888 AND 2100),
    duration_min   SMALLINT     NOT NULL CHECK (duration_min > 0),
    director_id    BIGINT       REFERENCES directors(id) ON DELETE SET NULL,
    description    TEXT,
    avg_rating     NUMERIC(4,2) NOT NULL DEFAULT 0.00 CHECK (avg_rating BETWEEN 0.00 AND 10.00),
    reviews_count  INTEGER      NOT NULL DEFAULT 0    CHECK (reviews_count >= 0),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE movies IS 'Основной каталог кинофильмов с автообновляемым рейтингом';

-- 5. Связь «многие-ко-многим»: фильмы <-> жанры
CREATE TABLE movie_genres (
    movie_id BIGINT   NOT NULL REFERENCES movies(id) ON DELETE CASCADE,
    genre_id SMALLINT NOT NULL REFERENCES genres(id) ON DELETE RESTRICT,
    PRIMARY KEY (movie_id, genre_id)
);

COMMENT ON TABLE movie_genres IS 'Ассоциативная таблица соответствия фильмов и жанров';

-- 6. Персональный список просмотра (Watchlist)
CREATE TABLE watchlist_items (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    BIGINT      NOT NULL REFERENCES users(id)  ON DELETE CASCADE,
    movie_id   BIGINT      NOT NULL REFERENCES movies(id) ON DELETE CASCADE,
    status     VARCHAR(20) NOT NULL DEFAULT 'planned'
               CHECK (status IN ('planned', 'watching', 'watched', 'dropped')),
    priority   SMALLINT    NOT NULL DEFAULT 3 CHECK (priority BETWEEN 1 AND 5),
    added_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_watchlist_user_movie UNIQUE (user_id, movie_id)
);

COMMENT ON TABLE watchlist_items IS 'Элементы пользовательских списков просмотра';

-- 7. Пользовательские оценки и рецензии
CREATE TABLE reviews (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    BIGINT      NOT NULL REFERENCES users(id)  ON DELETE CASCADE,
    movie_id   BIGINT      NOT NULL REFERENCES movies(id) ON DELETE CASCADE,
    rating     SMALLINT    NOT NULL CHECK (rating BETWEEN 1 AND 10),
    comment    TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_reviews_user_movie UNIQUE (user_id, movie_id)
);

COMMENT ON TABLE reviews IS 'Оценки (1–10) и текстовые рецензии пользователей';

-- 8. Журнал аудита изменений каталога фильмов
CREATE TABLE audit_log (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    table_name  VARCHAR(60) NOT NULL,
    operation   VARCHAR(10) NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    record_id   BIGINT      NOT NULL,
    changed_by  VARCHAR(60) NOT NULL DEFAULT SESSION_USER,
    changed_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    old_data    JSONB,
    new_data    JSONB
);

COMMENT ON TABLE audit_log IS 'Журнал аудита операций INSERT/UPDATE/DELETE над таблицей movies';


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
    p_priority SMALLINT    DEFAULT 3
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
    p_rating   SMALLINT,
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


-- ============================================================================
-- Файл: 04_roles_security.sql
-- Описание: Ролевая модель разграничения прав доступа (GRANT / REVOKE)
-- ============================================================================

-- 1. Отзыв избыточных прав у системной роли PUBLIC
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL PROCEDURES IN SCHEMA public FROM PUBLIC;

-- 2. Идемпотентное создание групповых ролей и учётных записей входа
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_admin')    THEN CREATE ROLE role_admin NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_operator') THEN CREATE ROLE role_operator NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_guest')    THEN CREATE ROLE role_guest NOLOGIN; END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin')    THEN CREATE USER app_admin    WITH PASSWORD 'Admin_Strong_Pass_2026!'; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_operator') THEN CREATE USER app_operator WITH PASSWORD 'Operator_Strong_Pass_2026!'; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_guest')    THEN CREATE USER app_guest    WITH PASSWORD 'Guest_ReadOnly_2026!'; END IF;
END
$$;

-- 3. Права для role_admin (Администратор — полное управление БД и аудитом)
GRANT USAGE, CREATE ON SCHEMA public TO role_admin;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO role_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO role_admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO role_admin;
GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA public TO role_admin;

-- 4. Права для role_operator (Оператор — ведение каталога, списков, рецензий; без удаления справочников и без доступа к audit_log и password_hash)
GRANT USAGE ON SCHEMA public TO role_operator;
GRANT SELECT, INSERT, UPDATE ON directors, genres, movies, movie_genres TO role_operator;
GRANT SELECT, INSERT, UPDATE, DELETE ON watchlist_items, reviews TO role_operator;
GRANT SELECT (id, username, email, app_role, is_active, created_at) ON users TO role_operator;
GRANT SELECT ON v_movie_catalog, v_genre_statistics TO role_operator;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO role_operator;
GRANT EXECUTE ON PROCEDURE sp_upsert_watchlist_item(BIGINT, BIGINT, VARCHAR, SMALLINT) TO role_operator;
GRANT EXECUTE ON PROCEDURE sp_complete_and_rate_movie(BIGINT, BIGINT, SMALLINT, TEXT) TO role_operator;
GRANT EXECUTE ON FUNCTION fn_user_watchlist_report(BIGINT) TO role_operator;
REVOKE ALL ON audit_log FROM role_operator;

-- 5. Права для role_guest (Гость — строго чтение публичного каталога, статистики и отзывов)
GRANT USAGE ON SCHEMA public TO role_guest;
GRANT SELECT ON directors, genres, movies, movie_genres, reviews, v_movie_catalog, v_genre_statistics TO role_guest;
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM role_guest;
REVOKE ALL ON users, watchlist_items, audit_log FROM role_guest;
REVOKE EXECUTE ON PROCEDURE sp_upsert_watchlist_item(BIGINT, BIGINT, VARCHAR, SMALLINT) FROM role_guest;
REVOKE EXECUTE ON PROCEDURE sp_complete_and_rate_movie(BIGINT, BIGINT, SMALLINT, TEXT) FROM role_guest;
REVOKE EXECUTE ON FUNCTION fn_user_watchlist_report(BIGINT) FROM role_guest;

-- 6. Назначение групповых ролей пользователям СУБД
GRANT role_admin    TO app_admin;
GRANT role_operator TO app_operator;
GRANT role_guest    TO app_guest;


-- ============================================================================
-- Файл: 05_seed_data.sql
-- Описание: Начальное наполнение тестовыми данными (демо-пользователи, справочники, фильмы)
-- Демо-пароли (хэшированы PBKDF2-SHA256, 100000 итераций):
--   admin    / admin123
--   operator / operator123
--   guest    / guest123
-- ============================================================================

-- 1. Пользователи
INSERT INTO users (username, email, password_hash, app_role) VALUES
('admin',    'admin@moviewatchlist.local',    'PBKDF2$100000$bXdfc2FsdF9hZG1pbl8yMDI2$5GAin+I0w25d/Qsrzst65P5I60mXowqobQV1eYO6qrc=', 'admin'),
('operator', 'operator@moviewatchlist.local', 'PBKDF2$100000$bXdfc2FsdF9vcGVyXzIwMjY=$i69XOdXFS1ihV4vO+DwD1Ge7xA8tVl7DB7pVuS6zKiY=',  'operator'),
('guest',    'guest@moviewatchlist.local',    'PBKDF2$100000$bXdfc2FsdF9ndWVzdF8yMDI2$vz6wPi5TR9Ls0aePu64C+lJhzE29PVKl3iXj0KexYKI=', 'guest');

-- 2. Режиссёры
INSERT INTO directors (full_name, birth_year, country) VALUES
('Кристофер Нолан',   1970, 'Великобритания'),
('Дени Вильнёв',      1967, 'Канада'),
('Квентин Тарантино', 1963, 'США'),
('Хаяо Миядзаки',     1941, 'Япония'),
('Мартин Скорсезе',   1942, 'США'),
('Дэвид Финчер',      1962, 'США'),
('Пон Чжун Хо',       1969, 'Южная Корея'),
('Андрей Тарковский', 1932, 'СССР'),
('Стэнли Кубрик',     1928, 'США'),
('Ридли Скотт',       1937, 'Великобритания');

-- 3. Жанры
INSERT INTO genres (name, description) VALUES
('Научная фантастика', 'Фильмы о технологиях, космосе и будущем'),
('Драма',              'Психологические и социальные сюжеты'),
('Триллер',            'Напряжённые и остросюжетные картины'),
('Криминал',           'Детективные и криминальные истории'),
('Анимация',           'Полнометражные анимационные произведения'),
('Фэнтези',            'Истории с элементами вымышленных миров'),
('Приключения',        'Путешествия, экспедиции и открытия'),
('Исторический',       'События прошлых эпох и биографии');

-- 4. Фильмы (12 записей)
INSERT INTO movies (title, original_title, release_year, duration_min, director_id, description) VALUES
('Интерстеллар',           'Interstellar',             2014, 169, 1, 'Экспедиция исследователей через червоточину в поисках нового дома для человечества.'),
('Начало',                 'Inception',                2010, 148, 1, 'Специалист по извлечению секретов из подсознания получает задание внедрить идею.'),
('Оппенгеймер',            'Oppenheimer',              2023, 180, 1, 'Биографическая драма о создателе Манхэттенского проекта Роберте Оппенгеймере.'),
('Дюна',                   'Dune: Part One',           2021, 155, 2, 'Наследник благородного дома Атрейдесов отправляется на пустынную планету Арракис.'),
('Бегущий по лезвию 2049', 'Blade Runner 2049',        2017, 164, 2, 'Офицер полиции раскрывает тайну, способную разрушить хрупкий порядок общества будущего.'),
('Криминальное чтиво',     'Pulp Fiction',             1994, 154, 3, 'Переплетающиеся истории нескольких персонажей криминального мира Лос-Анджелеса.'),
('Унесённые призраками',   'Sen to Chihiro no Kamikakushi', 2001, 125, 4, 'Девочка Тихиро попадает в загадочный мир духов и пытается спасти родителей.'),
('Остров проклятых',       'Shutter Island',           2010, 138, 5, 'Федеральный маршал расследует исчезновение пациентки клиники на уединённом острове.'),
('Бойцовский клуб',        'Fight Club',               1999, 139, 6, 'Офисный работник встречает харизматичного бунтаря и меняет взгляд на общество потребления.'),
('Паразиты',               'Gisaengchung',             2019, 132, 7, 'Социальная сатира о столкновении двух семей из противоположных слоёв общества.'),
('Сталкер',                'Сталкер',                  1979, 163, 8, 'Проводник ведёт Писателя и Профессора через загадочную Зону к Комнате желаний.'),
('Чужой',                  'Alien',                    1979, 117, 10,'Экипаж космического буксира «Ностромо» сталкивается с неизвестной формой жизни.');

-- 5. Привязка фильмов к жанрам (M:N)
INSERT INTO movie_genres (movie_id, genre_id) VALUES
(1, 1), (1, 2), (1, 7),
(2, 1), (2, 3),
(3, 2), (3, 8),
(4, 1), (4, 7),
(5, 1), (5, 2), (5, 3),
(6, 4), (6, 2),
(7, 5), (7, 6), (7, 7),
(8, 3), (8, 2),
(9, 2), (9, 3),
(10, 2), (10, 3),
(11, 1), (11, 2),
(12, 1), (12, 3);

-- 6. Списки просмотра и оценки (вызов хранимых процедур для демонстрации их работы)
CALL sp_complete_and_rate_movie(1, 1, 10, 'Эталонная научная фантастика с сильной визуальной и музыкальной частью.');
CALL sp_complete_and_rate_movie(1, 2, 9,  'Многослойный сюжет и блестящая постановка.');
CALL sp_complete_and_rate_movie(1, 4, 9,  'Масштабная экранизация классического романа.');
CALL sp_complete_and_rate_movie(1, 7, 10, 'Шедевр мировой анимации.');
CALL sp_complete_and_rate_movie(1, 10, 9, 'Острая и идеально выстроенная драматургия.');
CALL sp_complete_and_rate_movie(1, 11, 10,'Философское кино вне времени.');

CALL sp_complete_and_rate_movie(2, 1, 9,  'Отличная проработка физических концепций.');
CALL sp_complete_and_rate_movie(2, 2, 10, 'Один из лучших триллеров XXI века.');
CALL sp_complete_and_rate_movie(2, 3, 8,  'Сильная актёрская игра и напряжённый монтаж.');
CALL sp_complete_and_rate_movie(2, 5, 9,  'Атмосферный визуальный стиль Дени Вильнёва.');
CALL sp_complete_and_rate_movie(2, 6, 9,  'Культовые диалоги и нелинейная композиция.');
CALL sp_complete_and_rate_movie(2, 8, 9,  'Непредсказуемая развязка.');
CALL sp_complete_and_rate_movie(2, 9, 9,  'Актуальная социальная критика.');
CALL sp_complete_and_rate_movie(2, 12, 8, 'Классика космического триллера.');

CALL sp_upsert_watchlist_item(2, 4,  'watching', 5);
CALL sp_upsert_watchlist_item(2, 7,  'planned',  4);
CALL sp_upsert_watchlist_item(2, 10, 'planned',  5);
CALL sp_upsert_watchlist_item(2, 11, 'planned',  3);
CALL sp_upsert_watchlist_item(1, 5,  'watching', 4);
CALL sp_upsert_watchlist_item(1, 8,  'planned',  3);
CALL sp_upsert_watchlist_item(1, 12, 'dropped',  2);
