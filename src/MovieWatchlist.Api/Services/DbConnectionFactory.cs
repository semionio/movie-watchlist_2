using Npgsql;

namespace MovieWatchlist.Api.Services;

public sealed class DbConnectionFactory : IAsyncDisposable
{
    private readonly NpgsqlDataSource _adminDs;
    private readonly NpgsqlDataSource _operatorDs;
    private readonly NpgsqlDataSource _guestDs;

    public DbConnectionFactory(IConfiguration config)
    {
        _adminDs    = NpgsqlDataSource.Create(config.GetConnectionString("Admin")    ?? throw new InvalidOperationException("Missing Admin CS"));
        _operatorDs = NpgsqlDataSource.Create(config.GetConnectionString("Operator") ?? throw new InvalidOperationException("Missing Operator CS"));
        _guestDs    = NpgsqlDataSource.Create(config.GetConnectionString("Guest")    ?? throw new InvalidOperationException("Missing Guest CS"));
    }

    public NpgsqlDataSource ForRole(string role) => role.ToLowerInvariant() switch
    {
        "admin"    => _adminDs,
        "operator" => _operatorDs,
        _          => _guestDs
    };

    public async ValueTask<NpgsqlConnection> OpenForRoleAsync(string role, CancellationToken ct = default)
        => await ForRole(role).OpenConnectionAsync(ct);

    public async ValueTask DisposeAsync()
    {
        await _adminDs.DisposeAsync();
        await _operatorDs.DisposeAsync();
        await _guestDs.DisposeAsync();
    }
}
