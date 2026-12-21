-- Откат миграции V4
BEGIN;
DROP VIEW IF EXISTS v_public_users_safe;
DROP VIEW IF EXISTS v_backup_status_summary;
DROP VIEW IF EXISTS v_service_availability_24h;
DROP TRIGGER IF EXISTS trg_movies_stmt_audit ON movies;
DROP FUNCTION IF EXISTS fn_audit_movies_statement();
DROP TRIGGER IF EXISTS trg_audit_log_prevent_modify ON audit_log;
DROP FUNCTION IF EXISTS fn_protect_audit_log();
DROP TRIGGER IF EXISTS trg_health_check_update_service ON health_checks;
DROP FUNCTION IF EXISTS fn_update_service_status();
DROP PROCEDURE IF EXISTS sp_log_health_check(VARCHAR, BOOLEAN, SMALLINT, INTEGER, VARCHAR);
DROP FUNCTION IF EXISTS fn_calc_availability(SMALLINT, TIMESTAMPTZ, TIMESTAMPTZ);
DROP TRIGGER IF EXISTS trg_user_profiles_set_updated_at ON user_profiles;
DROP TRIGGER IF EXISTS trg_app_services_set_updated_at ON app_services;
DROP TRIGGER IF EXISTS trg_movies_set_updated_at ON movies;
DROP TRIGGER IF EXISTS trg_users_set_updated_at ON users;
DELETE FROM schema_migrations WHERE version = 'V4';
COMMIT;
