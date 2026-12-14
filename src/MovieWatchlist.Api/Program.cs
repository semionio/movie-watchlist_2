using MovieWatchlist.Api.Models;
using MovieWatchlist.Api.Services;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddSingleton<DbConnectionFactory>();
builder.Services.AddSingleton<SessionStore>();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();

// Глобальный перехват ошибок PostgreSQL (включая 42501 — отказ в правах доступа)
app.Use(async (ctx, next) =>
{
    try
    {
        await next();
    }
    catch (PostgresException ex) when (ex.SqlState == "42501")
    {
        ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
        await ctx.Response.WriteAsJsonAsync(new
        {
            error = "Недостаточно прав доступа в СУБД PostgreSQL",
            sqlState = ex.SqlState,
            detail = ex.MessageText
        });
    }
    catch (PostgresException ex)
    {
        ctx.Response.StatusCode = StatusCodes.Status400BadRequest;
        await ctx.Response.WriteAsJsonAsync(new
        {
            error = "Ошибка выполнения операции в СУБД",
            sqlState = ex.SqlState,
            detail = ex.MessageText
        });
    }
});

// ============================================================================
// 1. АВТОРИЗАЦИЯ И ПРОФИЛЬ
// ============================================================================
app.MapPost("/api/auth/login", async (LoginRequest req, DbConnectionFactory db, SessionStore sessions) =>
{
    await using var conn = await db.OpenForRoleAsync("admin");
    await using var cmd = new NpgsqlCommand(
        "SELECT id, username, email, password_hash, app_role FROM users WHERE username = @u AND is_active = TRUE",
        conn);
    cmd.Parameters.AddWithValue("u", req.Username.Trim());

    await using var reader = await cmd.ExecuteReaderAsync();
    if (!await reader.ReadAsync())
        return Results.Unauthorized();

    var storedHash = reader.GetString(3);
    if (!PasswordHasher.Verify(req.Password, storedHash))
        return Results.Unauthorized();

    var user = new AuthUser(
        reader.GetInt64(0),
        reader.GetString(1),
        reader.GetString(2),
        reader.GetString(4)
    );
    var token = sessions.CreateSession(user);
    return Results.Ok(new LoginResponse(token, user));
});

app.MapGet("/api/auth/me", (HttpContext ctx, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    return user is null ? Results.Unauthorized() : Results.Ok(user);
});

// ============================================================================
// 2. СПРАВОЧНИКИ (РЕЖИССЁРЫ, ЖАНРЫ)
// ============================================================================
app.MapGet("/api/directors", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var role = sessions.GetUser(ctx)?.Role ?? "guest";
    await using var conn = await db.OpenForRoleAsync(role);
    await using var cmd = new NpgsqlCommand("SELECT id, full_name, birth_year, country FROM directors ORDER BY full_name", conn);
    var list = new List<DirectorDto>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
        list.Add(new DirectorDto(r.GetInt64(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetInt16(2), r.GetString(3)));
    return Results.Ok(list);
});

app.MapGet("/api/genres", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var role = sessions.GetUser(ctx)?.Role ?? "guest";
    await using var conn = await db.OpenForRoleAsync(role);
    await using var cmd = new NpgsqlCommand("SELECT id, name, description FROM genres ORDER BY name", conn);
    var list = new List<GenreDto>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
        list.Add(new GenreDto(r.GetInt16(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2)));
    return Results.Ok(list);
});

// ============================================================================
// 3. КАТАЛОГ ФИЛЬМОВ (CRUD + ПОИСК/ФИЛЬТРАЦИЯ)
// ============================================================================
app.MapGet("/api/movies", async (string? search, short? yearFrom, short? yearTo, string? genre,
    HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var role = sessions.GetUser(ctx)?.Role ?? "guest";
    await using var conn = await db.OpenForRoleAsync(role);

    var sql = @"
        SELECT id, title, original_title, release_year, duration_min, director_id,
               director_name, genres_list, description, avg_rating, reviews_count
        FROM v_movie_catalog
        WHERE (@search IS NULL OR LOWER(title) LIKE LOWER(@searchPattern))
          AND (@yearFrom IS NULL OR release_year >= @yearFrom)
          AND (@yearTo IS NULL OR release_year <= @yearTo)
          AND (@genre IS NULL OR genres_list ILIKE @genrePattern)
        ORDER BY avg_rating DESC, release_year DESC, title ASC";

    await using var cmd = new NpgsqlCommand(sql, conn);
    cmd.Parameters.AddWithValue("search", (object?) (string.IsNullOrWhiteSpace(search) ? null : search) ?? DBNull.Value);
    cmd.Parameters.AddWithValue("searchPattern", string.IsNullOrWhiteSpace(search) ? "" : $"%{search.Trim()}%");
    cmd.Parameters.AddWithValue("yearFrom", (object?)yearFrom ?? DBNull.Value);
    cmd.Parameters.AddWithValue("yearTo", (object?)yearTo ?? DBNull.Value);
    cmd.Parameters.AddWithValue("genre", (object?) (string.IsNullOrWhiteSpace(genre) ? null : genre) ?? DBNull.Value);
    cmd.Parameters.AddWithValue("genrePattern", string.IsNullOrWhiteSpace(genre) ? "" : $"%{genre.Trim()}%");

    var list = new List<MovieDto>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
    {
        list.Add(new MovieDto(
            r.GetInt64(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2),
            r.GetInt16(3), r.GetInt16(4), r.IsDBNull(5) ? null : r.GetInt64(5),
            r.GetString(6), r.GetString(7), r.IsDBNull(8) ? null : r.GetString(8),
            r.GetDecimal(9), r.GetInt32(10)
        ));
    }
    return Results.Ok(list);
});

app.MapPost("/api/movies", async (CreateMovieRequest req, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var tx = await conn.BeginTransactionAsync();

    await using var cmd = new NpgsqlCommand(@"
        INSERT INTO movies (title, original_title, release_year, duration_min, director_id, description)
        VALUES (@title, @orig, @year, @dur, @dir, @desc)
        RETURNING id", conn, tx);

    cmd.Parameters.AddWithValue("title", req.Title.Trim());
    cmd.Parameters.AddWithValue("orig", (object?)req.OriginalTitle ?? DBNull.Value);
    cmd.Parameters.AddWithValue("year", req.ReleaseYear);
    cmd.Parameters.AddWithValue("dur", req.DurationMin);
    cmd.Parameters.AddWithValue("dir", (object?)req.DirectorId ?? DBNull.Value);
    cmd.Parameters.AddWithValue("desc", (object?)req.Description ?? DBNull.Value);

    var newId = (long)(await cmd.ExecuteScalarAsync())!;

    if (req.GenreIds is { Length: > 0 })
    {
        foreach (var gid in req.GenreIds.Distinct())
        {
            await using var gcmd = new NpgsqlCommand(
                "INSERT INTO movie_genres (movie_id, genre_id) VALUES (@m, @g) ON CONFLICT DO NOTHING", conn, tx);
            gcmd.Parameters.AddWithValue("m", newId);
            gcmd.Parameters.AddWithValue("g", gid);
            await gcmd.ExecuteNonQueryAsync();
        }
    }

    await tx.CommitAsync();
    return Results.Created($"/api/movies/{newId}", new { id = newId });
});

app.MapPut("/api/movies/{id:long}", async (long id, UpdateMovieRequest req, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand(@"
        UPDATE movies
        SET title = @title, original_title = @orig, release_year = @year,
            duration_min = @dur, director_id = @dir, description = @desc
        WHERE id = @id", conn);

    cmd.Parameters.AddWithValue("id", id);
    cmd.Parameters.AddWithValue("title", req.Title.Trim());
    cmd.Parameters.AddWithValue("orig", (object?)req.OriginalTitle ?? DBNull.Value);
    cmd.Parameters.AddWithValue("year", req.ReleaseYear);
    cmd.Parameters.AddWithValue("dur", req.DurationMin);
    cmd.Parameters.AddWithValue("dir", (object?)req.DirectorId ?? DBNull.Value);
    cmd.Parameters.AddWithValue("desc", (object?)req.Description ?? DBNull.Value);

    var affected = await cmd.ExecuteNonQueryAsync();
    return affected == 0 ? Results.NotFound() : Results.Ok(new { updated = id });
});

app.MapDelete("/api/movies/{id:long}", async (long id, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    // Подключаемся под ролью пользователя — для operator и guest СУБД вернёт ошибку 42501!
    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand("DELETE FROM movies WHERE id = @id", conn);
    cmd.Parameters.AddWithValue("id", id);
    var affected = await cmd.ExecuteNonQueryAsync();
    return affected == 0 ? Results.NotFound() : Results.Ok(new { deleted = id });
});

// ============================================================================
// 4. СПИСОК ПРОСМОТРА (ВЫЗОВ ХРАНИМЫХ ПРОЦЕДУР)
// ============================================================================
app.MapGet("/api/watchlist", async (string? status, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand(@"
        SELECT w.id, w.movie_id, m.title, m.release_year, m.duration_min,
               w.status, w.priority, m.avg_rating, w.updated_at
        FROM watchlist_items w
        JOIN movies m ON m.id = w.movie_id
        WHERE w.user_id = @uid
          AND (@status IS NULL OR w.status = @status)
        ORDER BY w.priority DESC, w.updated_at DESC", conn);

    cmd.Parameters.AddWithValue("uid", user.Id);
    cmd.Parameters.AddWithValue("status", (object?)(string.IsNullOrWhiteSpace(status) ? null : status) ?? DBNull.Value);

    var list = new List<WatchlistItemDto>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
    {
        list.Add(new WatchlistItemDto(
            r.GetInt64(0), r.GetInt64(1), r.GetString(2), r.GetInt16(3),
            r.GetInt16(4), r.GetString(5), r.GetInt16(6), r.GetDecimal(7), r.GetDateTime(8)
        ));
    }
    return Results.Ok(list);
});

app.MapPost("/api/watchlist/upsert", async (UpsertWatchlistRequest req, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand("CALL sp_upsert_watchlist_item(@u, @m, @s, @p)", conn);
    cmd.Parameters.AddWithValue("u", user.Id);
    cmd.Parameters.AddWithValue("m", req.MovieId);
    cmd.Parameters.AddWithValue("s", req.Status);
    cmd.Parameters.AddWithValue("p", req.Priority);
    await cmd.ExecuteNonQueryAsync();
    return Results.Ok(new { message = "Список просмотра обновлён через процедуру sp_upsert_watchlist_item" });
});

app.MapPost("/api/watchlist/complete-and-rate", async (CompleteAndRateRequest req, HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand("CALL sp_complete_and_rate_movie(@u, @m, @r, @c)", conn);
    cmd.Parameters.AddWithValue("u", user.Id);
    cmd.Parameters.AddWithValue("m", req.MovieId);
    cmd.Parameters.AddWithValue("r", req.Rating);
    cmd.Parameters.AddWithValue("c", (object?)req.Comment ?? DBNull.Value);
    await cmd.ExecuteNonQueryAsync();
    return Results.Ok(new { message = "Фильм отмечен просмотренным, оценка сохранена, рейтинг пересчитан триггером" });
});

// ============================================================================
// 5. РЕЦЕНЗИИ
// ============================================================================
app.MapGet("/api/reviews", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var role = sessions.GetUser(ctx)?.Role ?? "guest";
    await using var conn = await db.OpenForRoleAsync(role);

    // Гость не имеет доступа к таблице users (защита персональных данных), поэтому запрос адаптирован:
    var sql = role == "guest"
        ? @"SELECT r.id, r.user_id, 'Пользователь #' || r.user_id::text, r.movie_id, m.title, r.rating, r.comment, r.updated_at
            FROM reviews r JOIN movies m ON m.id = r.movie_id ORDER BY r.updated_at DESC"
        : @"SELECT r.id, r.user_id, u.username, r.movie_id, m.title, r.rating, r.comment, r.updated_at
            FROM reviews r JOIN users u ON u.id = r.user_id JOIN movies m ON m.id = r.movie_id ORDER BY r.updated_at DESC";

    await using var cmd = new NpgsqlCommand(sql, conn);
    var list = new List<ReviewDto>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
    {
        list.Add(new ReviewDto(
            r.GetInt64(0), r.GetInt64(1), r.GetString(2), r.GetInt64(3),
            r.GetString(4), r.GetInt16(5), r.IsDBNull(6) ? null : r.GetString(6), r.GetDateTime(7)
        ));
    }
    return Results.Ok(list);
});

// ============================================================================
// 6. ОТЧЁТЫ И ЖУРНАЛ АУДИТА
// ============================================================================
app.MapGet("/api/reports/genres", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var role = sessions.GetUser(ctx)?.Role ?? "guest";
    await using var conn = await db.OpenForRoleAsync(role);
    await using var cmd = new NpgsqlCommand(
        "SELECT genre_id, genre_name, movies_count, avg_duration_min, avg_genre_rating, popularity_rank FROM v_genre_statistics ORDER BY popularity_rank, genre_name",
        conn);
    var list = new List<GenreReportRow>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
        list.Add(new GenreReportRow(r.GetInt16(0), r.GetString(1), r.GetInt64(2), r.GetDecimal(3), r.GetDecimal(4), r.GetInt64(5)));
    return Results.Ok(list);
});

app.MapGet("/api/reports/my-watchlist", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand(
        "SELECT status, movies_count, total_minutes, avg_user_rating FROM fn_user_watchlist_report(@uid)", conn);
    cmd.Parameters.AddWithValue("uid", user.Id);
    var list = new List<UserWatchlistReportRow>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
        list.Add(new UserWatchlistReportRow(r.GetString(0), r.GetInt64(1), r.GetInt64(2), r.GetDecimal(3)));
    return Results.Ok(list);
});

app.MapGet("/api/reports/audit", async (HttpContext ctx, DbConnectionFactory db, SessionStore sessions) =>
{
    var user = sessions.GetUser(ctx);
    if (user is null) return Results.Unauthorized();

    // Подключаемся строго под ролью пользователя: для operator и guest СУБД вернёт 42501
    await using var conn = await db.OpenForRoleAsync(user.Role);
    await using var cmd = new NpgsqlCommand(
        "SELECT id, table_name, operation, record_id, changed_by, changed_at, old_data::text, new_data::text FROM audit_log ORDER BY changed_at DESC LIMIT 50",
        conn);
    var list = new List<AuditLogRow>();
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
    {
        list.Add(new AuditLogRow(
            r.GetInt64(0), r.GetString(1), r.GetString(2), r.GetInt64(3),
            r.GetString(4), r.GetDateTime(5),
            r.IsDBNull(6) ? null : r.GetString(6),
            r.IsDBNull(7) ? null : r.GetString(7)
        ));
    }
    return Results.Ok(list);
});

app.Run();
