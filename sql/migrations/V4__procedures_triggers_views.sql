-- ============================================================================
-- Миграция: V4__procedures_triggers_views.sql
-- Описание: Функции расчёта доступности, триггер обновления статуса сервиса,
--           триггер защиты audit_log, statement-level триггер, представления
-- СУБД: PostgreSQL 16
-- ============================================================================

BEGIN;

-- 1. Подключение автообновления updated_at к новым и изменённым таблицам
DROP TRIGGER IF EXISTS trg_users_set_updated_at ON users;
CREATE TRIGGER trg_users_set_updated_at
    BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

DROP TRIGGER IF EXISTS trg_movies_set_updated_at ON movies;
CREATE TRIGGER trg_movies_set_updated_at
    BEFORE UPDATE ON movies FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

DROP TRIGGER IF EXISTS trg_app_services_set_updated_at ON app_services;
CREATE TRIGGER trg_app_services_set_updated_at
    BEFORE UPDATE ON app_services FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

DROP TRIGGER IF EXISTS trg_user_profiles_set_updated_at ON user_profiles;
CREATE TRIGGER trg_user_profiles_set_updated_at
    BEFORE UPDATE ON user_profiles FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

-- 2. Хранимая функция расчёта процента доступности сервиса за период
CREATE OR REPLACE FUNCTION fn_calc_availability(
    p_service_id SMALLINT,
    p_from       TIMESTAMPTZ,
    p_to         TIMESTAMPTZ
)
RETURNS TABLE (
    service_code    VARCHAR(40),
    service_name    VARCHAR(120),
    total_checks    BIGINT,
    ok_checks       BIGINT,
    failed_checks   BIGINT,
    availability_pct NUMERIC(5,2),
    avg_latency_ms  NUMERIC(10,2),
    max_latency_ms  INTEGER
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    -- Проверка корректности границ временного интервала
    IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
        RAISE EXCEPTION 'Некорректный период расчёта доступности: начало (%) должно быть меньше окончания (%)',
            p_from, p_to;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM app_services WHERE id = p_service_id) THEN
        RAISE EXCEPTION 'Сервис с идентификатором % не найден в таблице app_services', p_service_id;
    END IF;

    RETURN QUERY
    SELECT
        s.code,
        s.service_name,
        COUNT(h.id) AS total_checks,
        COUNT(h.id) FILTER (WHERE h.is_available = TRUE) AS ok_checks,
        COUNT(h.id) FILTER (WHERE h.is_available = FALSE) AS failed_checks,
        COALESCE(
            ROUND(
                (COUNT(h.id) FILTER (WHERE h.is_available = TRUE)::NUMERIC
                 / NULLIF(COUNT(h.id), 0)) * 100,
                2
            ),
            0.00
        ) AS availability_pct,
        COALESCE(ROUND(AVG(h.latency_ms)::NUMERIC, 2), 0.00) AS avg_latency_ms,
        COALESCE(MAX(h.latency_ms), 0) AS max_latency_ms
    FROM app_services s
    LEFT JOIN health_checks h
           ON h.service_id = s.id
          AND h.checked_at BETWEEN p_from AND p_to
    WHERE s.id = p_service_id
    GROUP BY s.code, s.service_name;

EXCEPTION
    WHEN division_by_zero THEN
        RAISE EXCEPTION 'Ошибка деления на ноль при расчёте доступности сервиса %', p_service_id;
END;
$$;

-- 3. Хранимая процедура записи проверки доступности с обработкой ошибок
CREATE OR REPLACE PROCEDURE sp_log_health_check(
    p_service_code VARCHAR(40),
    p_is_available BOOLEAN,
    p_http_status  SMALLINT DEFAULT NULL,
    p_latency_ms   INTEGER  DEFAULT NULL,
    p_error_reason VARCHAR(500) DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_service_id SMALLINT;
BEGIN
    SELECT id INTO v_service_id
    FROM app_services
    WHERE code = p_service_code AND is_enabled = TRUE;

    IF v_service_id IS NULL THEN
        RAISE EXCEPTION 'Активный сервис с кодом "%" не найден', p_service_code;
    END IF;

    IF p_latency_ms IS NOT NULL AND p_latency_ms < 0 THEN
        RAISE EXCEPTION 'Задержка отклика не может быть отрицательной: % мс', p_latency_ms;
    END IF;

    INSERT INTO health_checks (service_id, is_available, http_status, latency_ms, error_reason)
    VALUES (v_service_id, p_is_available, p_http_status, p_latency_ms, p_error_reason);

EXCEPTION
    WHEN check_violation THEN
        RAISE EXCEPTION 'Нарушено ограничение проверки данных health_checks: %', SQLERRM;
END;
$$;

-- 4. Триггерная функция обновления денормализованного статуса сервиса (AFTER INSERT)
CREATE OR REPLACE FUNCTION fn_update_service_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_new_status VARCHAR(16);
BEGIN
    -- Логика вычисления текущего статуса приложения по результату последней проверки
    IF NEW.is_available = FALSE THEN
        v_new_status := 'down';
    ELSIF COALESCE(NEW.latency_ms, 0) > 1000 THEN
        v_new_status := 'degraded';
    ELSE
        v_new_status := 'up';
    END IF;

    UPDATE app_services
    SET current_status  = v_new_status,
        last_check_at   = NEW.checked_at,
        last_latency_ms = NEW.latency_ms
    WHERE id = NEW.service_id
      AND (last_check_at IS NULL OR NEW.checked_at >= last_check_at);

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_health_check_update_service ON health_checks;
CREATE TRIGGER trg_health_check_update_service
    AFTER INSERT ON health_checks
    FOR EACH ROW
    EXECUTE FUNCTION fn_update_service_status();

-- 5. Триггер запрета изменения и удаления записей журнала аудита (BEFORE UPDATE OR DELETE)
CREATE OR REPLACE FUNCTION fn_protect_audit_log()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Операция % над журналом audit_log запрещена политикой безопасности (запись ID=%)',
        TG_OP, OLD.id;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_log_prevent_modify ON audit_log;
CREATE TRIGGER trg_audit_log_prevent_modify
    BEFORE UPDATE OR DELETE ON audit_log
    FOR EACH ROW
    EXECUTE FUNCTION fn_protect_audit_log();

-- 6. Statement-level триггер журналирования массовых операций над таблицей movies
CREATE OR REPLACE FUNCTION fn_audit_movies_statement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO audit_log (table_name, operation, record_id, changed_by, new_data)
    VALUES (
        'movies_batch',
        TG_OP,
        0,
        SESSION_USER,
        jsonb_build_object(
            'level', 'STATEMENT',
            'event_time', NOW(),
            'session_user', SESSION_USER
        )
    );
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_movies_stmt_audit ON movies;
CREATE TRIGGER trg_movies_stmt_audit
    AFTER INSERT OR UPDATE OR DELETE ON movies
    FOR EACH STATEMENT
    EXECUTE FUNCTION fn_audit_movies_statement();

-- 7. Обновлённые и новые представления (в т.ч. для MS Access через ODBC)
CREATE OR REPLACE VIEW v_movie_catalog AS
SELECT
    m.id,
    m.title,
    m.original_title,
    m.release_year,
    m.duration_min,
    m.age_rating,
    m.is_archived,
    m.director_id,
    COALESCE(d.full_name, 'Не указан') AS director_name,
    COALESCE(STRING_AGG(g.name, ', ' ORDER BY g.name), 'Без жанра') AS genres_list,
    m.description,
    m.avg_rating,
    m.reviews_count,
    m.created_at,
    m.updated_at
FROM movies m
LEFT JOIN directors d     ON d.id = m.director_id
LEFT JOIN movie_genres mg ON mg.movie_id = m.id
LEFT JOIN genres g        ON g.id = mg.genre_id
GROUP BY m.id, d.full_name;

CREATE OR REPLACE VIEW v_service_availability_24h AS
SELECT
    s.id AS service_id,
    s.code AS service_code,
    s.service_name,
    s.current_status,
    s.last_check_at,
    s.last_latency_ms,
    COUNT(h.id) AS checks_24h,
    COUNT(h.id) FILTER (WHERE h.is_available = TRUE) AS ok_24h,
    COALESCE(
        ROUND(
            (COUNT(h.id) FILTER (WHERE h.is_available = TRUE)::NUMERIC
             / NULLIF(COUNT(h.id), 0)) * 100,
            2
        ),
        0.00
    ) AS availability_pct_24h,
    COALESCE(ROUND(AVG(h.latency_ms)::NUMERIC, 1), 0.0) AS avg_latency_ms_24h
FROM app_services s
LEFT JOIN health_checks h
       ON h.service_id = s.id
      AND h.checked_at >= NOW() - INTERVAL '24 hours'
GROUP BY s.id, s.code, s.service_name, s.current_status, s.last_check_at, s.last_latency_ms
ORDER BY s.id;

CREATE OR REPLACE VIEW v_backup_status_summary AS
SELECT
    id,
    backup_type,
    file_name,
    ROUND((file_size_bytes::NUMERIC / 1024.0 / 1024.0), 3) AS file_size_mb,
    duration_ms,
    status,
    restore_verified,
    started_at,
    finished_at,
    initiated_by,
    COALESCE(error_message, 'Ошибок нет') AS error_message
FROM backup_log
ORDER BY started_at DESC;

CREATE OR REPLACE VIEW v_public_users_safe
WITH (security_invoker = false) AS
SELECT
    u.id,
    u.username,
    u.email,
    r.code  AS role_code,
    r.title AS role_title,
    u.is_active,
    u.last_login_at,
    u.created_at
FROM users u
JOIN roles r ON r.id = u.role_id;

INSERT INTO schema_migrations (version, description, checksum, execution_ms)
VALUES ('V4', 'fn_calc_availability, sp_log_health_check, триггеры статуса и защиты audit_log, представления',
        md5('V4__procedures_triggers_views'), 112)
ON CONFLICT (version) DO NOTHING;

COMMIT;
