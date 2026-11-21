import 'dart:math';
import 'package:flutter/material.dart';
import '../models/game.dart';
import '../models/game_category.dart';
import '../models/user_rating.dart';
import '../services/cache_service.dart';
import '../services/content_filter_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/igdb_service.dart';
import '../services/rating_service.dart';
import '../services/recommendation_service.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';
import '../widgets/cover_card.dart';
import '../widgets/tab_title_bar.dart';
import 'auth/auth_widgets.dart';
import 'category_games_screen.dart';
import 'notifications_screen.dart';

/// Home: genre chips, a game of the day, friends' reviews, then rows of games.
/// Each row loads on its own and disappears if it has nothing to show.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// A row's games: null while loading, empty when there's nothing (or it failed).
class _Row {
  _Row(this.category);
  final GameCategory category;
  List<Game>? games;
  bool failed = false;
}

class _HomeScreenState extends State<HomeScreen> {
  static const _rowLimit = 12;

  late List<_Row> _rows;
  late _Row _forYou;
  Game? _gameOfTheDay;
  List<UserRating> _friendReviews = [];
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _setUpRows();
    _load();
  }

  void _setUpRows() {
    _forYou = _Row(GameCategory(
      id: 'for-you',
      title: 'For you',
      subtitle: 'Picked from the games on your shelf',
      loader: (
          {required limit, required page, required includeAdultContent}) async {
        if (page > 1) return <Game>[];
        return RecommendationService.instance
            .getPersonalizedRecommendations(limit: limit);
      },
    ));
    _rows = [
      _Row(GameCategory.trending),
      _Row(GameCategory.newReleases),
      _Row(GameCategory.comingSoon),
      _forYou,
      _Row(GameCategory.popular),
      _Row(GameCategory.bestOf(DateTime.now().year - 1)),
    ];
  }

  Future<void> _load() async {
    final adult = await ContentFilterService.instance.isAdultContentEnabled();
    _loadFriendReviews();

    // One row at a time, in reading order, so the top of the screen fills
    // first and IGDB isn't hit with everything at once.
    final shown = <String>{};
    for (final row in _rows) {
      if (!mounted) return;
      try {
        final games = await row.category
            .loader(limit: _rowLimit, page: 1, includeAdultContent: adult);
        if (!mounted) return;
        // Skip games an earlier row already showed, unless that leaves too few.
        final distinct = _withoutSpinOffs(games);
        final fresh = distinct.where((g) => !shown.contains(g.id)).toList();
        // A best-of list is a ranking, so it keeps its order and top games.
        final ranked = row.category.id.startsWith('best-of');
        final display = !ranked && fresh.length >= 4 ? fresh : distinct;
        shown.addAll(display.map((g) => g.id));
        setState(() => row.games = display);
        // Prefer a well-rated game for the daily pick; fall back to trending.
        if (identical(row.category, GameCategory.popular) && games.isNotEmpty) {
          _pickGameOfTheDay(games);
        } else if (_gameOfTheDay == null && row == _rows.first) {
          _pickGameOfTheDay(games);
        }
      } catch (e) {
        debugPrint('Home row ${row.category.id} failed: $e');
        if (!mounted) return;
        setState(() {
          row.games = const [];
          row.failed = true;
        });
      }
    }
  }

  /// Drops "Grand Theft Auto V: Story Mode" when "Grand Theft Auto V" is
  /// already in the row, so a row shows different games.
  static List<Game> _withoutSpinOffs(List<Game> games) {
    final kept = <Game>[];
    for (final g in games) {
      final t = g.title.toLowerCase();
      final isSpinOff = kept.any((k) {
        final base = k.title.toLowerCase();
        return t != base &&
            (t.startsWith('$base:') ||
                t.startsWith('$base -') ||
                t.startsWith('$base ('));
      });
      if (!isSpinOff) kept.add(g);
    }
    return kept;
  }

  /// The same pick all day, a new one tomorrow.
  void _pickGameOfTheDay(List<Game> games) {
    final withCovers = games
        .where((g) => g.coverImage.isNotEmpty && g.description.isNotEmpty)
        .toList();
    if (withCovers.isEmpty) return;
    final now = DateTime.now();
    final seed = now.year * 1000 + now.month * 40 + now.day;
    setState(() =>
        _gameOfTheDay = withCovers[Random(seed).nextInt(withCovers.length)]);
  }

  Future<void> _loadFriendReviews() async {
    final user = FirebaseAuthService.instance.currentUser;
    if (user == null) return;
    try {
      final reviews =
          await RatingService.getFriendRecentRatings(user.uid, limit: 10);
      if (mounted) setState(() => _friendReviews = reviews);
    } catch (e) {
      debugPrint('Friend reviews failed: $e');
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await CacheService.clearAllCache();
    setState(() {
      _setUpRows();
      _gameOfTheDay = null;
      _refreshing = false;
    });
    await _load();
  }

  bool get _allFailed =>
      _rows.where((r) => r != _forYou).every((r) => r.failed);

  void _openCategory(GameCategory category) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => CategoryGamesScreen(category: category)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _header()),
              SliverToBoxAdapter(child: _genreChips()),
              if (_allFailed && !_refreshing)
                SliverToBoxAdapter(child: _loadError())
              else ...[
                if (_gameOfTheDay != null)
                  SliverToBoxAdapter(
                      child: _GameOfTheDay(game: _gameOfTheDay!)),
                if (_friendReviews.isNotEmpty)
                  SliverToBoxAdapter(
                      child: _FriendReviews(reviews: _friendReviews)),
                for (final row in _rows)
                  if (row.games == null || row.games!.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _GameRow(
                          row: row,
                          onSeeAll: () => _openCategory(row.category)),
                    ),
              ],
              const SliverToBoxAdapter(
                  child: SizedBox(height: GameLogSpace.xxl)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return TabTitleBar(
      title: 'GameLog',
      leading: const GameLogMark(size: 26),
      actions: [
        TitleBarAction(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Notifications',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
        ),
      ],
    );
  }

  Widget _genreChips() {
    final c = context.colors;
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s,
            GameLogSpace.gutter, GameLogSpace.s),
        itemCount: GameCategory.genres.length,
        separatorBuilder: (_, __) => const SizedBox(width: GameLogSpace.s),
        itemBuilder: (context, i) {
          final genre = GameCategory.genres[i];
          return Material(
            color: c.board,
            shape: StadiumBorder(side: BorderSide(color: c.ledge)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _openCategory(genre),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(genre.icon, size: 18, color: c.muted),
                    const SizedBox(width: 6),
                    Text(
                      genre.title,
                      style: TextStyle(
                          fontSize: GameLogType.meta,
                          fontWeight: FontWeight.w600,
                          color: c.label),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _loadError() {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GameLogSpace.gutter, GameLogSpace.xxl, GameLogSpace.gutter, 0),
      child: Column(
        children: [
          Icon(Icons.cloud_off_outlined, color: c.muted, size: 40),
          const SizedBox(height: GameLogSpace.m),
          Text(
            "Couldn't load games. Check your connection and try again.",
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: GameLogType.body),
          ),
          const SizedBox(height: GameLogSpace.l),
          OutlinedButton(onPressed: _refresh, child: const Text('Try again')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle, this.onSeeAll});

  final String title;
  final String? subtitle;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GameLogSpace.gutter, GameLogSpace.xl, GameLogSpace.s, GameLogSpace.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                    header: true, child: Text(title, style: text.titleLarge)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!,
                      style: text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              child: Text('See all', semanticsLabel: 'See all $title'),
            ),
        ],
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow({required this.row, required this.onSeeAll});

  final _Row row;
  final VoidCallback onSeeAll;

  static const _cardWidth = 112.0;

  @override
  Widget build(BuildContext context) {
    final games = row.games;
    final canSeeAll = row.category.id != 'for-you' &&
        !row.category.id.startsWith('best-of') &&
        (games?.length ?? 0) >= 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: row.category.title,
          subtitle: row.category.subtitle,
          onSeeAll: canSeeAll ? onSeeAll : null,
        ),
        SizedBox(
          height: _cardWidth * 4 / 3 + 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding:
                const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
            physics:
                games == null ? const NeverScrollableScrollPhysics() : null,
            itemCount: games?.length ?? 4,
            separatorBuilder: (_, __) => const SizedBox(width: GameLogSpace.m),
            itemBuilder: (context, i) => games == null
                ? const CoverCardSkeleton(width: _cardWidth)
                : CoverCard(
                    game: games[i], meta: row.category.meta, width: _cardWidth),
          ),
        ),
      ],
    );
  }
}

class _GameOfTheDay extends StatelessWidget {
  const _GameOfTheDay({required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final facts = [
      if (game.genres.isNotEmpty) metaFor(game, CoverMeta.genre),
      if (game.releaseDate.isNotEmpty && game.releaseDate != 'TBA')
        game.releaseDate,
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GameLogSpace.gutter, GameLogSpace.m, GameLogSpace.gutter, 0),
      child: Semantics(
        button: true,
        label: 'Game of the day: ${game.title}',
        child: Material(
          color: c.board,
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openGame(context, game),
            child: Padding(
              padding: const EdgeInsets.all(GameLogSpace.m),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GameCover(url: game.coverImage, width: 96, height: 128),
                  const SizedBox(width: GameLogSpace.l),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Game of the day',
                              style: text.labelMedium?.copyWith(color: c.save)),
                          const SizedBox(height: GameLogSpace.xs),
                          Text(
                            game.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GameLogType.titleStyle(c.label)
                                .copyWith(fontSize: 24, height: 1.05),
                          ),
                          if (facts.isNotEmpty) ...[
                            const SizedBox(height: GameLogSpace.xs),
                            Text(facts, style: text.bodySmall),
                          ],
                          const SizedBox(height: GameLogSpace.s),
                          Text(
                            game.description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                                color: c.label.withValues(alpha: 0.8),
                                height: 1.35),
                          ),
                          if (game.averageRating > 0) ...[
                            const SizedBox(height: GameLogSpace.s),
                            Row(
                              children: [
                                Icon(Icons.star_rounded,
                                    size: 16, color: c.save),
                                const SizedBox(width: 3),
                                Text(
                                  game.averageRating.toStringAsFixed(1),
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: c.label,
                                      fontSize: GameLogType.meta),
                                ),
                                Text(' on IGDB', style: text.bodySmall),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FriendReviews extends StatelessWidget {
  const _FriendReviews({required this.reviews});

  final List<UserRating> reviews;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
            title: 'From your friends',
            subtitle: 'Their latest ratings and reviews'),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding:
                const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
            itemCount: reviews.length,
            separatorBuilder: (_, __) => const SizedBox(width: GameLogSpace.m),
            itemBuilder: (context, i) => _FriendReviewCard(review: reviews[i]),
          ),
        ),
      ],
    );
  }
}

class _FriendReviewCard extends StatefulWidget {
  const _FriendReviewCard({required this.review});

  final UserRating review;

  @override
  State<_FriendReviewCard> createState() => _FriendReviewCardState();
}

class _FriendReviewCardState extends State<_FriendReviewCard> {
  // Kept in state so rebuilds don't fetch the game again.
  late final Future<Game?> _game =
      IGDBService.instance.getGameDetails(widget.review.gameId);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final review = widget.review;
    final name = review.displayName?.isNotEmpty == true
        ? review.displayName!
        : review.username;
    return FutureBuilder<Game?>(
      future: _game,
      builder: (context, snap) {
        final game = snap.data;
        return SizedBox(
          width: 260,
          child: Material(
            color: c.board,
            borderRadius: BorderRadius.circular(GameLogRadius.medium),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: game == null ? null : () => openGame(context, game),
              child: Padding(
                padding: const EdgeInsets.all(GameLogSpace.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GameCover(
                        url: game?.coverImage ?? '', width: 54, height: 72),
                    const SizedBox(width: GameLogSpace.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            game?.title ?? ' ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: c.label,
                                fontSize: GameLogType.meta),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: c.muted,
                                      fontSize: GameLogType.label + 1),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.star_rounded, size: 13, color: c.save),
                              Text(
                                review.rating.toStringAsFixed(1),
                                style: TextStyle(
                                    color: c.label,
                                    fontSize: GameLogType.label + 1,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          if (review.review?.trim().isNotEmpty == true) ...[
                            const SizedBox(height: GameLogSpace.xs),
                            Text(
                              review.review!.trim(),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.label.withValues(alpha: 0.85),
                                fontSize: GameLogType.label + 1,
                                fontStyle: FontStyle.italic,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
