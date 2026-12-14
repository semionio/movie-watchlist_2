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
