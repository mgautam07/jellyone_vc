import 'package:drift/drift.dart' as d;
import 'package:jellyone/db/db.dart';
import 'package:jellyone/utils/watch_progress.dart';

/// Progress below this is treated as "opened by accident", not as started,
/// so it does not put a title on the Continue watching row.
const _minimumProgressSeconds = 60;

/// One card on the Continue watching row: a movie, or the episode of a show
/// that was watched most recently.
class ContinueWatchingItem {
  ContinueWatchingItem.movie(MoviesTableData movie)
      : id = movie.id,
        isMovie = true,
        title = movie.name,
        subtitle = null,
        imagePath = movie.backdropPath,
        watchedSeconds = movie.watchedTime,
        runtimeMinutes = movie.runTime,
        lastWatched = movie.lastWatched,
        playlistPaths = [movie.videoFile],
        playlistIds = [movie.id],
        startIndex = 0;

  ContinueWatchingItem.episode(
      Sery series, Season season, Episode episode, List<Episode> seasonEpisodes)
      : id = episode.id,
        isMovie = false,
        title = series.name,
        subtitle = _episodeLabel(season, episode),
        // Episode still, or the show's backdrop for episodes without one.
        imagePath = episode.posterPath.isNotEmpty
            ? episode.posterPath
            : series.backdropPath,
        watchedSeconds = episode.watchedTime,
        runtimeMinutes = episode.runTime,
        lastWatched = episode.lastWatched,
        playlistPaths = [for (final e in seasonEpisodes) e.filePath],
        playlistIds = [for (final e in seasonEpisodes) e.id],
        startIndex = seasonEpisodes.indexWhere((e) => e.id == episode.id);

  final int id;
  final bool isMovie;
  final String title;

  /// e.g. "S2 E5 · The Name", null for movies.
  final String? subtitle;
  final String imagePath;
  final int watchedSeconds;
  final int runtimeMinutes;
  final DateTime? lastWatched;

  /// For shows, the rest of the season plays on after this episode.
  final List<String> playlistPaths;
  final List<int> playlistIds;
  final int startIndex;

  /// Name shown in the player's title bar.
  String get playerTitle => subtitle == null ? title : '$title · $subtitle';

  static String _episodeLabel(Season season, Episode episode) {
    final number = season.number == 0
        ? 'Special ${episode.number}'
        : 'S${season.number} E${episode.number}';
    return episode.name.isEmpty ? number : '$number · ${episode.name}';
  }
}

/// Newest first; titles from before lastWatched existed go last.
int _byRecency(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

/// Partly watched movies and shows, most recently watched first. A show
/// appears once, with the episode that was watched last.
Future<List<ContinueWatchingItem>> loadContinueWatching(AppDatabase db,
    {int limit = 12}) async {
  final movies = await (db.select(db.moviesTable)
        ..where((m) =>
            m.watchStatus.equals(watchStatusWatching) &
            m.watchedTime.isBiggerOrEqualValue(_minimumProgressSeconds)))
      .get();

  final episodeRows = await (db.select(db.episodes).join([
    d.innerJoin(db.seasons, db.seasons.id.equalsExp(db.episodes.seasonid)),
    d.innerJoin(db.series, db.series.id.equalsExp(db.seasons.seriesid)),
  ])
        ..where(db.episodes.watchStatus.equals(watchStatusWatching) &
            db.episodes.watchedTime
                .isBiggerOrEqualValue(_minimumProgressSeconds)))
      .get();

  final rows = [
    for (final r in episodeRows)
      (
        episode: r.readTable(db.episodes),
        season: r.readTable(db.seasons),
        series: r.readTable(db.series),
      )
  ]..sort((a, b) => _byRecency(a.episode.lastWatched, b.episode.lastWatched));

  // Most recent episode per show.
  final seenSeries = <int>{};
  final latestPerSeries = [
    for (final r in rows)
      if (seenSeries.add(r.series.id)) r,
  ];

  final items = [
    for (final m in movies) ContinueWatchingItem.movie(m),
    for (final r in latestPerSeries)
      ContinueWatchingItem.episode(
        r.series,
        r.season,
        r.episode,
        await (db.select(db.episodes)
              ..where((e) => e.seasonid.equals(r.season.id))
              ..orderBy([(e) => d.OrderingTerm.asc(e.number)]))
            .get(),
      ),
  ]..sort((a, b) => _byRecency(a.lastWatched, b.lastWatched));

  return items.take(limit).toList();
}
