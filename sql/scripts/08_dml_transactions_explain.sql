-- ============================================================================
-- Файл: 08_dml_transactions_explain.sql
-- Описание: DML-операции (INSERT, UPDATE, DELETE, MERGE), транзакции,
--           уровни изоляции, оптимизация запросов (EXPLAIN ANALYZE)
-- СУБД: PostgreSQL 16
-- ============================================================================

-- 1. INSERT с RETURNING: добавление нового фильма в каталог
INSERT INTO movies (title, original_title, release_year, duration_min, director_id, age_rating, description)
VALUES (
    'Оппенгеймер', 'Oppenheimer', 2023, 180,
    (SELECT id FROM directors WHERE full_name = 'Кристофер Нолан' LIMIT 1),
    '16+', 'Биографическая драма о создателе атомной бомбы.'
)
RETURNING id, title, release_year, age_rating;

-- 2. UPDATE с JOIN (FROM в синтаксисе PostgreSQL): пометить фильмы с низким рейтингом без отзывов
UPDATE movies m
SET is_archived = TRUE
FROM directors d
WHERE m.director_id = d.id
  AND m.release_year < 1970
  AND m.reviews_count = 0
  AND m.is_archived = FALSE;

-- 3. DELETE с подзапросом: очистка устаревших успешных проверок старше 90 дней
DELETE FROM health_checks
WHERE checked_at < NOW() - INTERVAL '90 days'
  AND is_available = TRUE
  AND service_id IN (
      SELECT id FROM app_services WHERE is_enabled = TRUE
  );

-- 4. MERGE (поддерживается в PostgreSQL начиная с версии 15)
--    Синхронизация справочника сервисов мониторинга из временной таблицы
CREATE TEMP TABLE tmp_services_sync (
    code               VARCHAR(40),
    service_name       VARCHAR(120),
    endpoint_url       VARCHAR(300),
    check_interval_sec INTEGER
);

INSERT INTO tmp_services_sync VALUES
    ('web_api',     'ASP.NET Core Minimal API v2',           'http://localhost:8080/health', 60),
    ('postgres_db', 'СУБД PostgreSQL 16 (movie_watchlist)',  'tcp://postgres:5432',          30),
    ('ms_access',   'Клиент администратора MS Access (ODBC)', 'odbc://psqlODBC/MovieWatchlist', 300);

MERGE INTO app_services AS target
USING tmp_services_sync AS src
ON target.code = src.code
WHEN MATCHED AND target.service_name <> src.service_name THEN
    UPDATE SET
        service_name       = src.service_name,
        endpoint_url       = src.endpoint_url,
        check_interval_sec = src.check_interval_sec
WHEN NOT MATCHED THEN
    INSERT (code, service_name, endpoint_url, check_interval_sec, current_status)
    VALUES (src.code, src.service_name, src.endpoint_url, src.check_interval_sec, 'unknown');

DROP TABLE tmp_services_sync;

-- 5. Транзакция с точкой сохранения SAVEPOINT и откатом части операций
BEGIN;
    INSERT INTO health_checks (service_id, is_available, http_status, latency_ms)
    VALUES ((SELECT id FROM app_services WHERE code = 'web_api'), TRUE, 200, 42);

    SAVEPOINT sp_before_bad_row;

    -- Ошибочная вставка (недопустимая задержка проверяется CHECK) откатывается только до SAVEPOINT
    DO $$
    BEGIN
        INSERT INTO health_checks (service_id, is_available, http_status, latency_ms)
        VALUES ((SELECT id FROM app_services WHERE code = 'web_api'), TRUE, 200, -15);
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'Поймана ошибка CHECK: %. Откат к sp_before_bad_row.', SQLERRM;
    END $$;

    INSERT INTO health_checks (service_id, is_available, http_status, latency_ms)
    VALUES ((SELECT id FROM app_services WHERE code = 'postgres_db'), TRUE, NULL, 8);
COMMIT;

-- 6. Конкурентный доступ: блокировка строки SELECT ... FOR UPDATE (REPEATABLE READ)
--    Пример: одновременное обновление статуса сервиса из планировщика и API
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
    SELECT id, current_status, last_check_at
    FROM app_services
    WHERE code = 'web_api'
    FOR UPDATE;

    CALL sp_log_health_check('web_api', TRUE, 200, 38, NULL);
COMMIT;

-- 7. Наполнение тестовой выборки health_checks для демонстрации EXPLAIN ANALYZE
--    (выполните перед сравнением планов запросов)
INSERT INTO health_checks (service_id, checked_at, is_available, http_status, latency_ms, error_reason)
SELECT
    s.id,
    NOW() - (g.n || ' minutes')::INTERVAL,
    (g.n % 37 <> 0),
    CASE WHEN g.n % 37 = 0 THEN 503 ELSE 200 END,
    CASE WHEN g.n % 37 = 0 THEN 2400 ELSE 20 + (g.n % 140) END,
    CASE WHEN g.n % 37 = 0 THEN 'Timeout connection to upstream' ELSE NULL END
FROM app_services s
CROSS JOIN generate_series(1, 5000) AS g(n)
WHERE s.code IN ('web_api', 'postgres_db');

ANALYZE health_checks;
ANALYZE movies;

-- 8. Проверка планов выполнения (EXPLAIN ANALYZE)
-- 8.1. Поиск фильмов без учёта регистра с использованием функционального индекса
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, release_year, avg_rating
FROM movies
WHERE LOWER(title) LIKE 'интер%';

-- 8.2. Выборка последних 50 сбоев сервиса с использованием частичного индекса idx_health_checks_unavailable
EXPLAIN (ANALYZE, BUFFERS)
SELECT service_id, checked_at, http_status, latency_ms, error_reason
FROM health_checks
WHERE is_available = FALSE
ORDER BY checked_at DESC
LIMIT 50;

-- 8.3. Расчёт процента доступности сервиса web_api за последние 24 часа
SELECT * FROM fn_calc_availability(
    (SELECT id FROM app_services WHERE code = 'web_api'),
    NOW() - INTERVAL '24 hours',
    NOW()
);
