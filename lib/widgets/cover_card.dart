import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../models/game.dart';
import '../screens/game_detail_screen.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

/// What the small line under a cover says.
enum CoverMeta { genre, releaseDate, comingDate, rating, year }

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

/// "12 Nov", or "12 Nov 2027" when not this year.
String shortDate(DateTime d) {
  final base = '${d.day} ${_months[d.month - 1]}';
  return d.year == DateTime.now().year ? base : '$base ${d.year}';
}

/// "Today", "Yesterday", "3 days ago" or a short date.
String releasedAgo(DateTime d) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(d.year, d.month, d.day))
      .inDays;
  if (days <= 0) return 'Out today';
  if (days == 1) return 'Out yesterday';
  if (days < 7) return 'Out $days days ago';
  return 'Out ${shortDate(d)}';
}

String metaFor(Game game, CoverMeta meta) {
  switch (meta) {
    case CoverMeta.genre:
      return game.genres.isNotEmpty
          ? shortGenre(game.genres.first)
          : game.releaseDate;
    case CoverMeta.releaseDate:
      return game.releasedAt != null
          ? releasedAgo(game.releasedAt!)
          : game.releaseDate;
    case CoverMeta.comingDate:
      return game.releasedAt != null
          ? 'Out ${shortDate(game.releasedAt!)}'
          : 'Coming soon';
    case CoverMeta.rating:
      return game.averageRating > 0
          ? game.averageRating.toStringAsFixed(1)
          : game.releaseDate;
    case CoverMeta.year:
      return game.releaseDate;
  }
}

String shortGenre(String g) {
  const map = {
    'Role-playing (RPG)': 'RPG',
    'Real Time Strategy (RTS)': 'Strategy',
    'Turn-based strategy (TBS)': 'Strategy',
    "Hack and slash/Beat 'em up": 'Hack and slash',
    'Card & Board Game': 'Card and board',
    'Point-and-click': 'Point and click',
    'Platform': 'Platformer',
    'Sport': 'Sports',
    'Simulator': 'Simulation',
  };
  return map[g] ?? g;
}

void openGame(BuildContext context, Game game) {
  Navigator.of(context).push(
    MaterialPageRoute(
        builder: (_) => GameDetailScreen(gameId: game.id, initialGame: game)),
  );
}

/// Picks the IGDB cover size that fits how big the cover is drawn, so small
/// thumbnails don't download large files. Other URLs are left alone.
String sizedCoverUrl(String url, double logicalWidth, double devicePixelRatio) {
  if (!url.contains('images.igdb.com')) return url;
  final px = logicalWidth * devicePixelRatio;
  final size = px <= 90 ? 't_cover_small' : (px <= 264 ? 't_cover_big' : 't_cover_big_2x');
  return url.replaceFirst(RegExp(r'/t_[a-z0-9_]+/'), '/$size/');
}

/// The cover image on its own, with a quiet placeholder while loading.
/// If a download fails (common on weak connections) it tries again a few
/// times instead of staying blank.
class GameCover extends StatefulWidget {
  const GameCover({super.key, required this.url, required this.width, required this.height});

  final String url;
  final double width;
  final double height;

  @override
  State<GameCover> createState() => _GameCoverState();
}

class _GameCoverState extends State<GameCover> {
  static const _maxRetries = 3;
  int _attempt = 0;
  bool _retryScheduled = false;

  void _scheduleRetry(String url) {
    if (_retryScheduled || _attempt >= _maxRetries) return;
    _retryScheduled = true;
    Future.delayed(Duration(seconds: 2 * (_attempt + 1)), () async {
      if (!kIsWeb) await CachedNetworkImage.evictFromCache(url);
      if (!mounted) return;
      setState(() {
        _attempt++;
        _retryScheduled = false;
      });
    });
  }

  @override
  void didUpdateWidget(GameCover old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _attempt = 0;
      _retryScheduled = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final placeholder = Container(
      width: widget.width,
      height: widget.height,
      color: c.board,
      alignment: Alignment.center,
      child: Icon(Icons.videogame_asset_outlined, color: c.ledge, size: widget.width * 0.3),
    );
    if (widget.url.isEmpty) {
      return ClipRRect(borderRadius: BorderRadius.circular(GameLogRadius.small), child: placeholder);
    }
    final url = sizedCoverUrl(widget.url, widget.width, dpr);
    final cacheWidth = (widget.width * dpr).round();
    final Widget image;
    if (kIsWeb) {
      // In the browser, load directly: the browser caches images itself, and
      // the cache library held every cover back for several seconds.
      image = Image.network(
        url,
        key: ValueKey('$url#$_attempt'),
        width: widget.width,
        height: widget.height,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        frameBuilder: (_, child, frame, wasSync) => wasSync || frame != null ? child : placeholder,
        errorBuilder: (_, __, ___) {
          _scheduleRetry(url);
          return placeholder;
        },
      );
    } else {
      image = CachedNetworkImage(
        key: ValueKey('$url#$_attempt'),
        imageUrl: url,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.cover,
        memCacheWidth: cacheWidth,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, __) => placeholder,
        errorWidget: (_, __, ___) {
          _scheduleRetry(url);
          return placeholder;
        },
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(GameLogRadius.small), child: image);
  }
}

/// A game in a row or grid: cover, title, and one line of context.
class CoverCard extends StatelessWidget {
  const CoverCard(
      {super.key,
      required this.game,
      this.meta = CoverMeta.genre,
      this.width = 112});

  final Game game;
  final CoverMeta meta;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final metaText = metaFor(game, meta);
    final showStar = meta == CoverMeta.rating && game.averageRating > 0;
    return Semantics(
      button: true,
      label: '${game.title}, $metaText',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => openGame(context, game),
        borderRadius: BorderRadius.circular(GameLogRadius.small),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GameCover(
                  url: game.coverImage, width: width, height: width * 4 / 3),
              const SizedBox(height: GameLogSpace.s),
              Text(
                game.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: GameLogType.meta,
                  fontWeight: FontWeight.w600,
                  color: c.label,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  if (showStar) ...[
                    Icon(Icons.star_rounded, size: 13, color: c.save),
                    const SizedBox(width: 2),
                  ],
                  Flexible(
                    child: Text(
                      metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: GameLogType.label + 1, color: c.muted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A grey stand-in for a cover card while a row loads.
class CoverCardSkeleton extends StatelessWidget {
  const CoverCardSkeleton({super.key, this.width = 112});

  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: width,
            height: width * 4 / 3,
            decoration: BoxDecoration(
                color: c.board,
                borderRadius: BorderRadius.circular(GameLogRadius.small)),
          ),
          const SizedBox(height: GameLogSpace.s),
          Container(width: width * 0.8, height: 10, color: c.board),
          const SizedBox(height: 6),
          Container(width: width * 0.5, height: 8, color: c.board),
        ],
      ),
    );
  }
}
