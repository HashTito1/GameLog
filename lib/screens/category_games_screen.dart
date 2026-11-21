import 'package:flutter/material.dart';
import '../models/game.dart';
import '../models/game_category.dart';
import '../services/content_filter_service.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';
import '../widgets/cover_card.dart';

/// "See all" for a home row or a genre: a grid of covers that loads more as
/// you scroll.
class CategoryGamesScreen extends StatefulWidget {
  const CategoryGamesScreen({super.key, required this.category});

  final GameCategory category;

  @override
  State<CategoryGamesScreen> createState() => _CategoryGamesScreenState();
}

class _CategoryGamesScreenState extends State<CategoryGamesScreen> {
  static const _pageSize = 24;

  final _games = <Game>[];
  final _seen = <String>{};
  final _scroll = ScrollController();
  int _page = 0;
  bool _loading = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) _loadMore();
    });
    _loadMore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final adult = await ContentFilterService.instance.isAdultContentEnabled();
      final next = await widget.category.loader(
        limit: _pageSize,
        page: _page + 1,
        includeAdultContent: adult,
      );
      if (!mounted) return;
      final fresh = next.where((g) => _seen.add(g.id)).toList();
      setState(() {
        _page++;
        _games.addAll(fresh);
        _done = next.length < _pageSize ~/ 2 || fresh.isEmpty;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load games. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.category.title)),
      body: LayoutBuilder(
        builder: (context, box) {
          const gutter = GameLogSpace.gutter;
          final columns = box.maxWidth >= 600 ? 5 : 3;
          final cardWidth =
              (box.maxWidth - gutter * 2 - GameLogSpace.m * (columns - 1)) /
                  columns;

          return CustomScrollView(
            controller: _scroll,
            slivers: [
              if (widget.category.subtitle != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                      gutter, 0, gutter, GameLogSpace.l),
                  sliver: SliverToBoxAdapter(
                    child:
                        Text(widget.category.subtitle!, style: text.bodySmall),
                  ),
                ),
              if (_games.isEmpty && _loading)
                _grid(
                    columns,
                    cardWidth,
                    List.generate(columns * 3,
                        (_) => CoverCardSkeleton(width: cardWidth)))
              else if (_games.isEmpty && _error != null)
                SliverFillRemaining(
                    hasScrollBody: false, child: _message(_error!, retry: true))
              else if (_games.isEmpty && _done)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _message('No games here yet. Check back soon.'),
                )
              else
                _grid(
                  columns,
                  cardWidth,
                  [
                    for (final g in _games)
                      CoverCard(
                          game: g, meta: widget.category.meta, width: cardWidth)
                  ],
                ),
              if (_games.isNotEmpty && (_loading || _error != null))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(GameLogSpace.xl),
                    child: Center(
                      child: _error != null
                          ? TextButton(
                              onPressed: _loadMore,
                              child:
                                  const Text('Couldn\'t load more. Try again'))
                          : SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: c.muted),
                            ),
                    ),
                  ),
                ),
              const SliverToBoxAdapter(
                  child: SizedBox(height: GameLogSpace.xxl)),
            ],
          );
        },
      ),
    );
  }

  Widget _grid(int columns, double cardWidth, List<Widget> children) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
      sliver: SliverGrid(
        delegate: SliverChildListDelegate(children),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: GameLogSpace.m,
          mainAxisSpacing: GameLogSpace.l,
          // cover (4:3 tall) + title (2 lines) + meta line
          mainAxisExtent: cardWidth * 4 / 3 + 62,
        ),
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(GameLogSpace.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.videogame_asset_off_outlined, color: c.muted, size: 40),
          const SizedBox(height: GameLogSpace.m),
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: GameLogType.body)),
          if (retry) ...[
            const SizedBox(height: GameLogSpace.l),
            OutlinedButton(
                onPressed: _loadMore, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }
}
