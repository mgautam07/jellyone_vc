import 'dart:async';
import 'dart:math';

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
  final String path;
  final int id;
  final int time;

  const VideoPlayer(
      {super.key,
      required this.id,
      required this.name,
      required this.path,
      required this.time});

  @override
  State<VideoPlayer> createState() => _VideoPlayerState();
}

class _VideoPlayerState extends State<VideoPlayer> {
  late final Player player = Player();

  late final controller = VideoController(player);

  late final outputSizer = VideoOutputSizer(player, controller);

  final ValueNotifier<Duration?> tempPosition = ValueNotifier(null);
  final ValueNotifier<double> playbackSpeed = ValueNotifier(1.0);
  final int skipDuration = 10;

  final database = AppDatabase();
  Timer? _autosave;

  @override
  void initState() {
    super.initState();
    applyQualitySettings(player);
    _openAtSavedPosition();
    _autosave = Timer.periodic(progressSaveInterval, (_) {
      if (player.state.playing) _saveProgress();
    });
  }

  /// Opens the movie at its saved position. Read from the database rather
  /// than trusting [VideoPlayer.time]: the screen that opened the player may
  /// still hold the position from before the last viewing.
  Future<void> _openAtSavedPosition() async {
    // A save from the previous viewing may still be in flight.
    await progressSaved;
    final movie = await (database.select(database.moviesTable)
          ..where((t) => t.id.equals(widget.id)))
        .getSingleOrNull();
    if (!mounted) return;
    // Media.start is applied once the file has loaded; a seek right after
    // open() could run before that and be lost.
    await player.open(Media(widget.path,
        start: movie == null
            ? resumePosition(widget.time, watchStatusWatching)
            : resumePosition(movie.watchedTime, movie.watchStatus)));
  }

  @override
  void dispose() {
    windowManager.setFullScreen(false);
    _autosave?.cancel();
    // Close only after the save; closing first can drop it.
    _saveProgress().whenComplete(database.close);
    outputSizer.dispose();
    player.dispose();
    super.dispose();
  }

  Future<void> _saveProgress() {
    final position = player.state.position;
    final duration = player.state.duration;
    // Nothing loaded yet (e.g. closed while opening): keep the saved position.
    if (duration == Duration.zero) return progressSaved;
    return trackProgressSave(() => (database.update(database.moviesTable)
          ..where((tbl) => tbl.id.equals(widget.id)))
        .write(MoviesTableCompanion(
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
                    int currentPosition = player.state.position.inSeconds;
                    tempPosition.value =
                        Duration(seconds: skipDuration - currentPosition);
                    await player.seek(Duration(
                        seconds: max(0, currentPosition - skipDuration)));
                    tempPosition.value = null;
                  },
                  icon: const Icon(Icons.fast_rewind_rounded, size: 25.0),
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
                  icon: const Icon(Icons.fast_forward_rounded, size: 25.0),
                  hoverColor: const Color.fromARGB(43, 100, 180, 246),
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
