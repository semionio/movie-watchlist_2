FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY src/MovieWatchlist.Api/MovieWatchlist.Api.csproj src/MovieWatchlist.Api/
RUN dotnet restore src/MovieWatchlist.Api/MovieWatchlist.Api.csproj
COPY src/MovieWatchlist.Api/ src/MovieWatchlist.Api/
RUN dotnet publish src/MovieWatchlist.Api/MovieWatchlist.Api.csproj -c Release -o /app/publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS final
WORKDIR /app
COPY --from=build /app/publish .
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
ENTRYPOINT ["dotnet", "MovieWatchlist.Api.dll"]
