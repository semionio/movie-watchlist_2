using Npgsql;

namespace MovieWatchlist.Api.Endpoints;

/// <summary>
/// Модуль API мониторинга доступности и контроля резервных копий (ПП ПМ.11).
/// Использует прямой параметризованный SQL через провайдер Npgsql 10.0.4.
/// </summary>
public static class MonitoringEndpoints
{
    public static void MapMonitoringEndpoints(this WebApplication app)
    {
        var group = app.MapGroup("/api/monitoring");

        // Сводка доступности всех сервисов за последние 24 часа
        group.MapGet("/summary", async (NpgsqlDataSource ds) =>
        {
            const string sql = @"
                SELECT service_id, service_code, service_name, current_status,
                       checks_24h, ok_24h, availability_pct_24h, avg_latency_ms_24h, last_check_at
                FROM v_service_availability_24h
                ORDER BY service_id;";

            var items = new List<object>();
            await using var cmd = ds.CreateCommand(sql);
            await using var reader = await cmd.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                items.Add(new
                {
                    ServiceId = reader.GetInt16(0),
                    Code = reader.GetString(1),
                    Name = reader.GetString(2),
                    Status = reader.GetString(3),
                    Checks24h = reader.GetInt64(4),
                    Ok24h = reader.GetInt64(5),
                    AvailabilityPct = reader.GetDecimal(6),
                    AvgLatencyMs = reader.GetDecimal(7),
                    LastCheckAt = reader.IsDBNull(8) ? (DateTimeOffset?)null : reader.GetFieldValue<DateTimeOffset>(8)
                });
            }
            return Results.Ok(items);
        });

        // Расчёт доступности за произвольный период (вызов функции fn_calc_availability)
        group.MapGet("/availability", async (short serviceId, DateTimeOffset from, DateTimeOffset to, NpgsqlDataSource ds) =>
        {
            const string sql = @"
                SELECT service_code, service_name, total_checks, ok_checks,
                       failed_checks, availability_pct, avg_latency_ms, max_latency_ms
                FROM fn_calc_availability(@p_service_id, @p_from, @p_to);";

            await using var cmd = ds.CreateCommand(sql);
            cmd.Parameters.AddWithValue("p_service_id", serviceId);
            cmd.Parameters.AddWithValue("p_from", from);
            cmd.Parameters.AddWithValue("p_to", to);

            await using var reader = await cmd.ExecuteReaderAsync();
            if (!await reader.ReadAsync()) return Results.NotFound();

            return Results.Ok(new
            {
                Code = reader.GetString(0),
                Name = reader.GetString(1),
                TotalChecks = reader.GetInt64(2),
                OkChecks = reader.GetInt64(3),
                FailedChecks = reader.GetInt64(4),
                AvailabilityPct = reader.GetDecimal(5),
                AvgLatencyMs = reader.GetDecimal(6),
                MaxLatencyMs = reader.GetInt32(7)
            });
        });

        // Регистрация новой проверки доступности через хранимую процедуру
        group.MapPost("/checks", async (HealthCheckRequest req, NpgsqlDataSource ds) =>
        {
            const string sql = "CALL sp_log_health_check(@code, @ok, @http, @lat, @err);";
            await using var cmd = ds.CreateCommand(sql);
            cmd.Parameters.AddWithValue("code", req.ServiceCode);
            cmd.Parameters.AddWithValue("ok", req.IsAvailable);
            cmd.Parameters.AddWithValue("http", (object?)req.HttpStatus ?? DBNull.Value);
            cmd.Parameters.AddWithValue("lat", (object?)req.LatencyMs ?? DBNull.Value);
            cmd.Parameters.AddWithValue("err", (object?)req.ErrorReason ?? DBNull.Value);
            await cmd.ExecuteNonQueryAsync();
            return Results.Created("/api/monitoring/summary", new { saved = true });
        });

        // Просмотр журнала резервных копий (доступно ролям admin/auditor/monitor)
        app.MapGet("/api/backups", async (NpgsqlDataSource ds) =>
        {
            const string sql = @"
                SELECT id, backup_type, file_name, file_size_mb, duration_ms,
                       status, restore_verified, started_at, initiated_by, error_message
                FROM v_backup_status_summary
                LIMIT 50;";
            var rows = new List<object>();
            await using var cmd = ds.CreateCommand(sql);
            await using var reader = await cmd.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                rows.Add(new
                {
                    Id = reader.GetInt64(0),
                    Type = reader.GetString(1),
                    FileName = reader.GetString(2),
                    SizeMb = reader.GetDecimal(3),
                    DurationMs = reader.GetInt32(4),
                    Status = reader.GetString(5),
                    RestoreVerified = reader.GetBoolean(6),
                    StartedAt = reader.GetFieldValue<DateTimeOffset>(7),
                    InitiatedBy = reader.GetString(8),
                    ErrorMessage = reader.GetString(9)
                });
            }
            return Results.Ok(rows);
        });
    }
}

public sealed record HealthCheckRequest(
    string ServiceCode,
    bool IsAvailable,
    short? HttpStatus,
    int? LatencyMs,
    string? ErrorReason
);
