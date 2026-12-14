using System.Collections.Concurrent;
using System.Security.Cryptography;
using MovieWatchlist.Api.Models;

namespace MovieWatchlist.Api.Services;

public sealed class SessionStore
{
    private readonly ConcurrentDictionary<string, AuthUser> _sessions = new();

    public string CreateSession(AuthUser user)
    {
        var token = Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
        _sessions[token] = user;
        return token;
    }

    public AuthUser? GetUser(HttpContext ctx)
    {
        if (!ctx.Request.Headers.TryGetValue("Authorization", out var header))
            return null;

        var raw = header.ToString();
        if (!raw.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
            return null;

        var token = raw["Bearer ".Length..].Trim();
        return _sessions.TryGetValue(token, out var user) ? user : null;
    }

    public void Remove(string token) => _sessions.TryRemove(token, out _);
}
