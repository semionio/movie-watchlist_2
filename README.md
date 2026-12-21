# Movie Watchlist — Учебная практика ПМ.11 (Разработка, администрирование и защита баз данных)

Информационная система учёта каталога кинофильмов, персональных списков просмотра и рецензий, реализованная в рамках учебной практики по профессиональному модулю **ПМ.11 «Разработка, администрирование и защита баз данных»** (специальность 09.02.07 «Информационные системы и программирование», ФГБОУ ВО «НГУЭУ», Центр «ИТ ХАБ»).

## Технологический стек

- **СУБД:** PostgreSQL 16 (единая реляционная схема в 3НФ, 8 таблиц, 7 целевых индексов, 3 триггерные функции, 2 хранимые процедуры, 1 табличная функция, 2 представления, ролевая модель `GRANT`/`REVOKE`).
- **Сервер приложений:** .NET 10 (LTS), C# 14, ASP.NET Core Minimal API, провайдер Npgsql 10.0.4 (прямые параметризованные SQL-запросы).
- **Клиентский интерфейс:** веб-приложение (HTML5, CSS3, JavaScript) с экранными формами ввода, фильтрацией, печатью отчётов (`@media print`) и экспортом в CSV.
- **Развертывание:** Docker и Docker Compose.

## Структура репозитория

```text
movie-watchlist/
├── sql/
│   ├── 01_schema.sql               # DDL таблиц, PK/FK, CHECK и UNIQUE ограничений
│   ├── 02_indexes.sql              # 7 обоснованных B-Tree и функциональных индексов
│   ├── 03_triggers_procedures.sql  # Триггеры, хранимые процедуры, функции и представления
│   ├── 04_roles_security.sql       # Роли (role_admin, role_operator, role_guest) и GRANT/REVOKE
│   ├── 05_seed_data.sql            # Начальное наполнение тестовыми данными
│   ├── 06_reports_queries.sql      # Комплекс аналитических и отчётных SQL-запросов
│   ├── 07_test_security.sql        # Скрипт проверки разграничения прав доступа
│   └── dump_movie_watchlist.sql    # Единый дамп для восстановления БД одной командой
├── src/MovieWatchlist.Api/
│   ├── Models/Dtos.cs              # DTO-модели обмена данными
│   ├── Services/                   # Фабрика подключений по ролям, PBKDF2-хэширование, сессии
│   ├── wwwroot/                    # Веб-клиент (index.html, styles.css, app.js)
│   ├── Program.cs                  # Маршруты Minimal API и перехват SQLSTATE 42501
│   └── appsettings.json            # Строки подключения для трёх ролей СУБД
├── docs/
│   ├── diagrams/                   # ER-диаграмма, физическая схема, архитектура, скриншоты UI
│   └── blanks/                     # Заполненные бланки учебной практики
├── Dockerfile
├── docker-compose.yml
└── README.md
```

## Быстрый запуск (Docker Compose — рекомендуемый способ)

1. Клонируйте репозиторий:
   ```bash
   git clone https://github.com/semionio/movie-watchlist.git
   cd movie-watchlist
   ```
2. Запустите СУБД PostgreSQL 16 и веб-приложение:
   ```bash
   docker compose up --build -d
   ```
3. Откройте клиентский интерфейс в браузере: `http://localhost:8080`.

## Локальное развертывание и восстановление БД из дампа (без Docker)

1. Установите PostgreSQL 16 и .NET 10 SDK.
2. Создайте базу данных и восстановите структуру и тестовые данные из дампа:
   ```bash
   psql -U postgres -c "CREATE DATABASE movie_watchlist;"
   psql -U postgres -d movie_watchlist -f sql/dump_movie_watchlist.sql
   ```
3. Проверьте строки подключения в `src/MovieWatchlist.Api/appsettings.json` и запустите приложение:
   ```bash
   dotnet run --project src/MovieWatchlist.Api
   ```

## Учётные данные для входа и демонстрации ролей

| Роль в системе | Логин | Пароль | Роль СУБД PostgreSQL | Доступные операции |
|---|---|---|---|---|
| Администратор | `admin` | `admin123` | `app_admin` (`role_admin`) | Полный CRUD, удаление фильмов, отчёты, просмотр `audit_log` |
| Оператор | `operator` | `operator123` | `app_operator` (`role_operator`) | Добавление/редактирование фильмов, watchlist, оценки; запрет удаления фильмов и чтения `audit_log` |
| Гость | `guest` | `guest123` | `app_guest` (`role_guest`) | Только чтение каталога, рецензий и отчёта по жанрам; любые изменения возвращают ошибку `42501` |

## Проверка разграничения прав доступа в `psql`

```bash
psql -U postgres -d movie_watchlist -f sql/07_test_security.sql
```


## Доработки производственной практики ПП ПМ.11 (15.12.2026 – 21.12.2026)

### 1. Применение версионированных миграций
Поверх базовой схемы учебной практики (`01_schema.sql` – `05_seed_data.sql`) применяются миграции `V1`–`V5`:

```bash
psql -U postgres -d movie_watchlist -f sql/migrations/V1__baseline_up.sql
psql -U postgres -d movie_watchlist -f sql/migrations/V2__alter_tables_and_roles.sql
psql -U postgres -d movie_watchlist -f sql/migrations/V3__monitoring_and_logs.sql
psql -U postgres -d movie_watchlist -f sql/migrations/V4__procedures_triggers_views.sql
psql -U postgres -d movie_watchlist -f sql/migrations/V5__security_roles_pgcrypto.sql
```

Проверка реестра применённых версий:
```sql
SELECT version, description, applied_by, applied_at FROM schema_migrations ORDER BY applied_at;
```

### 2. Настройка ролей и безопасности
В версии V5 добавлены роли `role_monitor` (`app_monitor`) и `role_auditor` (`app_auditor`), а также расширение `pgcrypto`.
Перед промышленным запуском обязательно смените тестовые пароли учётных записей `app_*` и скопируйте политики из `config/pg_hba.conf` и `config/postgresql.ssl.conf`.

### 3. Резервное копирование и проверка восстановления
- **Windows (PowerShell + Task Scheduler):** запустите `scripts/register_task.ps1` от имени администратора для создания ежедневного задания `MovieWatchlist_PG_Backup` (02:00). Для ручного запуска используйте `scripts/backup_pg.ps1`.
- **Linux / Docker (cron):** добавьте в crontab `0 2 * * * /opt/movie_watchlist/scripts/backup_pg.sh >> /var/log/pg_backup.log 2>&1`.
- **Тестовое восстановление:** выполните `scripts/restore_test.ps1` (создаётся изолированная БД `movie_watchlist_restore_test`, сверяется количество таблиц и записей `movies`, обновляется флаг `restore_verified = TRUE` в таблице `backup_log`).

### 4. Подключение MS Access через ODBC
1. Установите драйвер `psqlODBC` (x64, совместимый с разрядностью Microsoft Office).
2. Создайте системный или пользовательский DSN `MovieWatchlist_PG` (порт `5432`, БД `movie_watchlist`, SSL Mode: `prefer`/`require`).
3. Выполните `sql/scripts/10_access_odbc_views.sql` для создания представлений `v_access_movies` и `v_access_availability_report`.
4. В MS Access выполните «Внешние данные → Новый источник данных → Из базы данных → Из других источников → База данных ODBC → Связать таблицу с источником данных».
