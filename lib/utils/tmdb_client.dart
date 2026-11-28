import 'package:dio/dio.dart';
import 'package:tmdb_api/tmdb_api.dart';

/// Host hard-coded by the tmdb_api package. Some networks cut TLS handshakes
/// to this name (seen as `HandshakeException: Connection terminated during
/// handshake`), while TMDB's alternate API domain works fine.
const _defaultTmdbHost = 'api.themoviedb.org';

/// TMDB's alternate API domain; serves the same v3/v4 API.
const tmdbApiHost = 'api.tmdb.org';

/// Creates a TMDB client whose requests go to [tmdbApiHost] instead of
/// [_defaultTmdbHost].
TMDB createTmdbClient(String apiKey, String accessToken) {
  final dio = Dio(BaseOptions(receiveDataWhenStatusError: true));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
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

/// True when [e] is an HTTP 404 from TMDB.
bool isNotFound(Object e) =>
    e is DioException && e.response?.statusCode == 404;
