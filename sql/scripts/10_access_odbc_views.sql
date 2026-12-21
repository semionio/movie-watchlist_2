-- ============================================================================
-- Файл: 10_access_odbc_views.sql
-- Описание: Адаптированные представления с простыми типами для MS Access (psqlODBC)
--           (преобразование JSONB/TIMESTAMPTZ/BIGINT в совместимые типы)
-- СУБД: PostgreSQL 16
-- ============================================================================

CREATE OR REPLACE VIEW v_access_movies AS
SELECT
    m.id::INTEGER                       AS movie_id,
    m.title::VARCHAR(200)               AS title,
    m.release_year::SMALLINT            AS release_year,
    m.duration_min::SMALLINT            AS duration_min,
    m.age_rating::VARCHAR(10)           AS age_rating,
    COALESCE(d.full_name, 'Не указан')::VARCHAR(150) AS director_name,
    m.avg_rating::NUMERIC(4,2)          AS avg_rating,
    m.reviews_count::INTEGER            AS reviews_count,
    m.is_archived                       AS is_archived
FROM movies m
LEFT JOIN directors d ON d.id = m.director_id;

CREATE OR REPLACE VIEW v_access_availability_report AS
SELECT
    service_id::INTEGER                 AS service_id,
    service_code::VARCHAR(40)           AS service_code,
    service_name::VARCHAR(120)          AS service_name,
    current_status::VARCHAR(16)         AS current_status,
    checks_24h::INTEGER                 AS checks_24h,
    ok_24h::INTEGER                     AS ok_24h,
    availability_pct_24h::NUMERIC(5,2)  AS availability_pct_24h,
    avg_latency_ms_24h::NUMERIC(10,1)   AS avg_latency_ms_24h,
    TO_CHAR(last_check_at, 'DD.MM.YYYY HH24:MI:SS')::VARCHAR(30) AS last_check_text
FROM v_service_availability_24h;

GRANT SELECT ON v_access_movies, v_access_availability_report TO role_admin, role_operator, role_monitor;
