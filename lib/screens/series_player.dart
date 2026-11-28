import 'dart:math';
import 'dart:async';

import 'package:drift/drift.dart' as d;
import 'package:flutter/material.dart';
import 'package:jellyone/db/db.dart';
import 'package:jellyone/utils/player_quality.dart';
import 'package:jellyone/utils/watch_progress.dart';
import 'package:jellyone/widgets/subtitle_overlay.dart';
import 'package:jellyone/widgets/video_player_controls.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

class VideoPlayer extends StatefulWidget {
  final String name;
  final List<String> path;
  final List<int> episodeIds;
  final int time;
  final int startIndex;

  const VideoPlayer(
      {super.key,
      required this.name,
      required this.path,
      required this.episodeIds,
      required this.time,
      required this.startIndex});

  @override
  State<VideoPlayer> createState() => _VideoPlayerState();
}

class _VideoPlayerState extends State<VideoPlayer> {
  late final Player player = Player();

  late final controller = VideoController(player);

  late final outputSizer = VideoOutputSizer(player, controller);

  final database = AppDatabase();

  // Last known progress of the episode that is playing. Kept from the
  // streams because, once the playlist moves on, player.state already
  // describes the next episode.
  int _index = -1;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  final List<StreamSubscription> _subscriptions = [];
  Timer? _autosave;
  final ValueNotifier<Duration?> tempPosition = ValueNotifier(null);
  final ValueNotifier<double> playbackSpeed = ValueNotifier(1.0);
  final int skipDuration = 10;

  @override
  void initState() {
    super.initState();
    applyQualitySettings(player);

    _subscriptions.addAll([
      player.stream.position.listen((p) => _position = p),
      player.stream.duration.listen((d) => _duration = d),
      player.stream.playlist.listen((playlist) {
        if (playlist.index == _index) return;
        // Moved to another episode: save the one that was playing.
        _queueSave(_index, _position, _duration);
        _index = playlist.index;
        _position = Duration.zero;
        _duration = Duration.zero;
      }),
    ]);

    _openAtSavedPosition();
    _autosave = Timer.periodic(progressSaveInterval, (_) {
      if (player.state.playing) _queueSave(_index, _position, _duration);
    });
  }

  /// Opens the playlist with the first episode at its saved position. Read
  /// from the database rather than trusting [VideoPlayer.time]: the screen
  /// that opened the player may hold the position from before the last
  /// viewing.
  Future<void> _openAtSavedPosition() async {
    // A save from the previous viewing may still be in flight.
    await progressSaved;
    final episode = await (database.select(database.episodes)
          ..where((e) => e.id.equals(widget.episodeIds[widget.startIndex])))
        .getSingleOrNull();
    if (!mounted) return;
    final start = episode == null
        ? resumePosition(widget.time, watchStatusWatching)
        : resumePosition(episode.watchedTime, episode.watchStatus);

    final items = [
      for (var i = 0; i < widget.path.length; i++)
        // Media.start is applied once the file has loaded; a seek right
        // after open() could run before that and be lost.
        Media(widget.path[i], start: i == widget.startIndex ? start : null),
    ];
    await player.open(Playlist(items, index: widget.startIndex));
  }

  @override
  void dispose() {
    windowManager.setFullScreen(false);
    _autosave?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    // Close only after the pending writes; closing first loses them.
    _queueSave(_index, _position, _duration).whenComplete(database.close);
    outputSizer.dispose();
    player.dispose();
    super.dispose();
  }

  Future<void> _queueSave(int index, Duration position, Duration duration) {
    // Nothing loaded yet (e.g. closed while opening): keep the saved position.
    if (index < 0 || index >= widget.episodeIds.length) return progressSaved;
    if (duration == Duration.zero) return progressSaved;
    final id = widget.episodeIds[index];
    return trackProgressSave(() => (database.update(database.episodes)
          ..where((e) => e.id.equals(id)))
        .write(EpisodesCompanion(
            watchedTime: d.Value(position.inSeconds),
            watchStatus: d.Value(watchStatusFor(position, duration)),
            lastWatched: d.Value(DateTime.now()))));
  }

  Widget _desktopBottomButtonBar(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SizedBox(
              width: 258,
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  const MaterialDesktopPositionIndicator(
                      style: TextStyle(
                          height: 1.0,
                          fontSize: 13.0,
                          fontWeight: FontWeight.w400)),
                  CustomMaterialDesktopVolumeButton(controller: controller),
                ],
              ),
            ),
            Row(
              children: [
                const SizedBox(width: 10),
                IconButton(
                  onPressed: () async {
                    await player.previous();
                  },
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                IconButton(
                  onPressed: () async {
                    int currentPosition = player.state.position.inSeconds;
                    tempPosition.value =
                        Duration(seconds: skipDuration - currentPosition);
                    await player.seek(Duration(
                        seconds: max(0, currentPosition - skipDuration)));
                    tempPosition.value = null;
                  },
                  icon: const Icon(Icons.fast_rewind_rounded),
                  hoverColor: const Color.fromARGB(43, 100, 180, 246),
                ),
                CustomeMaterialDesktopPlayOrPauseButton(controller: controller),
                IconButton(
                  onPressed: () async {
                    int currentPosition = player.state.position.inSeconds;
                    int maxDuration = player.state.duration.inSeconds;
                    tempPosition.value = Duration(
                        seconds:
                            min(maxDuration, currentPosition + skipDuration));
                    await player.seek(Duration(
                        seconds:
                            min(maxDuration, currentPosition + skipDuration)));
                    tempPosition.value = null;
                  },
                  icon: const Icon(Icons.fast_forward_rounded),
                  hoverColor: const Color.fromARGB(43, 100, 180, 246),
                ),
                IconButton(
                  onPressed: () async {
                    await player.next();
                  },
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            SizedBox(
              width: 258,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // IconButton(
                  //   onPressed: () => _videoSettingDraggableMenu(context),
                  //   icon: const Icon(
                  //     Icons.video_settings,
                  //     color: Colors.white,
                  //   ),
                  // ),
                  CustomMaterialDesktopChangeAudioButton(
                    player: player,
                  ),
                  CustomMaterialDesktopCaptionsButton(
                    player: player,
                  ),
                  CustomMaterialDesktopPlaybackSpeedButton(player: player),
                  // IconButton(
                  //   icon: const Icon(Icons.fit_screen_outlined,
                  //       color: Colors.white),
                  //   onPressed: () async {
                  //     _changeFitLabel(ref);
                  //   },
                  // ),
                  CustomMaterialDesktopFullscreenButton(
                    controller: controller,
                  ),
                  const SizedBox(width: 10)
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    outputSizer.update(
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        centerTitle: true,
        backgroundColor: Colors.black,
        bottomOpacity: 0,
      ),
      body: Center(
        child: SizedBox(
          width: MediaQuery.of(context).size.width,
          height: MediaQuery.of(context).size.height,
          child: Video(
            // subtitleViewConfiguration: SubtitleViewConfiguration(visible: false, style: subtileTextStyle(ref)),
            subtitleViewConfiguration: hiddenSubtitles,
            controls: (state) => Stack(fit: StackFit.expand, children: [
              SubtitleOverlay(player: player),
              MovieControllerWidget(
                videoController: controller,
                bottomButtonBarWidget: _desktopBottomButtonBar(context),
                tempDuration: (value) {
                  tempPosition.value = value;
                },
              ),
            ]),
            controller: controller,
          ),
        ),
      ),
    );
  }
}
