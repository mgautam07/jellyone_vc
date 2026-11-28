import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:logger/logger.dart' as l;
import 'package:jellyone/utils/logger.dart';
import 'package:jellyone/db/db.dart';
import 'package:jellyone/utils/media_names.dart';
import 'package:jellyone/utils/tmdb_client.dart';
import 'package:video_parser/video_parser.dart';
import 'package:dio/dio.dart';
import 'package:tmdb_api/tmdb_api.dart';

Future<void> updateMedia(List<dynamic> args) async {
  final DriftIsolate isolate = args[1];
  final envVars = args[0];

  final showsFolderPath = envVars['SHOWS_DIR'];
  final movieFolderPath = envVars['MOVIES_DIR'];

  final connection = await isolate.connect(singleClientMode: true);
  final database = AppDatabase(connection);

  var log = await customLogger(envVars['LOG_PATH']);
  log.i('Media scan started');

  Dio? dio;
  try {
    // One client for the whole scan, so files reuse its HTTPS connection
    // instead of each opening a new one.
    dio = Dio(BaseOptions(receiveDataWhenStatusError: true));
    final tmdb = createTmdbClient(
        envVars['API_KEY']!, envVars['ACCESS_TOKEN']!,
        dio: dio);
    await _scanLibrary(
        database, log, tmdb, movieFolderPath, showsFolderPath);
    log.i('Media scan finished');
  } catch (e, s) {
    log.f('Media scan failed', error: e, stackTrace: s);
  } finally {
    dio?.close();
    await database.close();
    // Flushes buffered lines and stops the logger's timers so the scan
    // isolate can exit.
    await log.close();
  }
}

/// Pause after a library entry that needed TMDB, to go easy on the API.
/// Entries already in the database are not delayed.
const _apiPause = Duration(seconds: 5);

Future<void> _pauseIfApiUsed(int requestsBefore) async {
  if (tmdbRequestCount > requestsBefore) await Future.delayed(_apiPause);
}

Future<void> _scanLibrary(AppDatabase database, l.Logger log, TMDB tmdb,
    String? movieFolderPath, String? showsFolderPath) async {
  var moviesDirectory = Directory(movieFolderPath!);
  var showsDirectory = Directory(showsFolderPath!);

  // database.clearTable();
  await removeMoviesFromDb(database, log);
  await removeSeriesFromDb(database, log);

  //iterating movies over directories
  await for (var folder in moviesDirectory.list()) {
    final requestsBefore = tmdbRequestCount;
    await FileSystemEntity.isDirectory(folder.path).then((isDir) async {
      if (isDir) {
        //getting contents of the directory
        var movieDir = Directory(folder.path);
        await for (var file in movieDir.list()) {
          List<String> path;

          //splitting file path based on the OS
          if (Platform.isWindows) {
            path = file.path.split('\\');
          } else {
            path = file.path.split('/');
          }

          String name = path[path.length - 1];
          if (name.contains(RegExp(r'mkv|mp4|mov|avi|wmv|mpeg'))) {
            try {
              await addMovieToDB(
                  database, name, tmdb, log, file.path, folder.path);
            } catch (e, s) {
              log.e('Movie: $name failed', error: e, stackTrace: s);
            }
          }
        }
      } else {
        List<String> path;

        //splitting folder path based on the OS
        if (Platform.isWindows) {
          path = folder.path.split('\\');
        } else {
          path = folder.path.split('/');
        }

        String name = path[path.length - 1];
        if (name.contains(RegExp(r'mkv|mp4|mov|avi|wmv|mpeg'))) {
          try {
            await addMovieToDB(database, name, tmdb, log, folder.path, null);
          } catch (e, s) {
            log.e('Movie: $name failed', error: e, stackTrace: s);
          }
        }
      }
    });
    await _pauseIfApiUsed(requestsBefore);
  }

  await for (var folder in showsDirectory.list()) {
    final requestsBefore = tmdbRequestCount;
    await FileSystemEntity.isDirectory(folder.path).then((isDir) async {
      if (isDir) {
        //getting contents of the shows directory
        var movieDir = Directory(folder.path);
        await for (var file in movieDir.list()) {
          List<String> path;

          //splitting file path based on the OS
          if (Platform.isWindows) {
            path = file.path.split('\\');
          } else {
            path = file.path.split('/');
          }

          String name = path[path.length - 1];
          if (name.contains(RegExp(r'mkv|mp4|mov|avi|wmv|mpeg'))) {
            try {
              await addEpisodeToDB(
                  database, name, tmdb, log, file.path, folder.path);
            } catch (e, s) {
              log.e('Episode: $name failed', error: e, stackTrace: s);
            }
          }
        }
      }
    });
    await _pauseIfApiUsed(requestsBefore);
  }
}

Future addMovieToDB(
    AppDatabase database,
    String name,
    TMDB tmdb,
    l.Logger log,
    String filePath,
    String? subsFolder) async {
  if (isSampleFile(name)) {
    log.i('Movie: $name skipped (sample file)');
    return;
  }

  if (name.contains("DS4K")) {
    name = name.replaceFirst("DS4K", "4K");
  }

  var info = parseName(name);
  if ((info['name'] ?? '').isEmpty) {
    final title = titleFromFileName(name);
    if (title.isEmpty) {
      log.e('Movie: $name info not found');
      return;
    }
    log.i('Movie: $name has no parsed title, using "$title"');
    info['name'] = title;
  }

  final attempts = searchAttempts(info['name']!, info['year']);

  // A movie may have been stored under its raw or its cleaned name.
  for (final storedName in {for (final a in attempts) a.name}) {
    if ((await database.getMovieFromName(storedName)).isNotEmpty) {
      log.i('Movie: $name found');
      return;
    }
  }

  // search for movie from file name, falling back to a cleaned name and
  // then to no year
  Map<String, dynamic>? result;
  String matchedName = info['name']!;
  for (final a in attempts) {
    log.i('${a.name} - ${a.year ?? 'no year'}');
    final res = await tmdb.v3.search.queryMovies(a.name,
        includeAdult: true,
        year: a.year == null ? null : int.tryParse(a.year!));
    if (res['results'].isNotEmpty) {
      result = res['results'][0];
      matchedName = a.name;
      break;
    }
  }
  if (result == null) {
    log.e('Movie: $name no TMDB results');
    return;
  }

  // get movie details from id
  final id = result['id'];
  if (id != null) {
    final imdbInfo = await tmdb.v3.movies.getDetails(id);

    if (imdbInfo.isNotEmpty) {
      final logoPath = await fetchLogoPath(
          tmdb, id, imdbInfo['original_language'],
          isMovie: true);
      if (logoPath == null) {
        log.w('Movie: $matchedName has no logo on TMDB, showing title text');
      }
      // Unreleased or regional titles often lack a release date on TMDB.
      DateTime releaseDate = DateTime.tryParse(imdbInfo['release_date'] ?? '') ??
          DateTime(int.tryParse(info['year'] ?? '') ?? DateTime.now().year);
      String nonNullMovieName = matchedName;
      try {
        String? subtitleFolder = subsFolder;
        if (subsFolder != null) {
          String subs = p.join(subsFolder, 'Subs');
          if (await Directory(subs).exists()) {
            subtitleFolder = subs;
          }
          subs = p.join(subsFolder, 'subs');
          if (await Directory(subs).exists()) {
            subtitleFolder = subs;
          }
          subs = p.join(subsFolder, 'subtitles');
          if (await Directory(subs).exists()) {
            subtitleFolder = subs;
          }
          subs = p.join(subsFolder, 'Subtitles');
          if (await Directory(subs).exists()) {
            subtitleFolder = subs;
          }
        }

        await database
            .into($MoviesTableTable(database))
            .insert(MoviesTableCompanion(
              id: Value(imdbInfo['id']),
              adult: Value(imdbInfo['adult']),
              backdropPath: Value(imdbInfo['backdrop_path'] ?? ''),
              name: Value(nonNullMovieName),
              tagLine: Value(imdbInfo['tagline'] ?? ''),
              overview: Value(imdbInfo['overview'] ?? ''),
              posterPath: Value(imdbInfo['poster_path'] ?? ''),
              logoPath: Value(logoPath ?? ''),
              resolution: Value(info['resolution'] ?? 'unavailable'),
              homePage: Value(imdbInfo['homepage'] ?? ''),
              releaseDate: Value(releaseDate),
              imdb: Value(imdbInfo['imdb_id'] ?? ''),
              videoFile: Value(filePath),
              subtitlesFolder: Value(subtitleFolder),
              vote: Value(
                  double.parse((imdbInfo['vote_average'] ?? 0).toStringAsFixed(1))),
              runTime: Value(imdbInfo['runtime'] ?? 0),
            ));
        log.i('Movie: ${result['original_title']} inserted');
      } catch (e) {
        log.e(e);
      }

      log.i('------------------- adding genre --------------');
      for (var genre in imdbInfo['genres']) {
        try {
          await database.into(database.genres).insertOnConflictUpdate(
              GenresCompanion(
                  id: Value(genre['id']), name: Value(genre['name'])));

          await database.into(database.movieGenres).insertOnConflictUpdate(
              MovieGenresCompanion(
                  movieId: Value(imdbInfo['id']),
                  genreId: Value(genre['id'])));
        } catch (e) {
          log.e(e);
        }
      }

      log.i('------------------- getting cast --------------');
      final castInfo = await tmdb.v3.movies.getCredits(id);
      if (castInfo.isNotEmpty) {
        final cast = castInfo['cast'];
        for (var i = 0; i < min(cast.length, 15); i++) {
          if (cast[i]['profile_path'] == null) continue;
          if (cast[i]['known_for_department'] == 'Acting') {
            try {
              await database.into(database.actors).insertOnConflictUpdate(
                  ActorsCompanion.insert(
                      id: Value(cast[i]['id']),
                      name: cast[i]['name'],
                      profilePath: cast[i]['profile_path']));
              await database.into(database.movieCast).insertOnConflictUpdate(
                  MovieCastCompanion(
                      actorId: Value(cast[i]['id']),
                      movieId: Value(id),
                      role: const Value('Actor'),
                      as: Value(cast[i]['character'])));
              log.i('Cast: ${cast[i]['name']} inserted');
            } catch (e) {
              log.e(e);
            }
          }
        }

        final crew = castInfo['crew'];
        for (var i = 0; i < crew.length; i++) {
          if (crew[i]['profile_path'] == null) continue;
          String role = crew[i]['job'];
          if (role != 'Screenplay' &&
              role != 'Producer' &&
              role != 'Director') {
            continue;
          }
          if (role == 'Screenplay') role = 'Writer';

          try {
            await database.into(database.actors).insertOnConflictUpdate(
                ActorsCompanion.insert(
                    id: Value(crew[i]['id']),
                    name: crew[i]['name'],
                    profilePath: crew[i]['profile_path']));

            await database
                .into(database.movieCast)
                .insertOnConflictUpdate(MovieCastCompanion(
                  actorId: Value(crew[i]['id']),
                  movieId: Value(id),
                  role: Value(role),
                  as: Value(role),
                ));
            log.i('Crew: ${crew[i]['name']} $role inserted');
          } catch (e) {
            log.e(e);
          }
        }
      }
    } else {
      log.e('Movie: $name no TMDB details for id $id');
    }

    // await Future.delayed(const Duration(seconds: 5));
  }
}

Future addEpisodeToDB(
    AppDatabase database,
    String name,
    TMDB tmdb,
    l.Logger log,
    String filePath,
    String folderPath) async {
  if (isSampleFile(name)) {
    log.i('Episode: $name skipped (sample file)');
    return;
  }

  var info = parseName(name);
  log.i(info);

  if ((info['name'] ?? '').isEmpty) {
    final title = titleFromFileName(name);
    if (title.isEmpty) return;
    log.i('Episode: $name has no parsed title, using "$title"');
    info['name'] = title;
  }

  int seriesId = 0;

  final attempts = searchAttempts(info['name']!, info['year']);

  // A series may have been stored under its raw or its cleaned name.
  var seriesExists = <Sery>[];
  for (final storedName in {for (final a in attempts) a.name}) {
    seriesExists = await database.getSeriesFromName(storedName);
    if (seriesExists.isNotEmpty) break;
  }

  if (seriesExists.isNotEmpty) {
    seriesId = seriesExists[0].id;
    log.i('SERIES FOUND');
    final seasonExists =
        await database.getSeasonFromId(int.parse(info['season']!), seriesId);
    if (seasonExists.isNotEmpty && seasonExists.isNotEmpty) {
      log.i('SEASON FOUND');
      final epExists = await database.getEpisodeFromId(
          int.parse(info['episode']!), seasonExists[0].id);
      if (epExists.isNotEmpty && epExists.isNotEmpty) {
        log.i('EP FOUND');
        return;
      }
    }
  } else {
    // search for series from file name, falling back to a cleaned name.
    // No year filter: episode files often carry the season's year rather
    // than the show's first-air year.
    Map<String, dynamic>? result;
    String matchedName = info['name']!;
    for (final query in {for (final a in attempts) a.name}) {
      final res = await tmdb.v3.search.queryTvShows(query);
      if (res['results'].isNotEmpty) {
        result = res['results'][0];
        matchedName = query;
        break;
      }
    }

    if (result == null) {
      log.e('Show: ${info['name']} no TMDB results');
    } else {
      final id = result['id'];
      if (id != null) {
        final imdbInfo = await tmdb.v3.tv.getDetails(id);
        seriesId = imdbInfo['id'];
        if (imdbInfo.isNotEmpty) {
          final logoPath = await fetchLogoPath(
              tmdb, id, imdbInfo['original_language'],
              isMovie: false);
          if (logoPath == null) {
            log.w('Show: $matchedName has no logo on TMDB, showing title text');
          }
          String nonNullMovieName = matchedName;
          DateTime firstDate =
              DateTime.tryParse(imdbInfo['first_air_date'] ?? '') ?? DateTime(1970);
          DateTime lastDate =
              DateTime.tryParse(imdbInfo['last_air_date'] ?? '') ?? firstDate;

          try {
            await database.into($SeriesTable(database)).insert(SeriesCompanion(
                id: Value(imdbInfo['id']),
                backdropPath: Value(imdbInfo['backdrop_path'] ?? ''),
                name: Value(nonNullMovieName),
                tagLine: Value(imdbInfo['tagline'] ?? ''),
                overview: Value(imdbInfo['overview'] ?? ''),
                logoPath: Value(logoPath ?? ''),
                posterPath: Value(imdbInfo['poster_path'] ?? ''),
                homePage: Value(imdbInfo['homepage'] ?? ''),
                vote: Value(double.parse(
                    (imdbInfo['vote_average'] ?? 0).toStringAsFixed(1))),
                firstAirDate: Value(firstDate),
                lastAirDate: Value(lastDate)));
            log.i('Show: ${result['original_name']} inserted');
          } catch (e) {
            log.e(e);
          }

          log.i('------------------- adding TV genre --------------');
          for (var genre in imdbInfo['genres']) {
            try {
              await database.into(database.genres).insertOnConflictUpdate(
                  GenresCompanion(
                      id: Value(genre['id']), name: Value(genre['name'])));

              await database.into(database.tvGenres).insertOnConflictUpdate(
                  TvGenresCompanion(
                      seriesId: Value(imdbInfo['id']),
                      genreId: Value(genre['id'])));
            } catch (e) {
              log.e(e);
            }
          }

          log.i('------------------- getting TV cast --------------');
          final castInfo = await tmdb.v3.tv.getCredits(id);
          if (castInfo.isNotEmpty) {
            final cast = castInfo['cast'];
            for (var i = 0; i < min(cast.length, 15); i++) {
              if (cast[i]['profile_path'] == null) continue;
              if (cast[i]['known_for_department'] == 'Acting') {
                try {
                  await database.into(database.actors).insertOnConflictUpdate(
                      ActorsCompanion.insert(
                          id: Value(cast[i]['id']),
                          name: cast[i]['name'],
                          profilePath: cast[i]['profile_path']));
                  await database.into(database.tvCast).insertOnConflictUpdate(
                      TvCastCompanion(
                          actorId: Value(cast[i]['id']),
                          seriesId: Value(id),
                          role: const Value('Actor'),
                          as: Value(cast[i]['character'])));
                  log.i('TV Cast: ${cast[i]['name']} inserted');
                } catch (e) {
                  log.e(e);
                }
              }
            }
            final crew = castInfo['crew'];
            for (var i = 0; i < crew.length; i++) {
              String role = crew[i]['job'];
              if (role != 'Screenplay' &&
                  role != 'Producer' &&
                  role != 'Series Director') {
                continue;
              }
              if (role == 'Screenplay') role = 'Writer';

              try {
                await database.into(database.actors).insertOnConflictUpdate(
                    ActorsCompanion.insert(
                        id: Value(crew[i]['id']),
                        name: crew[i]['name'],
                        profilePath: crew[i]['profile_path'] ?? ''));

                await database
                    .into(database.tvCast)
                    .insertOnConflictUpdate(TvCastCompanion(
                      actorId: Value(crew[i]['id']),
                      seriesId: Value(id),
                      role: Value(role),
                      as: Value(role),
                    ));
                log.i('Crew: ${crew[i]['name']} $role inserted');
              } catch (e) {
                log.e(e);
              }
            }
          }
        } else {
          log.e('Show: $matchedName no TMDB details for id $id');
          return;
        }
      }
    }
  }
  if (seriesId != 0) {
    final seasonNumber = int.parse(info['season'] ?? '1');
    final episodeNumber = int.parse(info['episode']!);
    // Season 00 holds specials. Many shows have no Specials season (or not
    // this episode) on TMDB, so those get a local placeholder entry.
    final isSpecial = seasonNumber == 0;
    final seriesRow = await (database.select(database.series)
          ..where((r) => r.id.equals(seriesId)))
        .getSingleOrNull();
    if (seriesRow == null) {
      log.e('Show: ${info['name']} was not saved, skipping episode');
      return;
    }

    final seasonExists = await database.getSeasonFromId(seasonNumber, seriesId);
    int seasonId = 0;

    if (seasonExists.isNotEmpty) {
      seasonId = seasonExists[0].id;
    }

    if (seasonExists.isEmpty) {
      log.i('season not found');
      Map? s;
      try {
        s = await tmdb.v3.tvSeasons.getDetails(seriesId, seasonNumber);
      } catch (e) {
        if (!(isSpecial && isNotFound(e))) rethrow;
        log.i('TV Season: ${seriesRow.name} has no Specials on TMDB');
      }

      if (s != null && s.isNotEmpty) {
        seasonId = s['id'];
        try {
          await database.into(database.seasons).insert(SeasonsCompanion(
              id: Value(s['id']),
              seriesid: Value(seriesId),
              number: Value(seasonNumber),
              overview: Value((s['overview'] ?? '') == ''
                  ? 'No overview'
                  : s['overview']),
              posterPath: Value(s['poster_path'] ?? seriesRow.posterPath),
              seasonFolder: Value(folderPath),
              airDate: Value(DateTime.tryParse(s['air_date'] ?? '') ??
                  seriesRow.firstAirDate),
              vote: Value(double.parse(
                  (s['vote_average'] ?? 0).toStringAsFixed(1)))));
          log.i('TV Season: ${info['name']} ${info['season']} inserted');
        } catch (e) {
          log.e(e);
        }
      } else if (isSpecial) {
        seasonId = localSpecialsSeasonId(seriesId);
        try {
          await database.into(database.seasons).insert(SeasonsCompanion(
              id: Value(seasonId),
              seriesid: Value(seriesId),
              number: const Value(0),
              overview: const Value('Specials'),
              posterPath: Value(seriesRow.posterPath),
              seasonFolder: Value(folderPath),
              airDate: Value(seriesRow.firstAirDate),
              vote: const Value(0.0)));
          log.i('TV Season: ${seriesRow.name} Specials inserted (local)');
        } catch (e) {
          log.e(e);
        }
      }
    }

    final epExists = await database.getEpisodeFromId(episodeNumber, seasonId);

    if (epExists.isEmpty) {
      Map? ep;
      try {
        ep = await tmdb.v3.tvEpisodes
            .getDetails(seriesId, seasonNumber, episodeNumber);
      } catch (e) {
        if (!(isSpecial && isNotFound(e))) rethrow;
        log.i('TV Episode: ${seriesRow.name} special $episodeNumber '
            'not on TMDB');
      }

      if (ep != null && ep.isNotEmpty) {
        try {
          await database.into(database.episodes).insert(EpisodesCompanion(
              id: Value(ep['id']),
              seasonid: Value(seasonId),
              number: Value(episodeNumber),
              name: Value(ep['name']),
              overview: Value(ep['overview']),
              posterPath: Value(ep['still_path']),
              filePath: Value(filePath),
              airDate: Value(DateTime.parse(ep['air_date'])),
              vote: Value(ep['vote_average']),
              runTime: Value(ep['runtime'])));
          log.i(
              'TV Episode: ${info['name']} ${info['season']} ${info['episode']} inserted');
        } catch (e) {
          log.e(e);
        }
      } else if (isSpecial) {
        try {
          await database.into(database.episodes).insert(EpisodesCompanion(
              id: Value(localSpecialEpisodeId(seriesId, episodeNumber)),
              seasonid: Value(seasonId),
              number: Value(episodeNumber),
              name: Value('Special $episodeNumber'),
              overview: Value(p.basenameWithoutExtension(filePath)),
              posterPath: Value(seriesRow.backdropPath),
              filePath: Value(filePath),
              airDate: Value(seriesRow.firstAirDate),
              vote: const Value(0.0),
              runTime: const Value(0)));
          log.i('TV Episode: ${seriesRow.name} special $episodeNumber '
              'inserted (local)');
        } catch (e) {
          log.e(e);
        }
      }
    }
  }
}

/// Ids for local Specials entries are negative so they never collide with
/// TMDB ids, which are positive.
int localSpecialsSeasonId(int seriesId) => -seriesId;

int localSpecialEpisodeId(int seriesId, int episodeNumber) =>
    -(seriesId * 1000 + episodeNumber);

Future<void> removeMoviesFromDb(AppDatabase database, l.Logger log) async {
  var allMovies = await database.getAllMovies();
  for (var i = 0; i < allMovies.length; i++) {
    File file = File(allMovies[i].videoFile);
    if (file.existsSync()) {
      log.i("Movie exists - ${allMovies[i].name}");
    } else {
      await database.removeMovie(allMovies[i].id);
      log.w("Movie removed - ${allMovies[i].name}");
    }
  }
}

Future<void> removeSeriesFromDb(AppDatabase database, l.Logger log) async {
  var allSeries = await database.select(database.series).get();

  for (int i = 0; i < allSeries.length; i++) {
    var seasons = await database.getSeasonsFromSeriesId(allSeries[i].id);
    int seasonCount = seasons.length;

    for (var j = 0; j < seasons.length; j++) {
      Directory dir = Directory(seasons[j].seasonFolder);
      if (dir.existsSync()) {
        log.i(
            "Season exists - ${allSeries[i].name} season - ${seasons[j].number}");
        var episodes = await database.getEpisodesFromSeasonId(seasons[j].id);
        int episodeCount = episodes.length;

        for (var k = 0; k < episodes.length; k++) {
          File file = File(episodes[k].filePath);
          if (file.existsSync()) {
            log.i("Episode exists - ${episodes[k].number}");
          } else {
            await database.removeEpisode(episodes[k].id);
            log.w("Episode removed - ${episodes[k].number}");
            episodeCount--;
          }
        }

        if (episodeCount == 0) {
          await database.removeSeason(seasons[j].id);
          log.w(
              "Season removed - ${allSeries[i].name} season - ${seasons[j].number}");
          seasonCount--;
        }
      } else {
        await database.removeSeason(seasons[j].id);
        log.w(
            "Season removed - ${allSeries[i].name} season - ${seasons[j].number}");
        seasonCount--;
      }
    }

    if (seasonCount == 0) {
      await database.removeSeries(allSeries[i].id);
      log.w("Series removed - ${allSeries[i].name}");
    }
  }

  final orphans = await database.removeOrphanEpisodes();
  if (orphans > 0) log.w("Removed $orphans episodes of deleted seasons");
}

// TODO:add vid file to db only if .mkv .mp4 not owrking

