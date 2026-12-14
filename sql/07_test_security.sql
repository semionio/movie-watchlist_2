-- ============================================================================
-- Файл: 07_test_security.sql
-- Описание: Сценарий проверки разграничения прав доступа под ролью «Гость» и «Оператор»
-- ============================================================================

-- 1. Проверка под ролью app_guest
SET ROLE app_guest;

-- Ожидается УСПЕХ: чтение публичного каталога
SELECT id, title, release_year, avg_rating FROM v_movie_catalog LIMIT 5;

-- Ожидается ОШИБКА 42501: permission denied for table movies
-- DELETE FROM movies WHERE id = 1;

-- Ожидается ОШИБКА 42501: permission denied for table users
-- SELECT username, password_hash FROM users;

-- Ожидается ОШИБКА 42501: permission denied for table audit_log
-- SELECT * FROM audit_log;

RESET ROLE;

-- 2. Проверка под ролью app_operator
SET ROLE app_operator;

-- Ожидается УСПЕХ: чтение разрешённых столбцов users (без password_hash)
SELECT id, username, app_role FROM users;

-- Ожидается ОШИБКА 42501: permission denied for table users (при запросе password_hash)
-- SELECT password_hash FROM users;

-- Ожидается ОШИБКА 42501: permission denied for table audit_log
-- SELECT * FROM audit_log;

RESET ROLE;
