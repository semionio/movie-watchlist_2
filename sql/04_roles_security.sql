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
GRANT EXECUTE ON PROCEDURE sp_upsert_watchlist_item(BIGINT, BIGINT, VARCHAR, INTEGER) TO role_operator;
GRANT EXECUTE ON PROCEDURE sp_complete_and_rate_movie(BIGINT, BIGINT, INTEGER, TEXT) TO role_operator;
GRANT EXECUTE ON FUNCTION fn_user_watchlist_report(BIGINT) TO role_operator;
REVOKE ALL ON audit_log FROM role_operator;

-- 5. Права для role_guest (Гость — строго чтение публичного каталога, статистики и отзывов)
GRANT USAGE ON SCHEMA public TO role_guest;
GRANT SELECT ON directors, genres, movies, movie_genres, reviews, v_movie_catalog, v_genre_statistics TO role_guest;
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM role_guest;
REVOKE ALL ON users, watchlist_items, audit_log FROM role_guest;
REVOKE EXECUTE ON PROCEDURE sp_upsert_watchlist_item(BIGINT, BIGINT, VARCHAR, INTEGER) FROM role_guest;
REVOKE EXECUTE ON PROCEDURE sp_complete_and_rate_movie(BIGINT, BIGINT, INTEGER, TEXT) FROM role_guest;
REVOKE EXECUTE ON FUNCTION fn_user_watchlist_report(BIGINT) FROM role_guest;

-- 6. Назначение групповых ролей пользователям СУБД
GRANT role_admin    TO app_admin;
GRANT role_operator TO app_operator;
GRANT role_guest    TO app_guest;
