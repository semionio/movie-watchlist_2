namespace MovieWatchlist.Api.Models;

public record LoginRequest(string Username, string Password);

public record AuthUser(long Id, string Username, string Email, string Role);

public record LoginResponse(string Token, AuthUser User);

public record DirectorDto(long Id, string FullName, short? BirthYear, string Country);

public record GenreDto(short Id, string Name, string? Description);

public record MovieDto(
    long Id,
    string Title,
    string? OriginalTitle,
    short ReleaseYear,
    short DurationMin,
    long? DirectorId,
    string DirectorName,
    string GenresList,
    string? Description,
    decimal AvgRating,
    int ReviewsCount
);

public record CreateMovieRequest(
    string Title,
    string? OriginalTitle,
    short ReleaseYear,
    short DurationMin,
    long? DirectorId,
    string? Description,
    short[]? GenreIds
);

public record UpdateMovieRequest(
    string Title,
    string? OriginalTitle,
    short ReleaseYear,
    short DurationMin,
    long? DirectorId,
    string? Description,
    short[]? GenreIds
);

public record WatchlistItemDto(
    long Id,
    long MovieId,
    string MovieTitle,
    short ReleaseYear,
    short DurationMin,
    string Status,
    short Priority,
    decimal AvgRating,
    DateTime UpdatedAt
);

public record UpsertWatchlistRequest(long MovieId, string Status, short Priority);

public record CompleteAndRateRequest(long MovieId, short Rating, string? Comment);

public record ReviewDto(
    long Id,
    long UserId,
    string Username,
    long MovieId,
    string MovieTitle,
    short Rating,
    string? Comment,
    DateTime UpdatedAt
);

public record GenreReportRow(
    short GenreId,
    string GenreName,
    long MoviesCount,
    decimal AvgDurationMin,
    decimal AvgGenreRating,
    long PopularityRank
);

public record UserWatchlistReportRow(
    string Status,
    long MoviesCount,
    long TotalMinutes,
    decimal AvgUserRating
);

public record AuditLogRow(
    long Id,
    string TableName,
    string Operation,
    long RecordId,
    string ChangedBy,
    DateTime ChangedAt,
    string? OldData,
    string? NewData
);
