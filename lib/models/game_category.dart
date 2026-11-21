import 'package:flutter/material.dart';
import '../services/igdb_service.dart';
import '../widgets/cover_card.dart';
import 'game.dart';

typedef GameLoader = Future<List<Game>> Function({
  required int limit,
  required int page,
  required bool includeAdultContent,
});

/// One way of listing games: a home row, a genre chip, or a "See all" page.
/// Home and the category screen both read from this list, so a row and its
/// "See all" page always show the same games.
class GameCategory {
  const GameCategory({
    required this.id,
    required this.title,
    required this.loader,
    this.subtitle,
    this.meta = CoverMeta.genre,
    this.icon,
  });

  final String id;
  final String title;
  final String? subtitle;
  final CoverMeta meta;
  final IconData? icon;
  final GameLoader loader;

  static final _igdb = IGDBService.instance;

  static final trending = GameCategory(
    id: 'trending',
    title: 'Trending now',
    subtitle: 'Most followed and played right now',
    meta: CoverMeta.genre,
    loader: ({required limit, required page, required includeAdultContent}) =>
        _igdb.getTrendingGames(
            limit: limit, page: page, includeAdultContent: includeAdultContent),
  );

  static final newReleases = GameCategory(
    id: 'new',
    title: 'New releases',
    subtitle: 'Out in the last six weeks',
    meta: CoverMeta.releaseDate,
    loader: ({required limit, required page, required includeAdultContent}) =>
        _igdb.getNewReleases(
            limit: limit, page: page, includeAdultContent: includeAdultContent),
  );

  static final comingSoon = GameCategory(
    id: 'upcoming',
    title: 'Coming soon',
    subtitle: 'Most anticipated, soonest first',
    meta: CoverMeta.comingDate,
    loader: ({required limit, required page, required includeAdultContent}) =>
        _igdb.getUpcomingGames(
            limit: limit, page: page, includeAdultContent: includeAdultContent),
  );

  static final popular = GameCategory(
    id: 'popular',
    title: 'Loved by players',
    subtitle: 'Top rated from the last three years',
    meta: CoverMeta.rating,
    loader: ({required limit, required page, required includeAdultContent}) =>
        _igdb.getPopularGames(
            limit: limit, page: page, includeAdultContent: includeAdultContent),
  );

  static GameCategory bestOf(int year) => GameCategory(
        id: 'best-of-$year',
        title: 'Best of $year',
        subtitle: 'The best-rated games released in $year',
        meta: CoverMeta.rating,
        loader: (
                {required limit,
                required page,
                required includeAdultContent}) =>
            _igdb.getBestOfYear(year,
                limit: limit,
                page: page,
                includeAdultContent: includeAdultContent),
      );

  /// Genre chips, in the order people look for them. `igdb` is the exact
  /// genre name IGDB uses.
  static final genres = <GameCategory>[
    _genre('RPG', 'Role-playing (RPG)', Icons.auto_stories_outlined),
    _genre('Adventure', 'Adventure', Icons.explore_outlined),
    _genre('Shooter', 'Shooter', Icons.gps_fixed),
    _genre('Platformer', 'Platform', Icons.stairs_outlined),
    _genre('Strategy', 'Strategy', Icons.psychology_outlined),
    _genre('Indie', 'Indie', Icons.palette_outlined),
    _genre('Puzzle', 'Puzzle', Icons.extension_outlined),
    _genre('Fighting', 'Fighting', Icons.sports_mma_outlined),
    _genre('Racing', 'Racing', Icons.flag_outlined),
    _genre('Sports', 'Sport', Icons.sports_soccer_outlined),
    _genre('Simulation', 'Simulator', Icons.precision_manufacturing_outlined),
    _genre('Hack and slash', "Hack and slash/Beat 'em up",
        Icons.flash_on_outlined),
    _genre('Tactics', 'Tactical', Icons.grid_on_outlined),
    _genre('Visual novel', 'Visual Novel', Icons.menu_book_outlined),
    _genre('Card and board', 'Card & Board Game', Icons.style_outlined),
    _genre('Arcade', 'Arcade', Icons.videogame_asset_outlined),
  ];

  static GameCategory _genre(String label, String igdb, IconData icon) =>
      GameCategory(
        id: 'genre:$igdb',
        title: label,
        subtitle: 'The most-played $label games',
        meta: CoverMeta.year,
        icon: icon,
        loader: (
                {required limit,
                required page,
                required includeAdultContent}) =>
            _igdb.browseGenre(igdb,
                limit: limit,
                page: page,
                includeAdultContent: includeAdultContent),
      );
}
