import 'dart:math';

import 'package:fast_cached_network_image/fast_cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:jellyone/screens/series_player.dart' as series_player;
import 'package:jellyone/screens/video_player.dart';
import 'package:jellyone/theme/app_styles.dart';
import 'package:jellyone/utils/continue_watching.dart';

class ContinueWatchingCard extends StatelessWidget {
  const ContinueWatchingCard({super.key, required this.item});

  final ContinueWatchingItem item;

  void _play(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => item.isMovie
            ? VideoPlayer(
                id: item.id,
                name: item.title,
                path: item.playlistPaths.first,
                time: item.watchedSeconds,
              )
            : series_player.VideoPlayer(
                name: item.playerTitle,
                path: item.playlistPaths,
                episodeIds: item.playlistIds,
                time: item.watchedSeconds,
                startIndex: item.startIndex,
              ),
      ),
    );
  }

  static const _width = 300.0;
  static const _imageHeight = 169.0; // 16:9 backdrop

  @override
  Widget build(BuildContext context) {
    final runtimeSeconds = item.runtimeMinutes * 60;
    // runtime is 0 for local specials with no TMDB data
    final progress = runtimeSeconds > 0
        ? (item.watchedSeconds / runtimeSeconds).clamp(0.03, 1.0)
        : 0.03;

    // Same layout as MediaCard / SeriesCard: a borderless card with the
    // image on top and a centred title and grey subtitle under it.
    return Row(
      children: [
        InkWell(
          onTap: () => _play(context),
          child: Card(
            elevation: 0,
            color: Colors.transparent,
            child: SizedBox(
              width: _width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    alignment: Alignment.bottomLeft,
                    children: [
                      Image(
                        image: FastCachedImageProvider(
                            'https://image.tmdb.org/t/p/original${item.imagePath}'),
                        width: _width,
                        height: _imageHeight,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const SizedBox(
                                width: _width,
                                height: _imageHeight,
                                child: ColoredBox(color: AppTheme.medium)),
                      ),
                      // Same size as the image: a taller overlay made the
                      // card taller than the row and overflowed it.
                      Container(
                        height: _imageHeight,
                        width: _width,
                        color: Colors.black.withValues(alpha: 0.50),
                        child: const Center(
                          child: Icon(Icons.play_arrow_rounded, size: 35.0),
                        ),
                      ),
                    ],
                  ),
                  Stack(
                    children: [
                      Container(
                        height: 4,
                        width: 300,
                        color: Colors.black,
                      ),
                      Container(
                        height: 4,
                        // runtime is 0 for local specials with no TMDB data
                        width: progress * 300,
                        color: Colors.blue.shade300.withValues(alpha: 0.6),
                      )
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      item.title,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: AppTheme.text, fontSize: 15),
                    ),
                  ),
                  Text(
                    item.subtitle ?? _timeLeft(runtimeSeconds),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: AppTheme.subText, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  String _timeLeft(int runtimeSeconds) {
    if (runtimeSeconds <= 0) return '';
    final left = max(0, runtimeSeconds - item.watchedSeconds) ~/ 60;
    return left >= 60 ? '${left ~/ 60}h ${left % 60}m left' : '${left}m left';
  }
}
