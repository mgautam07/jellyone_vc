import 'package:dio/dio.dart';
import 'package:tmdb_api/tmdb_api.dart';

/// Host hard-coded by the tmdb_api package. Some networks cut TLS handshakes
/// to this name (seen as `HandshakeException: Connection terminated during
/// handshake`), while TMDB's alternate API domain works fine.
const _defaultTmdbHost = 'api.themoviedb.org';

/// TMDB's alternate API domain; serves the same v3/v4 API.
const tmdbApiHost = 'api.tmdb.org';

/// Number of TMDB requests sent from this isolate, so the scan can tell
/// whether a library entry needed the API or was served from the database.
int tmdbRequestCount = 0;

/// Creates a TMDB client whose requests go to [tmdbApiHost] instead of
/// [_defaultTmdbHost].
///
/// Reuse one client for many lookups: each client keeps its own pool of
/// HTTPS connections, so a shared client avoids a new TLS handshake per
/// file. Call `close()` on [dio] when done to release the connections.
TMDB createTmdbClient(String apiKey, String accessToken, {Dio? dio}) {
  dio ??= Dio(BaseOptions(receiveDataWhenStatusError: true));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    tmdbRequestCount++;
    // tmdb_api sends full URLs via getUri/postUri, so the host is in `path`.
    options.path = options.path
        .replaceFirst('://$_defaultTmdbHost/', '://$tmdbApiHost/');
    handler.next(options);
  }));

  return TMDB(
    ApiKeys(apiKey, accessToken),
    dio: dio,
    // showLogs prints every request URL, which includes the API key.
    logConfig: const ConfigLogger(
      showLogs: false,
      showErrorLogs: true,
    ),
  );
}

/// Languages to request logos in: English, language-neutral, and the
/// title's own language (e.g. `en,null`).
String logoLanguages(String? originalLanguage) => {
      'en',
      'null',
      if (originalLanguage != null && originalLanguage.isNotEmpty)
        originalLanguage,
    }.join(',');

/// Picks a logo from a TMDB `logos` list: English first, then
/// language-neutral, then the original language, then anything left.
String? pickLogoPath(List logos, String? originalLanguage) {
  for (final lang in ['en', null, originalLanguage]) {
    for (final logo in logos) {
      if (logo['iso_639_1'] == lang && logo['file_path'] != null) {
        return logo['file_path'];
      }
    }
  }
  for (final logo in logos) {
    if (logo['file_path'] != null) return logo['file_path'];
  }
  return null;
}

/// Logo path for a movie or show, or null when TMDB has none (or the
/// request fails): a logo is nice to have, not required for import.
Future<String?> fetchLogoPath(TMDB tmdb, int id, String? originalLanguage,
    {required bool isMovie}) async {
  try {
    final langs = logoLanguages(originalLanguage);
    final imgs = isMovie
        ? await tmdb.v3.movies
            .getImages(id, language: 'en', includeImageLanguage: langs)
        : await tmdb.v3.tv
            .getImages(id, language: 'en', includeImageLanguage: langs);
    return pickLogoPath(imgs['logos'] ?? const [], originalLanguage);
  } catch (_) {
    return null;
  }
}

/// True when [e] is an HTTP 404 from TMDB.
bool isNotFound(Object e) =>
    e is DioException && e.response?.statusCode == 404;
