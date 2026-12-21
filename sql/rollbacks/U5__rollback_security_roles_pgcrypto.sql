-- Откат миграции V5
BEGIN;
DROP FUNCTION IF EXISTS fn_verify_bcrypt_password(TEXT, TEXT);
DROP FUNCTION IF EXISTS fn_set_user_phone(BIGINT, TEXT, TEXT);
REVOKE role_auditor FROM app_auditor;
REVOKE role_monitor FROM app_monitor;
DROP ROLE IF EXISTS app_auditor;
DROP ROLE IF EXISTS app_monitor;
DROP ROLE IF EXISTS role_auditor;
DROP ROLE IF EXISTS role_monitor;
DELETE FROM schema_migrations WHERE version = 'V5';
COMMIT;
