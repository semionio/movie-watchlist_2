-- Откат миграции V3
BEGIN;
DROP TABLE IF EXISTS backup_log CASCADE;
DROP TABLE IF EXISTS health_checks CASCADE;
DROP TABLE IF EXISTS app_services CASCADE;
DELETE FROM schema_migrations WHERE version = 'V3';
COMMIT;
