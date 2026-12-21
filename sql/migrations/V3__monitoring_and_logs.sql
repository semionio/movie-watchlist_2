-- ============================================================================
-- Миграция: V3__monitoring_and_logs.sql
-- Описание: Служебный модуль мониторинга доступности подсистем Movie Watchlist
--           (app_services, health_checks) и журнал резервного копирования backup_log
-- СУБД: PostgreSQL 16
-- ============================================================================

BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE version = 'V3') THEN
        RAISE NOTICE 'Миграция V3 уже применена — пропуск.';
        RETURN;
    END IF;

    -- 1. Реестр контролируемых сервисов/компонентов системы
    CREATE TABLE IF NOT EXISTS app_services (
        id                 SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        code               VARCHAR(40)  NOT NULL UNIQUE,
        service_name       VARCHAR(120) NOT NULL,
        endpoint_url       VARCHAR(300) NOT NULL,
        check_interval_sec INTEGER      NOT NULL DEFAULT 60
                           CHECK (check_interval_sec >= 10),
        current_status     VARCHAR(16)  NOT NULL DEFAULT 'unknown'
                           CHECK (current_status IN ('up', 'degraded', 'down', 'unknown')),
        last_check_at      TIMESTAMPTZ,
        last_latency_ms    INTEGER      CHECK (last_latency_ms >= 0),
        is_enabled         BOOLEAN      NOT NULL DEFAULT TRUE,
        created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
        updated_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW()
    );

    COMMENT ON TABLE app_services IS 'Контролируемые компоненты информационной системы Movie Watchlist';

    -- 2. Журнал проверок доступности сервисов (health_checks)
    CREATE TABLE IF NOT EXISTS health_checks (
        id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        service_id   SMALLINT    NOT NULL REFERENCES app_services(id) ON DELETE CASCADE,
        checked_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        is_available BOOLEAN     NOT NULL,
        http_status  SMALLINT    CHECK (http_status BETWEEN 100 AND 599),
        latency_ms   INTEGER     CHECK (latency_ms >= 0)
    );

    COMMENT ON TABLE health_checks IS 'Результаты периодических проверок доступности сервисов';

    -- Демонстрация ALTER TABLE на новой таблице: добавление поля причины сбоя error_reason
    ALTER TABLE health_checks
        ADD COLUMN IF NOT EXISTS error_reason VARCHAR(500);

    -- 3. Журнал выполнения процедур резервного копирования
    CREATE TABLE IF NOT EXISTS backup_log (
        id               BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        backup_type      VARCHAR(20)  NOT NULL
                         CHECK (backup_type IN ('full', 'incremental', 'schema_only')),
        file_name        VARCHAR(260) NOT NULL,
        file_size_bytes  BIGINT       NOT NULL DEFAULT 0 CHECK (file_size_bytes >= 0),
        duration_ms      INTEGER      NOT NULL DEFAULT 0 CHECK (duration_ms >= 0),
        status           VARCHAR(16)  NOT NULL
                         CHECK (status IN ('running', 'success', 'failed')),
        restore_verified BOOLEAN      NOT NULL DEFAULT FALSE,
        started_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
        finished_at      TIMESTAMPTZ,
        initiated_by     VARCHAR(60)  NOT NULL DEFAULT SESSION_USER,
        error_message    TEXT,
        CONSTRAINT chk_backup_finished_after_start
            CHECK (finished_at IS NULL OR finished_at >= started_at)
    );

    COMMENT ON TABLE backup_log IS 'Журнал выполнения и верификации резервных копий PostgreSQL';

    -- 4. Целевые индексы для мониторинга и бэкапов
    CREATE INDEX IF NOT EXISTS idx_health_checks_service_time
        ON health_checks (service_id, checked_at DESC);
    CREATE INDEX IF NOT EXISTS idx_health_checks_unavailable
        ON health_checks (checked_at DESC)
        WHERE is_available = FALSE; -- Частичный индекс для быстрого поиска сбоев
    CREATE INDEX IF NOT EXISTS idx_backup_log_started_at
        ON backup_log (started_at DESC);

    -- 5. Начальное наполнение перечня сервисов
    INSERT INTO app_services (code, service_name, endpoint_url, check_interval_sec, current_status)
    VALUES
        ('web_api',     'ASP.NET Core Minimal API',            'http://localhost:8080/health', 60,   'unknown'),
        ('postgres_db', 'СУБД PostgreSQL 16 (movie_watchlist)', 'tcp://postgres:5432',          30,   'unknown'),
        ('static_ui',   'Веб-клиент каталога (wwwroot)',        'http://localhost:8080/',       120,  'unknown'),
        ('backup_job',  'Планировщик резервного копирования',   'local://scripts/backup_pg.ps1', 86400, 'unknown')
    ON CONFLICT (code) DO NOTHING;

    INSERT INTO schema_migrations (version, description, checksum, execution_ms)
    VALUES ('V3', 'Таблицы мониторинга app_services, health_checks (+ error_reason) и backup_log',
            md5('V3__monitoring_and_logs'), 98);
END $$;

COMMIT;
