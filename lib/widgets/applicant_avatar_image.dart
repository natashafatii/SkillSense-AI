import 'package:flutter/material.dart';

import '../services/profile_service.dart';

/// Displays a candidate photo inside the existing avatar container.
class ApplicantAvatarImage extends StatelessWidget {
  final String? imageUrl;
  final String initials;
  final TextStyle initialsStyle;

  const ApplicantAvatarImage({
    super.key,
    required this.imageUrl,
    required this.initials,
    required this.initialsStyle,
  });

  @override
  Widget build(BuildContext context) {
    Widget fallback() => Center(child: Text(initials, style: initialsStyle));
    return LayoutBuilder(
      builder: (context, constraints) {
        final diameter = constraints.biggest.shortestSide;
        final pixels = diameter.isFinite && diameter > 0
            ? (diameter * MediaQuery.devicePixelRatioOf(context)).ceil()
            : null;
        final url = ProfileService.resolveCandidateProfileImageUrl(
          imageUrl,
          pixels: pixels,
        );
        if (url == null) return fallback();
        return ClipOval(
          child: Image.network(
            url,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            filterQuality: FilterQuality.medium,
            loadingBuilder: (context, child, progress) =>
                progress == null ? child : fallback(),
            errorBuilder: (context, error, stackTrace) => fallback(),
          ),
        );
      },
    );
  }
}
