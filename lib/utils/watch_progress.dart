import 'package:flutter/foundation.dart';

/// Watch status values stored in `watchStatus`.
const watchStatusUnwatched = 0;
const watchStatusWatching = 1;
const watchStatusWatched = 2;

/// Share of the runtime after which a title counts as watched. Relative, so
/// it works for 22-minute episodes as well as 3-hour films (a fixed "last
/// 10 minutes" marked half of a short episode as watched).
const _watchedFraction = 0.9;

/// How often a playing title's position is saved, so closing the window or
/// a crash loses at most this much.
const progressSaveInterval = Duration(seconds: 15);

/// Status to store for a title left at [position] of [duration].
int watchStatusFor(Duration position, Duration duration) =>
    position.inMilliseconds >= duration.inMilliseconds * _watchedFraction
        ? watchStatusWatched
        : watchStatusWatching;

/// Where to start playback from a saved position. A finished title starts
/// over instead of resuming in its closing minutes.
Duration? resumePosition(int watchedSeconds, int watchStatus) {
  if (watchStatus == watchStatusWatched || watchedSeconds <= 0) return null;
  return Duration(seconds: watchedSeconds);
}

Future<void> _lastSave = Future.value();

/// Bumped after each watch-progress or watch-status change, so screens that
/// list progress (the Continue watching row) can reload.
final watchProgressChanged = ValueNotifier<int>(0);

/// Runs [save] after any earlier progress save, app-wide. A player that is
/// being opened awaits [progressSaved] first, so reopening a title right
/// after leaving it reads the position that was just saved.
Future<void> trackProgressSave(Future<void> Function() save) {
  final next = _lastSave.then((_) => save()).then((_) {
    watchProgressChanged.value++;
  }).catchError((Object e) {
    debugPrint('Saving watch progress failed: $e');
  });
  _lastSave = next;
  return next;
}

/// Completes once every progress save started so far has finished.
Future<void> get progressSaved => _lastSave;
