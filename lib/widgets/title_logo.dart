import 'package:fast_cached_network_image/fast_cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:jellyone/theme/app_styles.dart';

/// The TMDB title logo, or the title as text when there is no logo
/// (stored as an empty path) or it fails to load.
class TitleLogo extends StatelessWidget {
  const TitleLogo({
    super.key,
    required this.logoPath,
    required this.title,
    this.height = 120,
    this.width = 400,
  });

  final String logoPath;
  final String title;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    final text = SizedBox(
      height: height,
      width: width,
      child: Center(
        child: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppTheme.text,
            fontSize: 44,
            fontWeight: FontWeight.w800,
            height: 1.1,
            shadows: [Shadow(blurRadius: 12, color: Colors.black)],
          ),
        ),
      ),
    );

    if (logoPath.isEmpty) return text;

    return Image(
      image: FastCachedImageProvider(
          'https://image.tmdb.org/t/p/original$logoPath'),
      height: height,
      width: width,
      errorBuilder: (context, error, stackTrace) => text,
    );
  }
}
