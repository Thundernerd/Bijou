


import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/app_settings.dart';

/// The chosen character, or the default gradient avatar.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AppSettings.avatarUrl,
    builder: (context, url, _) {
      final fallback = Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [VyseColors.violet, VyseColors.accentHot]),
        ),
        child: Icon(Icons.person_rounded, size: size * .6, color: Colors.white),
      );
      return SizedBox.square(
        dimension: size,
        child: url == null
            ? fallback
            : ClipOval(
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  fadeInDuration: const Duration(milliseconds: 200),
                  errorWidget: (_, _, _) => fallback,
                ),
              ),
      );
    },
  );
}
