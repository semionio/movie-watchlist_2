-- ============================================================================
-- Откат миграции: U2__rollback_alter_tables_and_roles.sql
-- Описание: Безопасный откат V2 с сохранением исходной схемы УП
-- ============================================================================

BEGIN;
DROP INDEX IF EXISTS idx_movies_active_age;
DROP INDEX IF EXISTS idx_users_role_id;
ALTER TABLE directors DROP COLUMN IF EXISTS bio;
ALTER TABLE movies
    DROP COLUMN IF EXISTS updated_at,
    DROP COLUMN IF EXISTS is_archived,
    DROP COLUMN IF EXISTS poster_url,
    DROP COLUMN IF EXISTS age_rating;
DROP TABLE IF EXISTS user_profiles;
ALTER TABLE users
    DROP COLUMN IF EXISTS updated_at,
    DROP COLUMN IF EXISTS phone_enc,
    DROP COLUMN IF EXISTS last_login_at,
    DROP COLUMN IF EXISTS role_id;
DROP TABLE IF EXISTS roles;
DELETE FROM schema_migrations WHERE version = 'V2';
COMMIT;
