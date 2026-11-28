import 'dart:async';
import 'dart:ui' show Size;

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// mpv settings that replace media_kit's speed-first defaults
/// (`scale=bilinear`, `dither=no`, no linear/sigmoid scaling,
/// `hdr-compute-peak=no`), which look noticeably softer than VLC and band
/// on 10-bit sources. On a weak GPU, `spline36` is a lighter `scale`.
const qualityProperties = <String, String>{
  'scale': 'ewa_lanczossharp',
  'cscale': 'ewa_lanczossharp',
  'dscale': 'mitchell',
  'dither': 'fruit',
  'correct-downscaling': 'yes',
  'linear-downscaling': 'yes',
  'sigmoid-upscaling': 'yes',
  'hdr-compute-peak': 'yes',
  'deband': 'yes',
};

/// Applies [qualityProperties] to [player]. These can change at runtime, so
/// this does not need to finish before `open`.
Future<void> applyQualitySettings(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  for (final entry in qualityProperties.entries) {
    try {
      await platform.setProperty(entry.key, entry.value);
    } catch (_) {
      // An option this libmpv build does not know; keep the default.
    }
  }
}

/// Size of a [video] frame scaled to fit inside [box], keeping its aspect.
Size fittedVideoSize(Size video, Size box) {
  final scale = (box.width / video.width) < (box.height / video.height)
      ? box.width / video.width
      : box.height / video.height;
  return Size(video.width * scale, video.height * scale);
}

/// Makes mpv render frames at the size they are shown on screen.
///
/// By default mpv renders at the file's resolution and Flutter then rescales
/// the texture with a basic bilinear filter, so the picture is scaled twice.
/// Matching the output size lets mpv do the only scaling, with the filters
/// from [qualityProperties].
class VideoOutputSizer {
  VideoOutputSizer(this.player, this.controller) {
    _subscriptions = [
      player.stream.width.listen((_) => _schedule()),
      player.stream.height.listen((_) => _schedule()),
    ];
  }

  final Player player;
  final VideoController controller;

  late final List<StreamSubscription> _subscriptions;
  Size? _box;
  Size? _applied;
  Timer? _debounce;

  /// Call with the area the video is drawn in, in physical pixels.
  void update(Size boxInPixels) {
    if (boxInPixels == _box) return;
    _box = boxInPixels;
    _schedule();
  }

  // Debounced so dragging the window edge does not resize the texture on
  // every frame.
  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _apply);
  }

  void _apply() {
    final width = player.state.width;
    final height = player.state.height;
    final box = _box;
    if (width == null || height == null || width == 0 || height == 0) return;
    if (box == null || box.isEmpty) return;

    final fitted =
        fittedVideoSize(Size(width.toDouble(), height.toDouble()), box);
    final target =
        Size(fitted.width.roundToDouble(), fitted.height.roundToDouble());
    if (target == _applied || target.isEmpty) return;
    _applied = target;
    controller.setSize(
        width: target.width.toInt(), height: target.height.toInt());
  }

  void dispose() {
    _debounce?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
  }
}
