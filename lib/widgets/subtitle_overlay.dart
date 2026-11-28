import 'dart:math';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Hides media_kit's own subtitle text; [SubtitleOverlay] draws it instead.
/// media_kit paints the box with `TextStyle.backgroundColor`, which hugs
/// the first and last letter of each line and cannot be padded.
const hiddenSubtitles = SubtitleViewConfiguration(visible: false);

/// The player's subtitles, styled like media_kit's default (32 px white on
/// a translucent black box, scaled to the view) but with padding inside the
/// box. Put it in `Video.controls` so it is shown in fullscreen as well.
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({super.key, required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, constraints) {
        // Same scaling as media_kit: full size at 1920x1080 and above.
        final scale = sqrt(
            (constraints.maxWidth * constraints.maxHeight / (1920 * 1080))
                .clamp(0.0, 1.0));
        return StreamBuilder<List<String>>(
          stream: player.stream.subtitle,
          initialData: player.state.subtitle,
          builder: (context, snapshot) {
            final lines = [
              for (final text in snapshot.data ?? const <String>[])
                for (final line in text.split('\n'))
                  if (line.trim().isNotEmpty) line.trim(),
            ];
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final line in lines)
                      Container(
                        color: const Color(0xaa000000),
                        padding: EdgeInsets.symmetric(horizontal: 16 * scale),
                        child: Text(
                          line,
                          textAlign: TextAlign.center,
                          textScaler: TextScaler.linear(scale),
                          style: const TextStyle(
                            height: 1.4,
                            fontSize: 32,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
