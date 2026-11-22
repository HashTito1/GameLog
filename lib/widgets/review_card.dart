import 'package:flutter/material.dart';
import '../models/user_rating.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';
import 'cover_card.dart';
import 'star_rating_widget.dart';
import 'user_avatar.dart';

/// One person's rating and review of a game. Used on the game page, the
/// all-reviews page and above comments, so reviews look the same everywhere.
class ReviewCard extends StatelessWidget {
  const ReviewCard({
    super.key,
    required this.rating,
    this.isFriend = false,
    this.liked = false,
    this.onLike,
    this.onComments,
    this.onOpenProfile,
    this.maxLines = 6,
    this.displayName,
    this.avatarUrl,
  });

  final UserRating rating;
  final bool isFriend;
  final bool liked;
  final VoidCallback? onLike;
  final VoidCallback? onComments;
  final VoidCallback? onOpenProfile;
  final int? maxLines;

  /// Overrides for when the rating document lacks the latest profile data.
  final String? displayName;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = (displayName?.isNotEmpty == true)
        ? displayName!
        : (rating.displayName?.isNotEmpty == true ? rating.displayName! : rating.username);
    final review = rating.review?.trim() ?? '';

    return Container(
      padding: const EdgeInsets.fromLTRB(GameLogSpace.m, GameLogSpace.m, GameLogSpace.m, GameLogSpace.xs),
      decoration: BoxDecoration(
        color: c.board,
        borderRadius: BorderRadius.circular(GameLogRadius.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onOpenProfile,
            borderRadius: BorderRadius.circular(GameLogRadius.small),
            child: Row(
              children: [
                UserAvatar(name: name, imageUrl: avatarUrl ?? rating.profileImage, size: 32),
                const SizedBox(width: GameLogSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w700, color: c.label),
                            ),
                          ),
                          if (isFriend) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.people_alt_outlined, size: 14, color: c.muted),
                            const SizedBox(width: 2),
                            Text('Friend', style: TextStyle(fontSize: GameLogType.label, color: c.muted)),
                          ],
                        ],
                      ),
                      Text(shortDate(rating.updatedAt), style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted)),
                    ],
                  ),
                ),
                StarRatingWidget(rating: rating.rating, size: 15),
                const SizedBox(width: 6),
                Text(
                  rating.rating.toStringAsFixed(1),
                  style: TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w700, color: c.label),
                ),
              ],
            ),
          ),
          if (review.isNotEmpty) ...[
            const SizedBox(height: GameLogSpace.s),
            Text(
              review,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: TextStyle(fontSize: GameLogType.body, height: 1.45, color: c.label.withValues(alpha: 0.9)),
            ),
          ],
          Row(
            children: [
              TextButton.icon(
                onPressed: onLike,
                icon: Icon(liked ? Icons.favorite : Icons.favorite_border, size: 18, color: liked ? c.dropped : c.muted),
                label: Text('${rating.likeCount}', style: TextStyle(color: c.muted)),
              ),
              TextButton.icon(
                onPressed: onComments,
                icon: Icon(Icons.chat_bubble_outline, size: 18, color: c.muted),
                label: Text('${rating.commentCount}', style: TextStyle(color: c.muted)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
