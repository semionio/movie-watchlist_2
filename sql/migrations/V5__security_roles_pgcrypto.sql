-- ============================================================================
-- Миграция: V5__security_roles_pgcrypto.sql
-- Описание: Расширение pgcrypto (bcrypt + шифрование pgp_sym_encrypt),
--           новые роли role_monitor и role_auditor, уточнение матрицы GRANT/REVOKE
-- СУБД: PostgreSQL 16
-- ============================================================================

BEGIN;

-- 1. Включение расширения pgcrypto для SQL-хэширования и шифрования полей
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 2. Идемпотентное создание дополнительных ролей мониторинга и аудита
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_monitor') THEN
        CREATE ROLE role_monitor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_auditor') THEN
        CREATE ROLE role_auditor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_monitor') THEN
        CREATE USER app_monitor WITH PASSWORD 'CHANGE_ME_Monitor_Pass_2026!';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_auditor') THEN
        CREATE USER app_auditor WITH PASSWORD 'CHANGE_ME_Auditor_Pass_2026!';
    END IF;
END $$;

-- 3. Права role_admin (дополнительно на новые таблицы)
GRANT ALL PRIVILEGES ON roles, user_profiles, schema_migrations,
    app_services, health_checks, backup_log TO role_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO role_admin;
GRANT SELECT ON v_service_availability_24h, v_backup_status_summary, v_public_users_safe TO role_admin;
GRANT EXECUTE ON FUNCTION fn_calc_availability(SMALLINT, TIMESTAMPTZ, TIMESTAMPTZ) TO role_admin;
GRANT EXECUTE ON PROCEDURE sp_log_health_check(VARCHAR, BOOLEAN, SMALLINT, INTEGER, VARCHAR) TO role_admin;

-- 4. Права role_operator (добавлен ограниченный доступ к профилю и справочнику ролей)
GRANT SELECT ON roles, user_profiles TO role_operator;
GRANT UPDATE (display_name, bio, preferred_language) ON user_profiles TO role_operator;
GRANT SELECT ON v_public_users_safe TO role_operator;
REVOKE ALL ON health_checks, backup_log, schema_migrations, audit_log FROM role_operator;

-- 5. Права role_guest (строго чтение публичных представлений и каталога)
GRANT SELECT ON v_service_availability_24h TO role_guest;
REVOKE ALL ON roles, user_profiles, health_checks, backup_log, schema_migrations, audit_log FROM role_guest;

-- 6. Права role_monitor (служба мониторинга доступности и резервного копирования)
GRANT USAGE ON SCHEMA public TO role_monitor;
GRANT SELECT ON app_services, v_service_availability_24h, v_backup_status_summary TO role_monitor;
GRANT INSERT ON health_checks, backup_log TO role_monitor;
GRANT UPDATE (status, file_size_bytes, duration_ms, finished_at, restore_verified, error_message)
    ON backup_log TO role_monitor;
GRANT USAGE, SELECT ON SEQUENCE health_checks_id_seq, backup_log_id_seq TO role_monitor;
GRANT EXECUTE ON FUNCTION fn_calc_availability(SMALLINT, TIMESTAMPTZ, TIMESTAMPTZ) TO role_monitor;
GRANT EXECUTE ON PROCEDURE sp_log_health_check(VARCHAR, BOOLEAN, SMALLINT, INTEGER, VARCHAR) TO role_monitor;
REVOKE ALL ON users, user_profiles, reviews, watchlist_items, audit_log FROM role_monitor;

-- 7. Права role_auditor (только чтение журналов безопасности, миграций и безопасного списка пользователей)
GRANT USAGE ON SCHEMA public TO role_auditor;
GRANT SELECT ON audit_log, backup_log, schema_migrations,
    v_service_availability_24h, v_backup_status_summary, v_public_users_safe TO role_auditor;
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM role_auditor;
REVOKE ALL ON users FROM role_auditor; -- Доступ только через v_public_users_safe!

-- 8. Назначение ролей
GRANT role_monitor TO app_monitor;
GRANT role_auditor TO app_auditor;

-- 9. Безопасная функция сохранения зашифрованного телефона (ключ передаётся из env/vault)
CREATE OR REPLACE FUNCTION fn_set_user_phone(
    p_user_id BIGINT,
    p_phone   TEXT,
    p_enc_key TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF length(COALESCE(p_enc_key, '')) < 16 THEN
        RAISE EXCEPTION 'Ключ шифрования должен содержать не менее 16 символов';
    END IF;
    UPDATE users
    SET phone_enc = pgp_sym_encrypt(p_phone, p_enc_key, 'cipher-algo=aes256')
    WHERE id = p_user_id;
END;
$$;

REVOKE ALL ON FUNCTION fn_set_user_phone(BIGINT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fn_set_user_phone(BIGINT, TEXT, TEXT) TO role_admin;

-- 10. Пример функции проверки пароля через bcrypt (pgcrypto)
CREATE OR REPLACE FUNCTION fn_verify_bcrypt_password(
    p_plain_password TEXT,
    p_stored_hash    TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT (p_stored_hash = crypt(p_plain_password, p_stored_hash));
$$;

REVOKE ALL ON FUNCTION fn_verify_bcrypt_password(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fn_verify_bcrypt_password(TEXT, TEXT) TO role_admin;

INSERT INTO schema_migrations (version, description, checksum, execution_ms)
VALUES ('V5', 'Расширение pgcrypto, роли role_monitor и role_auditor, функции шифрования и bcrypt',
        md5('V5__security_roles_pgcrypto'), 84)
ON CONFLICT (version) DO NOTHING;

COMMIT;
