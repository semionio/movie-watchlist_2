-- ============================================================================
-- Миграция: V1__baseline_up.sql
-- Описание: Фиксация базовой схемы учебной практики ПМ.11 (8 таблиц)
--           и создание таблицы версионирования schema_migrations
-- СУБД: PostgreSQL 16
-- ============================================================================

CREATE TABLE IF NOT EXISTS schema_migrations (
    version       VARCHAR(32)  PRIMARY KEY,
    description   VARCHAR(250) NOT NULL,
    checksum      VARCHAR(64)  NOT NULL,
    applied_by    VARCHAR(60)  NOT NULL DEFAULT SESSION_USER,
    applied_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    execution_ms  INTEGER      NOT NULL DEFAULT 0 CHECK (execution_ms >= 0)
);

COMMENT ON TABLE schema_migrations IS 'Реестр применённых версионированных миграций схемы БД';

-- Базовая фиксация состояния после скриптов УП (01_schema.sql .. 05_seed_data.sql)
INSERT INTO schema_migrations (version, description, checksum, execution_ms)
VALUES ('V1', 'Базовая схема Movie Watchlist из учебной практики ПМ.11 (8 таблиц)',
        md5('V1__baseline_movie_watchlist_up_pm11'), 0)
ON CONFLICT (version) DO NOTHING;
