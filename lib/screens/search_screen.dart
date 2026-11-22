import 'dart:async';
import 'package:flutter/material.dart';
import '../models/game.dart';
import '../services/igdb_service.dart';
import '../services/content_filter_service.dart';

import 'package:gamelog/theme/gamelog_colors.dart';
import '../widgets/tab_title_bar.dart';
import '../widgets/cover_card.dart';
import '../models/game_category.dart';
import '../theme/gamelog_type.dart';
import 'category_games_screen.dart';
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;
  List<Game> _searchResults = [];
  bool _isLoading = false;
  // Filter options
  String _selectedGenre = 'all';
  String _selectedPlatform = 'all';
  String _selectedOrdering = '-rating'; // Default to rating for better results
  RangeValues _metacriticRange = const RangeValues(0, 100);
  RangeValues _releasedYearRange = RangeValues(2020, DateTime.now().year.toDouble() + 2); // Focus on recent games including upcoming

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _searchGames(query);
    });
  }

  Future<void> _searchGames(String query) async {
    if (query.isEmpty) {
      setState(() {
        _searchResults = [];
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Get adult content preference
      final adultContentEnabled = await ContentFilterService.instance.isAdultContentEnabled();
      
      // Enhanced search with better ordering for popular/recent results
      final games = await IGDBService.instance.searchGames(
        query,
        limit: 40, // Get more results for better sorting
        genres: _selectedGenre != 'all' ? [_selectedGenre] : null,
        ordering: _selectedOrdering,
      );
      
      // Apply content filtering
      List<Game> filteredGames = games;
      if (!adultContentEnabled) {
        filteredGames = games.where((game) {
          // Basic content filtering based on title and description
          final title = game.title.toLowerCase();
          final description = game.description.toLowerCase();
          
          const adultKeywords = [
            'adult', 'erotic', 'nsfw', 'mature', 'sexual', 'nude', 'xxx', '18+', 'hentai'
          ];
          
          return !adultKeywords.any((keyword) => 
            title.contains(keyword) || description.contains(keyword)
          );
        }).toList();
      }

      // Enhanced result prioritization: popular and recent games first
      filteredGames.sort((a, b) {
        // First priority: rating (popular games)
        final ratingDiff = b.averageRating.compareTo(a.averageRating);
        if (ratingDiff != 0) return ratingDiff;
        
        // Second priority: release year (recent games)
        final yearA = int.tryParse(a.releaseDate) ?? 0;
        final yearB = int.tryParse(b.releaseDate) ?? 0;
        final yearDiff = yearB.compareTo(yearA);
        if (yearDiff != 0) return yearDiff;
        
        // Third priority: review count (more reviewed = more popular)
        return b.totalReviews.compareTo(a.totalReviews);
      });
      
      if (mounted) {
        setState(() {
          _searchResults = filteredGames.take(20).toList(); // Limit final results
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchResults = [];
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't search. Check your connection and try again.")),
        );
      }
    }
  }

  void _clearFilters() {
    setState(() {
      _selectedGenre = 'all';
      _selectedPlatform = 'all';
      _selectedOrdering = '-rating';
      _metacriticRange = const RangeValues(0, 100);
      _releasedYearRange = RangeValues(2020, DateTime.now().year.toDouble() + 2);
    });
    _searchGames(_searchController.text);
  }



  Future<void> _openAdvancedSearch(BuildContext context) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (context) => AdvancedSearchScreen(
          initialGenre: _selectedGenre,
          initialPlatform: _selectedPlatform,
          initialOrdering: _selectedOrdering,
          initialMetacriticRange: _metacriticRange,
          initialReleasedYearRange: _releasedYearRange,
        ),
      ),
    );

    if (result != null) {
      setState(() {
        _selectedGenre = result['genre'] ?? _selectedGenre;
        _selectedPlatform = result['platform'] ?? _selectedPlatform;
        _selectedOrdering = result['ordering'] ?? _selectedOrdering;
        _metacriticRange = result['metacriticRange'] ?? _metacriticRange;
        _releasedYearRange = result['releasedYearRange'] ?? _releasedYearRange;
      });
      _searchGames(_searchController.text);
    }
  }

  Widget _buildHeader(ThemeData theme) {
    return TabTitleBar(
      title: 'Search',
      actions: [
        TitleBarAction(
          icon: Icons.tune_rounded,
          tooltip: 'Advanced search',
          onPressed: () => _openAdvancedSearch(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // Fixed header section
            _buildHeader(theme),
            _buildSearchBar(theme),
            
            // Scrollable content area
            Expanded(
              child: _buildSearchContent(theme),
            ),
          ],
        ),
      ),
    );
  }



  Widget _buildSearchBar(ThemeData theme) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.m),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _searchController,
        builder: (context, value, _) => TextField(
          controller: _searchController,
          onChanged: _onSearchChanged,
          onSubmitted: (q) {
            _debounceTimer?.cancel();
            if (q.trim().isNotEmpty) _searchGames(q.trim());
          },
          textInputAction: TextInputAction.search,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: 'Games, studios, series',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close, color: c.muted),
                    tooltip: 'Clear search',
                    onPressed: () {
                      _searchController.clear();
                      _onSearchChanged('');
                      setState(() => _searchResults = []);
                    },
                  ),
          ),
        ),
      ),
    );
  }

  bool get _filtersOn => _selectedGenre != 'all' || _selectedPlatform != 'all';

  Widget _buildSearchContent(ThemeData theme) {
    if (_searchController.text.trim().isEmpty) {
      return _buildEmptyState(theme);
    }
    if (_isLoading) {
      return ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: GameLogSpace.m),
        itemBuilder: (_, __) => Row(
          children: [
            Container(width: 54, height: 72, decoration: BoxDecoration(color: context.colors.board, borderRadius: BorderRadius.circular(GameLogRadius.small))),
            const SizedBox(width: GameLogSpace.m),
            Expanded(child: Container(height: 14, color: context.colors.board)),
            const SizedBox(width: 80),
          ],
        ),
      );
    }
    if (_searchResults.isEmpty) {
      return _buildNoResultsState(theme);
    }
    return _buildSearchResults(theme);
  }

  /// Before you type: browse by genre instead of a blank screen.
  Widget _buildEmptyState(ThemeData theme) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 600 ? 4 : 2;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s, GameLogSpace.gutter, GameLogSpace.m),
              sliver: SliverToBoxAdapter(
                child: Semantics(header: true, child: Text('Browse by genre', style: Theme.of(context).textTheme.titleLarge)),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.xxl),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: GameLogSpace.s,
                  crossAxisSpacing: GameLogSpace.s,
                  mainAxisExtent: 56,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, i) {
                    final g = GameCategory.genres[i];
                    return Material(
                      color: c.board,
                      borderRadius: BorderRadius.circular(GameLogRadius.medium),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => CategoryGamesScreen(category: g)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.m),
                          child: Row(
                            children: [
                              Icon(g.icon, color: c.muted, size: 20),
                              const SizedBox(width: GameLogSpace.s),
                              Expanded(
                                child: Text(
                                  g.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w600, color: c.label, fontSize: GameLogType.meta + 1),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                  childCount: GameCategory.genres.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNoResultsState(ThemeData theme) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GameLogSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 40, color: c.muted),
            const SizedBox(height: GameLogSpace.m),
            Text(
              'No games match "${_searchController.text.trim()}".',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w600, color: c.label),
            ),
            const SizedBox(height: GameLogSpace.xs),
            Text(
              _filtersOn ? 'Your filters may be hiding results.' : 'Check the spelling, or try a shorter name.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: GameLogType.meta, color: c.muted),
            ),
            if (_filtersOn) ...[
              const SizedBox(height: GameLogSpace.l),
              OutlinedButton(onPressed: _clearFilters, child: const Text('Clear filters')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults(ThemeData theme) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.xxl),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _searchResults.length,
      separatorBuilder: (_, __) => Divider(height: GameLogSpace.l, color: context.colors.ledge),
      itemBuilder: (context, index) => _buildGameItem(_searchResults[index], theme),
    );
  }

  Widget _buildGameItem(Game game, ThemeData theme) {
    final c = context.colors;
    final facts = [
      if (game.releaseDate.isNotEmpty && game.releaseDate != 'TBA') game.releaseDate.split('-')[0],
      if (game.genres.isNotEmpty) shortGenre(game.genres.first),
    ].join(', ');
    return Semantics(
      button: true,
      label: '${game.title}${facts.isNotEmpty ? ', $facts' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => openGame(context, game),
        borderRadius: BorderRadius.circular(GameLogRadius.small),
        child: Row(
          children: [
            GameCover(url: game.coverImage, width: 54, height: 72),
            const SizedBox(width: GameLogSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    game.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w700, color: c.label),
                  ),
                  if (facts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(facts, style: TextStyle(fontSize: GameLogType.meta, color: c.muted)),
                  ],
                  if (game.developer.isNotEmpty && game.developer != 'Unknown Developer') ...[
                    const SizedBox(height: 2),
                    Text(game.developer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: GameLogType.meta, color: c.muted)),
                  ],
                ],
              ),
            ),
            if (game.averageRating > 0) ...[
              const SizedBox(width: GameLogSpace.s),
              Icon(Icons.star_rounded, size: 16, color: c.save),
              const SizedBox(width: 2),
              Text(game.averageRating.toStringAsFixed(1), style: TextStyle(fontWeight: FontWeight.w700, color: c.label, fontSize: GameLogType.meta)),
            ],
          ],
        ),
      ),
    );
  }

}

class AdvancedSearchScreen extends StatefulWidget {
  final String initialGenre;
  final String initialPlatform;
  final String initialOrdering;
  final RangeValues initialMetacriticRange;
  final RangeValues initialReleasedYearRange;

  const AdvancedSearchScreen({
    super.key,
    required this.initialGenre,
    required this.initialPlatform,
    required this.initialOrdering,
    required this.initialMetacriticRange,
    required this.initialReleasedYearRange,
  });

  @override
  State<AdvancedSearchScreen> createState() => _AdvancedSearchScreenState();
}

class _AdvancedSearchScreenState extends State<AdvancedSearchScreen> {
  late String _selectedGenre;
  late String _selectedPlatform;
  late String _selectedOrdering;
  late RangeValues _metacriticRange;
  late RangeValues _releasedYearRange;

  final List<Map<String, String>> _genreOptions = [
    {'label': 'All Genres', 'value': 'all'},
    {'label': 'Adventure', 'value': 'Adventure'},
    {'label': 'Fighting', 'value': 'Fighting'},
    {'label': 'Indie', 'value': 'Indie'},
    {'label': 'Platform', 'value': 'Platform'},
    {'label': 'Puzzle', 'value': 'Puzzle'},
    {'label': 'Racing', 'value': 'Racing'},
    {'label': 'RPG', 'value': 'Role-playing (RPG)'},
    {'label': 'Shooter', 'value': 'Shooter'},
    {'label': 'Sport', 'value': 'Sport'},
    {'label': 'Strategy', 'value': 'Strategy'},
    {'label': 'Simulator', 'value': 'Simulator'},
  ];

  final List<Map<String, String>> _platformOptions = [
    {'label': 'All Platforms', 'value': 'all'},
    {'label': 'PC', 'value': '4'},
    {'label': 'PlayStation 5', 'value': '187'},
    {'label': 'PlayStation 4', 'value': '18'},
    {'label': 'Xbox Series X/S', 'value': '186'},
    {'label': 'Xbox One', 'value': '1'},
    {'label': 'Nintendo Switch', 'value': '7'},
    {'label': 'iOS', 'value': '3'},
    {'label': 'Android', 'value': '21'},
  ];

  final List<Map<String, String>> _orderingOptions = [
    {'label': 'Best Match', 'value': '-rating'},
    {'label': 'Most Popular', 'value': '-added'},
    {'label': 'Newest First', 'value': '-released'},
    {'label': 'Highest Rated', 'value': '-metacritic'},
    {'label': 'Name A-Z', 'value': 'name'},
    {'label': 'Name Z-A', 'value': '-name'},
  ];

  @override
  void initState() {
    super.initState();
    _selectedGenre = widget.initialGenre;
    _selectedPlatform = widget.initialPlatform;
    _selectedOrdering = widget.initialOrdering;
    _metacriticRange = widget.initialMetacriticRange;
    _releasedYearRange = widget.initialReleasedYearRange;
  }

  void _clearFilters() {
    setState(() {
      _selectedGenre = 'all';
      _selectedPlatform = 'all';
      _selectedOrdering = '-rating';
      _metacriticRange = const RangeValues(0, 100);
      _releasedYearRange = RangeValues(2020, DateTime.now().year.toDouble() + 2);
    });
  }

  void _applyFilters() {
    Navigator.of(context).pop({
      'genre': _selectedGenre,
      'platform': _selectedPlatform,
      'ordering': _selectedOrdering,
      'metacriticRange': _metacriticRange,
      'releasedYearRange': _releasedYearRange,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close, color: theme.colorScheme.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Advanced Search',
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _clearFilters,
            child: Text(
              'Clear All',
              style: TextStyle(color: context.colors.label),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSection(
                    'Genre',
                    _buildGenreSelector(theme),
                    theme,
                  ),
                  const SizedBox(height: 24),
                  _buildSection(
                    'Platform',
                    _buildPlatformSelector(theme),
                    theme,
                  ),
                  const SizedBox(height: 24),
                  _buildSection(
                    'Sort By',
                    _buildOrderingSelector(theme),
                    theme,
                  ),
                  const SizedBox(height: 24),
                  _buildSection(
                    'Metacritic Score',
                    _buildMetacriticSlider(theme),
                    theme,
                  ),
                  const SizedBox(height: 24),
                  _buildSection(
                    'Release Year',
                    _buildReleaseYearSlider(theme),
                    theme,
                  ),
                ],
              ),
            ),
          ),
          _buildBottomActions(theme),
        ],
      ),
    );
  }

  Widget _buildSection(String title, Widget content, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        content,
      ],
    );
  }

  Widget _buildGenreSelector(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: _genreOptions.map((genre) {
          final isSelected = _selectedGenre == genre['value'];
          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedGenre = genre['value']!;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected ? context.colors.label.withValues(alpha: 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected ? context.colors.label : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: isSelected ? context.colors.label : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    genre['label']!,
                    style: TextStyle(
                      color: isSelected ? context.colors.label : theme.colorScheme.onSurface,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPlatformSelector(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: _platformOptions.map((platform) {
          final isSelected = _selectedPlatform == platform['value'];
          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedPlatform = platform['value']!;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected ? context.colors.label.withValues(alpha: 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected ? context.colors.label : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: isSelected ? context.colors.label : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    platform['label']!,
                    style: TextStyle(
                      color: isSelected ? context.colors.label : theme.colorScheme.onSurface,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildOrderingSelector(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: _orderingOptions.map((ordering) {
          final isSelected = _selectedOrdering == ordering['value'];
          return GestureDetector(
            onTap: () {
              setState(() {
                _selectedOrdering = ordering['value']!;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected ? context.colors.label.withValues(alpha: 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected ? context.colors.label : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: isSelected ? context.colors.label : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    ordering['label']!,
                    style: TextStyle(
                      color: isSelected ? context.colors.label : theme.colorScheme.onSurface,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildMetacriticSlider(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Min: ${_metacriticRange.start.round()}',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
              Text(
                'Max: ${_metacriticRange.end.round()}',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          RangeSlider(
            values: _metacriticRange,
            min: 0,
            max: 100,
            divisions: 20,
            activeColor: context.colors.label,
            inactiveColor: theme.colorScheme.outline.withValues(alpha: 0.3),
            labels: RangeLabels(
              _metacriticRange.start.round().toString(),
              _metacriticRange.end.round().toString(),
            ),
            onChanged: (values) {
              setState(() => _metacriticRange = values);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildReleaseYearSlider(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'From: ${_releasedYearRange.start.round()}',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
              Text(
                'To: ${_releasedYearRange.end.round()}',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          RangeSlider(
            values: _releasedYearRange,
            min: 1990,
            max: (DateTime.now().year + 2).toDouble(),
            divisions: (DateTime.now().year + 2 - 1990),
            activeColor: context.colors.label,
            inactiveColor: theme.colorScheme.outline.withValues(alpha: 0.3),
            labels: RangeLabels(
              _releasedYearRange.start.round().toString(),
              _releasedYearRange.end.round().toString(),
            ),
            onChanged: (values) {
              setState(() => _releasedYearRange = values);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outline.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: theme.colorScheme.outline),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton(
              onPressed: _applyFilters,
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: context.colors.onSave,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: const Text(
                'Apply Filters',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}