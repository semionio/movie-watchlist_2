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
