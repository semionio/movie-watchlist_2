-- ============================================================================
-- Миграция: V2__alter_tables_and_roles.sql
-- Описание: Нормализация справочника roles, добавление профиля 1:1 user_profiles,
--           модификация таблиц users, movies, directors (ALTER TABLE)
-- Обратная совместимость: столбец users.app_role временно сохранён
-- СУБД: PostgreSQL 16
-- ============================================================================

BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE version = 'V2') THEN
        RAISE NOTICE 'Миграция V2 уже применена — пропуск.';
        RETURN;
    END IF;

    -- 1. Новый справочник ролей (нормализация до 3НФ)
    CREATE TABLE IF NOT EXISTS roles (
        id          SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        code        VARCHAR(20)  NOT NULL UNIQUE
                    CHECK (code IN ('admin', 'operator', 'guest', 'monitor', 'auditor')),
        title       VARCHAR(80)  NOT NULL,
        description TEXT,
        created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
    );

    COMMENT ON TABLE roles IS 'Нормализованный справочник прикладных ролей ИС';

    INSERT INTO roles (code, title, description) VALUES
        ('admin',    'Администратор', 'Полный доступ к каталогу, аудиту, бэкапам и ролям'),
        ('operator', 'Оператор',      'Ведение каталога, списков просмотра и рецензий без удаления'),
        ('guest',    'Гость',         'Только чтение публичного каталога и отчётов по жанрам'),
        ('monitor',  'Мониторинг',    'Служебная роль сбора проверок доступности и бэкапов'),
        ('auditor',  'Аудитор',       'Чтение журналов аудита, миграций и резервного копирования')
    ON CONFLICT (code) DO NOTHING;

    -- 2. Модификация таблицы users (добавление FK role_id, last_login_at, phone_enc, updated_at)
    ALTER TABLE users
        ADD COLUMN IF NOT EXISTS role_id       SMALLINT    REFERENCES roles(id) ON DELETE RESTRICT,
        ADD COLUMN IF NOT EXISTS last_login_at TIMESTAMPTZ,
        ADD COLUMN IF NOT EXISTS phone_enc     BYTEA,
        ADD COLUMN IF NOT EXISTS updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW();

    -- Заполнение role_id из существующего поля app_role (сохранение данных)
    UPDATE users u
    SET role_id = r.id
    FROM roles r
    WHERE r.code = u.app_role
      AND u.role_id IS NULL;

    ALTER TABLE users
        ALTER COLUMN role_id SET NOT NULL;

    -- 3. Связь 1:1 — расширенный профиль пользователя user_profiles
    CREATE TABLE IF NOT EXISTS user_profiles (
        user_id               BIGINT       PRIMARY KEY
                              REFERENCES users(id) ON DELETE CASCADE,
        display_name          VARCHAR(100) NOT NULL,
        bio                   TEXT,
        preferred_language    VARCHAR(10)  NOT NULL DEFAULT 'ru'
                              CHECK (preferred_language IN ('ru', 'en')),
        notify_on_backup_fail BOOLEAN      NOT NULL DEFAULT FALSE,
        updated_at            TIMESTAMPTZ  NOT NULL DEFAULT NOW()
    );

    COMMENT ON TABLE user_profiles IS 'Расширенный профиль пользователя (связь 1:1 к users)';

    INSERT INTO user_profiles (user_id, display_name, notify_on_backup_fail)
    SELECT id, username, (app_role = 'admin')
    FROM users
    ON CONFLICT (user_id) DO NOTHING;

    -- 4. Модификация таблицы movies (возрастной рейтинг, постер, архивация, updated_at)
    ALTER TABLE movies
        ADD COLUMN IF NOT EXISTS age_rating  VARCHAR(10)  NOT NULL DEFAULT '16+'
                                             CHECK (age_rating IN ('0+', '6+', '12+', '16+', '18+')),
        ADD COLUMN IF NOT EXISTS poster_url  VARCHAR(500),
        ADD COLUMN IF NOT EXISTS is_archived BOOLEAN      NOT NULL DEFAULT FALSE,
        ADD COLUMN IF NOT EXISTS updated_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW();

    -- 5. Модификация таблицы directors (краткая биография)
    ALTER TABLE directors
        ADD COLUMN IF NOT EXISTS bio TEXT;

    -- 6. Индексы на новые внешние ключи и часто фильтруемые поля
    CREATE INDEX IF NOT EXISTS idx_users_role_id
        ON users (role_id);
    CREATE INDEX IF NOT EXISTS idx_movies_active_age
        ON movies (is_archived, age_rating, release_year DESC);

    -- 7. Фиксация миграции
    INSERT INTO schema_migrations (version, description, checksum, execution_ms)
    VALUES ('V2', 'Справочник roles, user_profiles (1:1), ALTER TABLE для users/movies/directors',
            md5('V2__alter_tables_and_roles'), 145);
END $$;

COMMIT;
