-- ============================================================================
-- Файл: 09_test_integrity_triggers_security.sql
-- Описание: Тестирование ссылочной целостности, триггеров, процедур и ролей
-- СУБД: PostgreSQL 16
-- ============================================================================

-- 1. Тест ссылочной целостности: попытка вставить дочернюю запись без родителя
DO $$
BEGIN
    INSERT INTO reviews (user_id, movie_id, rating, comment)
    VALUES (1, 999999, 8, 'Тест несуществующего фильма');
EXCEPTION WHEN foreign_key_violation THEN
    RAISE NOTICE '[PASS] FK violation перехвачено: %', SQLERRM;
END $$;

-- 2. Тест ON DELETE RESTRICT: попытка удалить используемый жанр
DO $$
BEGIN
    DELETE FROM genres WHERE name = 'Драма';
EXCEPTION WHEN foreign_key_violation THEN
    RAISE NOTICE '[PASS] ON DELETE RESTRICT для genres сработал: %', SQLERRM;
END $$;

-- 3. Тест ON DELETE SET NULL: удаление тестового режиссёра сохраняет фильм
BEGIN;
    INSERT INTO directors (full_name, birth_year, country)
    VALUES ('Тестовый Режиссёр Удаления', 1980, 'Россия');

    INSERT INTO movies (title, release_year, duration_min, director_id)
    VALUES ('Тестовый фильм SET NULL', 2024, 95,
            (SELECT id FROM directors WHERE full_name = 'Тестовый Режиссёр Удаления'));

    DELETE FROM directors WHERE full_name = 'Тестовый Режиссёр Удаления';

    SELECT title, director_id FROM movies WHERE title = 'Тестовый фильм SET NULL';
    -- Ожидается: director_id IS NULL
ROLLBACK;

-- 4. Тест триггера обновления статуса сервиса (up -> degraded -> down)
CALL sp_log_health_check('web_api', TRUE, 200, 45, NULL);
SELECT code, current_status, last_latency_ms FROM app_services WHERE code = 'web_api';

CALL sp_log_health_check('web_api', TRUE, 200, 1450, 'Медленный отклик БД');
SELECT code, current_status, last_latency_ms FROM app_services WHERE code = 'web_api';

CALL sp_log_health_check('web_api', FALSE, 503, 3000, 'Сервис временно недоступен');
SELECT code, current_status, last_latency_ms FROM app_services WHERE code = 'web_api';

-- 5. Тест триггера запрета удаления из audit_log
DO $$
BEGIN
    DELETE FROM audit_log WHERE id = (SELECT MIN(id) FROM audit_log);
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE '[PASS] Защита журнала audit_log сработала: %', SQLERRM;
END $$;

-- 6. Тест ролевой защиты (выполнять под суперпользователем postgres)
SET ROLE app_guest;
SELECT COUNT(*) AS catalog_visible_to_guest FROM v_movie_catalog;
DO $$
BEGIN
    PERFORM * FROM audit_log LIMIT 1;
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '[PASS] app_guest заблокирован при чтении audit_log (SQLSTATE 42501)';
END $$;
RESET ROLE;

SET ROLE app_auditor;
SELECT COUNT(*) AS audit_rows_visible_to_auditor FROM audit_log;
DO $$
BEGIN
    DELETE FROM movies WHERE id = 1;
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '[PASS] app_auditor заблокирован при DELETE FROM movies (SQLSTATE 42501)';
END $$;
RESET ROLE;
