import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../theme/gamelog_colors.dart';

/// A person's picture, or their initial on a neutral circle when they have
/// none. Used everywhere a user appears so avatars look the same.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.name, this.imageUrl, this.size = 36});

  final String name;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: c.ledge,
      child: Text(
        name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?',
        style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w700, color: c.label),
      ),
    );
    return Semantics(
      label: '$name\'s picture',
      image: true,
      child: ClipOval(
        child: imageUrl == null || imageUrl!.isEmpty
            ? initial
            : kIsWeb
                ? Image.network(
                    imageUrl!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, frame, wasSync) => wasSync || frame != null ? child : initial,
                    errorBuilder: (_, __, ___) => initial,
                  )
                : CachedNetworkImage(
                    imageUrl: imageUrl!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => initial,
                    errorWidget: (_, __, ___) => initial,
                  ),
      ),
    );
  }
}
