import 'comments_screen.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_rating.dart';
import '../models/game.dart';
import '../services/igdb_service.dart';
import '../services/rating_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/user_data_service.dart';
import '../services/rating_interaction_service.dart';
import 'game_detail_screen.dart';
import 'user_profile_screen.dart';

import 'package:gamelog/theme/gamelog_colors.dart';
import '../widgets/tab_title_bar.dart';
import '../widgets/cover_card.dart';
import '../widgets/star_rating_widget.dart';
import '../widgets/user_avatar.dart';
import '../theme/gamelog_type.dart';
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  List<UserRating> _recentReviews = [];
  bool _isLoading = true;
  String _loadingMessage = 'Loading reviews...';
  String _selectedFilter = 'recent';
  String _selectedGenre = 'all';
  String _selectedPlatform = 'all';
  String _selectedRating = 'all';

  final List<Map<String, String>> _filterOptions = [
    {'label': 'Recent', 'value': 'recent'},
    {'label': 'Top Rated', 'value': 'top_rated'},
    {'label': 'Popular', 'value': 'popular'},
    {'label': 'New Users', 'value': 'new_users'},
  ];

  final List<Map<String, String>> _genreOptions = [
    {'label': 'All Genres', 'value': 'all'},
    {'label': 'Action', 'value': 'action'},
    {'label': 'Adventure', 'value': 'adventure'},
    {'label': 'RPG', 'value': 'rpg'},
    {'label': 'Strategy', 'value': 'strategy'},
    {'label': 'Indie', 'value': 'indie'},
    {'label': 'Shooter', 'value': 'shooter'},
  ];

  final List<Map<String, String>> _platformOptions = [
    {'label': 'All Platforms', 'value': 'all'},
    {'label': 'PC', 'value': 'pc'},
    {'label': 'PlayStation', 'value': 'playstation'},
    {'label': 'Xbox', 'value': 'xbox'},
    {'label': 'Nintendo', 'value': 'nintendo'},
    {'label': 'Mobile', 'value': 'mobile'},
  ];

  final List<Map<String, String>> _ratingOptions = [
    {'label': 'All Ratings', 'value': 'all'},
    {'label': '5 Stars', 'value': '5'},
    {'label': '4+ Stars', 'value': '4'},
    {'label': '3+ Stars', 'value': '3'},
    {'label': '2+ Stars', 'value': '2'},
  ];

  @override
  void initState() {
    super.initState();
    _checkDatabaseStats();
    _loadRecentReviews();
  }

  Future<void> _checkDatabaseStats() async {
    try {
      final stats = await RatingService.getDatabaseStats();
      debugPrint('=== DISCOVER SCREEN DEBUG ===');
      debugPrint('Database contains ${stats['totalRatings']} total ratings');
      debugPrint('Database contains ${stats['uniqueGames']} unique games');
      
      // Also check if we can query the collection directly
      final directQuery = await FirebaseFirestore.instance
          .collection('game_ratings')
          .limit(5)
          .get();
      debugPrint('Direct query found ${directQuery.docs.length} documents');
      
      // Check if there are any documents at all
      if (directQuery.docs.isNotEmpty) {
        debugPrint('Sample rating data: ${directQuery.docs.first.data()}');
      }
      
      debugPrint('=============================');
    } catch (e) {
      debugPrint('Error checking database stats: $e');
    }
  }

  Future<void> _loadRecentReviews() async {
    setState(() {
      _isLoading = true;
      _loadingMessage = 'Loading reviews...';
    });
    
    try {
      debugPrint('=== LOADING REVIEWS DEBUG ===');
      debugPrint('Loading reviews with optimized filter: $_selectedFilter');
      
      setState(() => _loadingMessage = 'Fetching ${_selectedFilter} reviews...');
      
      List<UserRating> reviews = [];
      
      // Use optimized methods for better performance
      switch (_selectedFilter) {
        case 'recent':
          debugPrint('Calling getAllRecentRatings...');
          reviews = await RatingService.getAllRecentRatings(limit: 50);
          break;
        case 'top_rated':
          debugPrint('Calling getTopRatedReviewsOptimized...');
          reviews = await RatingService.getTopRatedReviewsOptimized(limit: 50);
          break;
        case 'popular':
          debugPrint('Calling getPopularReviewsOptimized...');
          reviews = await RatingService.getPopularReviewsOptimized(limit: 50);
          break;
        case 'new_users':
          debugPrint('Calling getAllRecentRatings for new users...');
          reviews = await RatingService.getAllRecentRatings(limit: 50);
          break;
      }
      
      debugPrint('Retrieved ${reviews.length} reviews from optimized query');
      
      if (reviews.isEmpty) {
        debugPrint('⚠️ No reviews found! This could mean:');
        debugPrint('1. No ratings exist in the database');
        debugPrint('2. All ratings belong to the current user');
        debugPrint('3. There\'s an issue with the query');
      } else {
        debugPrint('✅ Found reviews, sample: ${reviews.first.gameId} by ${reviews.first.username}');
      }
      
      setState(() => _loadingMessage = 'Filtering reviews...');
      
      // Filter out current user's ratings
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        final beforeFilter = reviews.length;
        reviews = reviews.where((rating) => rating.userId != currentUser.id).toList();
        debugPrint('After filtering current user (${currentUser.id}): ${reviews.length} ratings (was $beforeFilter)');
      } else {
        debugPrint('No current user, keeping all ${reviews.length} ratings');
      }
      
      // Apply additional filters (rating filter only for now)
      reviews = _applyAdditionalFilters(reviews);
      debugPrint('After applying additional filters: ${reviews.length} ratings');
      
      // If still no reviews, let's check what's in the database
      if (reviews.isEmpty) {
        debugPrint('🔍 No reviews after filtering. Checking database directly...');
        try {
          final directCheck = await FirebaseFirestore.instance
              .collection('game_ratings')
              .limit(10)
              .get();
          debugPrint('Direct database check found ${directCheck.docs.length} total ratings');
          
          if (directCheck.docs.isNotEmpty) {
            for (final doc in directCheck.docs) {
              final data = doc.data();
              debugPrint('Rating: ${data['gameId']} by ${data['userId']} (${data['username']}) - ${data['rating']} stars');
            }
          }
        } catch (e) {
          debugPrint('Error in direct database check: $e');
        }
      }
      
      debugPrint('=== END LOADING REVIEWS DEBUG ===');
      
      setState(() => _loadingMessage = 'Loading user profiles...');
      
      // Enrich with current user data (profile pics and updated usernames)
      reviews = await _enrichWithCurrentUserData(reviews);
      
      if (mounted) {
        setState(() {
          _recentReviews = reviews;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading reviews: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Enrich UserRating objects with current user profile data - OPTIMIZED
  Future<List<UserRating>> _enrichWithCurrentUserData(List<UserRating> reviews) async {
    if (reviews.isEmpty) return reviews;
    
    debugPrint('Enriching ${reviews.length} reviews with user data...');
    final enrichedReviews = <UserRating>[];
    
    // Process in smaller batches to avoid overwhelming the system
    const batchSize = 10;
    for (int i = 0; i < reviews.length; i += batchSize) {
      final batch = reviews.skip(i).take(batchSize).toList();
      final batchResults = await Future.wait(
        batch.map((review) => _enrichSingleReview(review)),
      );
      enrichedReviews.addAll(batchResults);
    }
    
    debugPrint('Enriched ${enrichedReviews.length} reviews with user data');
    return enrichedReviews;
  }

  Future<UserRating> _enrichSingleReview(UserRating review) async {
    try {
      final userProfile = await UserDataService.getUserProfile(review.userId);
      
      if (userProfile != null) {
        return review.copyWith(
          displayName: userProfile['displayName'] ?? userProfile['username'] ?? review.username,
          profileImage: userProfile['profileImage'],
        );
      }
    } catch (e) {
      // Keep original if error fetching profile
      debugPrint('Error enriching review ${review.id}: $e');
    }
    
    return review;
  }

  /// Apply additional filters (genre, platform, rating) to the ratings
  List<UserRating> _applyAdditionalFilters(List<UserRating> reviews) {
    List<UserRating> filteredReviews = reviews;
    
    debugPrint('Applying additional filters - Original count: ${reviews.length}');
    debugPrint('Selected rating filter: $_selectedRating');

    // Filter by rating
    if (_selectedRating != 'all') {
      final minRating = double.parse(_selectedRating);
      filteredReviews = filteredReviews.where((review) => review.rating >= minRating).toList();
      debugPrint('After rating filter (>= $minRating): ${filteredReviews.length}');
    }

    // TODO: Genre and platform filtering would require fetching game details from RAWG
    // For now, we'll implement basic filtering based on available data
    // This could be enhanced by caching game details or fetching them in batches
    
    debugPrint('Final filtered count: ${filteredReviews.length}');
    return filteredReviews;
  }

  void _clearFilters() {
    setState(() {
      _selectedGenre = 'all';
      _selectedPlatform = 'all';
      _selectedRating = 'all';
    });
    
    // Show feedback to user
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Filters cleared'),
        duration: const Duration(seconds: 2),
      ),
    );
    
    _loadRecentReviews();
  }

  void _refreshCommunityData() {
    _loadRecentReviews();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(theme),
            _buildFilterTabs(theme),
            _buildAdvancedFilters(theme),
            Expanded(
              child: _isLoading
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _loadingMessage,
                            style: TextStyle(
                              fontSize: 14,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _buildReviewsList(theme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final hasActiveFilters = _selectedGenre != 'all' || _selectedPlatform != 'all' || _selectedRating != 'all';
    return TabTitleBar(
      title: 'Discover',
      status: hasActiveFilters ? 'Filtered' : null,
      actions: [
        if (hasActiveFilters)
          TitleBarAction(icon: Icons.filter_alt_off_outlined, tooltip: 'Clear filters', onPressed: _clearFilters),
      ],
    );
  }

  Widget _buildFilterTabs(ThemeData theme) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.xs, GameLogSpace.gutter, GameLogSpace.s),
        children: _filterOptions.map((filter) => 
          _buildFilterChip(filter['label']!, filter['value']!, theme)
        ).toList(),
      ),
    );
  }

  Widget _buildAdvancedFilters(ThemeData theme) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.s),
        children: [
          _buildDropdownFilter('Rating', _selectedRating, _ratingOptions, (value) {
            setState(() => _selectedRating = value!);
            _loadRecentReviews();
          }, theme),
        ],
      ),
    );
  }

  /// A filter button: shows its name, or the chosen value when set, and opens
  /// a sheet of options.
  Widget _buildDropdownFilter(String label, String selectedValue, List<Map<String, String>> options, ValueChanged<String?> onChanged, ThemeData theme) {
    final c = context.colors;
    final active = selectedValue != 'all';
    final current = options.firstWhere((o) => o['value'] == selectedValue, orElse: () => options.first);
    return OutlinedButton(
      onPressed: () async {
        final picked = await showModalBottomSheet<String>(
          context: context,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: GameLogSpace.l),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.s),
                  child: Text(label, style: Theme.of(context).textTheme.titleLarge),
                ),
                for (final o in options)
                  ListTile(
                    title: Text(o['label']!),
                    trailing: o['value'] == selectedValue ? Icon(Icons.check, color: c.label) : null,
                    onTap: () => Navigator.of(context).pop(o['value']),
                  ),
              ],
            ),
          ),
        );
        if (picked != null && picked != selectedValue) onChanged(picked);
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        backgroundColor: active ? c.ledge : Colors.transparent,
        side: BorderSide(color: active ? c.label : c.ledge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(active ? current['label']! : label, style: const TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          Icon(Icons.expand_more, size: 18, color: c.muted),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, ThemeData theme) {
    final isSelected = _selectedFilter == value;
    return Container(
      margin: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isSelected ? context.colors.label : theme.colorScheme.onSurface.withValues(alpha: 0.6),
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        onSelected: (selected) {
          if (selected) {
            setState(() {
              _selectedFilter = value;
            });
            _loadRecentReviews();
          }
        },
        backgroundColor: theme.colorScheme.surface,
        selectedColor: context.colors.ledge,
        checkmarkColor: context.colors.label,
        side: BorderSide(color: isSelected ? context.colors.label : context.colors.ledge),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
    );
  }

  Widget _buildReviewsList(ThemeData theme) {
    if (_recentReviews.isEmpty) {
      final hasActiveFilters = _selectedGenre != 'all' || _selectedPlatform != 'all' || _selectedRating != 'all';
      
      if (hasActiveFilters) {
        return _buildEmptyState(
          'No Reviews Match Filters',
          'Try adjusting your filters to see more reviews.',
        );
      } else {
        // Different messages based on selected filter
        String title, subtitle;
        switch (_selectedFilter) {
          case 'top_rated':
            title = 'No Top Rated Games Yet';
            subtitle = 'Games need at least one rating to appear here. Rate some games to get started!';
            break;
          case 'popular':
            title = 'No Popular Games Yet';
            subtitle = 'Popular games will appear here once more users rate games.';
            break;
          case 'new_users':
            title = 'No New User Reviews';
            subtitle = 'Reviews from new users will appear here.';
            break;
          default:
            title = 'No Reviews Yet';
            subtitle = 'Be the first to discover and review games!';
        }
        
        return _buildEmptyState(title, subtitle);
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s, GameLogSpace.gutter, GameLogSpace.xxl),
      itemCount: _recentReviews.length,
      itemBuilder: (context, index) {
        final review = _recentReviews[index];
        return _buildReviewItem(review);
      },
    );
  }

  Widget _buildReviewItem(UserRating review) {
    final c = context.colors;
    final name = review.displayName?.isNotEmpty == true ? review.displayName! : review.username;
    final liked = _isRatingLiked(review);

    return FutureBuilder<Game?>(
      future: IGDBService.instance.getGameDetails(review.gameId),
      builder: (context, snapshot) {
        final game = snapshot.data;
        return Padding(
          padding: const EdgeInsets.only(bottom: GameLogSpace.m),
          child: Material(
            color: c.board,
            borderRadius: BorderRadius.circular(GameLogRadius.medium),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => GameDetailScreen(gameId: review.gameId, initialGame: game)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(GameLogSpace.m, GameLogSpace.m, GameLogSpace.m, GameLogSpace.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GameCover(url: game?.coverImage ?? '', width: 60, height: 80),
                        const SizedBox(width: GameLogSpace.m),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                game?.title ?? ' ',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GameLogType.titleStyle(c.label).copyWith(fontSize: 19),
                              ),
                              const SizedBox(height: GameLogSpace.xs),
                              Row(
                                children: [
                                  StarRatingWidget(rating: review.rating, size: 15),
                                  const SizedBox(width: 6),
                                  Text(
                                    review.rating.toStringAsFixed(1),
                                    style: TextStyle(fontWeight: FontWeight.w700, color: c.label, fontSize: GameLogType.meta),
                                  ),
                                ],
                              ),
                              const SizedBox(height: GameLogSpace.s),
                              InkWell(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => UserProfileScreen(userId: review.userId)),
                                ),
                                child: Row(
                                  children: [
                                    UserAvatar(name: name, imageUrl: review.profileImage, size: 22),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w600, color: c.label),
                                      ),
                                    ),
                                    Text('  ${_formatDate(review.updatedAt)}', style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (review.review?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: GameLogSpace.m),
                      Text(
                        review.review!.trim(),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: GameLogType.body, color: c.label.withValues(alpha: 0.88), height: 1.45),
                      ),
                    ],
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => _toggleRatingLike(review),
                          icon: Icon(liked ? Icons.favorite : Icons.favorite_border, size: 18, color: liked ? c.dropped : c.muted),
                          label: Text('${review.likeCount}', style: TextStyle(color: c.muted)),
                        ),
                        TextButton.icon(
                          onPressed: () => _openRatingComments(review),
                          icon: Icon(Icons.chat_bubble_outline, size: 18, color: c.muted),
                          label: Text('${review.commentCount}', style: TextStyle(color: c.muted)),
                        ),
                      ],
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

  Widget _buildEmptyState(String title, String subtitle) {
    final theme = Theme.of(context);
    
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.explore_off,
              size: 64,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 14,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    _refreshCommunityData();
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: context.colors.onSave,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: () {
                    _clearFilters();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Filters cleared! Showing all recent reviews.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.filter_list_off, size: 18),
                  label: const Text('Clear Filters'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.surface,
                    foregroundColor: theme.colorScheme.onSurface,
                    side: BorderSide(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays > 30) {
      return '${date.day}/${date.month}/${date.year}';
    } else if (difference.inDays > 0) {
      return '${difference.inDays} days ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours} hours ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes} minutes ago';
    } else {
      return 'Just now';
    }
  }

  bool _isRatingLiked(UserRating rating) {
    final currentUser = FirebaseAuthService().currentUser;
    return currentUser != null && rating.likedBy.contains(currentUser.uid);
  }

  Future<void> _toggleRatingLike(UserRating rating) async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null) return;

    // Optimistic update - update UI immediately
    final wasLiked = _isRatingLiked(rating);
    final ratingIndex = _recentReviews.indexWhere((r) => r.id == rating.id);
    
    if (ratingIndex != -1) {
      setState(() {
        if (wasLiked) {
          // Unlike: remove user from likedBy and decrease count
          final newLikedBy = List<String>.from(_recentReviews[ratingIndex].likedBy);
          newLikedBy.remove(currentUser.uid);
          _recentReviews[ratingIndex] = _recentReviews[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: (_recentReviews[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
          );
        } else {
          // Like: add user to likedBy and increase count
          final newLikedBy = List<String>.from(_recentReviews[ratingIndex].likedBy);
          newLikedBy.add(currentUser.uid);
          _recentReviews[ratingIndex] = _recentReviews[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: _recentReviews[ratingIndex].likeCount + 1,
          );
        }
      });
    }

    try {
      await RatingInteractionService.instance.toggleRatingLike(rating.id, currentUser.uid);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(wasLiked ? 'Rating unliked!' : 'Rating liked!'),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      // Revert optimistic update on error
      if (ratingIndex != -1) {
        setState(() {
          if (wasLiked) {
            // Revert unlike: add user back and increase count
            final newLikedBy = List<String>.from(_recentReviews[ratingIndex].likedBy);
            newLikedBy.add(currentUser.uid);
            _recentReviews[ratingIndex] = _recentReviews[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: _recentReviews[ratingIndex].likeCount + 1,
            );
          } else {
            // Revert like: remove user and decrease count
            final newLikedBy = List<String>.from(_recentReviews[ratingIndex].likedBy);
            newLikedBy.remove(currentUser.uid);
            _recentReviews[ratingIndex] = _recentReviews[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: (_recentReviews[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
            );
          }
        });
      }
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Couldn't update the like. Try again."),
          ),
        );
      }
    }
  }

  void _openRatingComments(UserRating rating) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _FullFunctionalCommentsScreen(rating: rating),
      ),
    ).then((_) {
      // Refresh only the specific rating's comment count when returning
      _refreshSingleRatingInDiscover(rating);
    });
  }

  Widget _FullFunctionalCommentsScreen({required UserRating rating}) {
    return CommentsScreen(rating: rating);
  }

  Widget _SimpleCommentsScreen({required UserRating rating}) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comments'),
        backgroundColor: Theme.of(context).colorScheme.surface,
      ),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Rating display
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        rating.displayName ?? rating.username,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: List.generate(5, (index) {
                          final starValue = index + 1;
                          final isFullStar = rating.rating >= starValue;
                          final isHalfStar = rating.rating >= starValue - 0.5 && rating.rating < starValue;
                          
                          return Icon(
                            isFullStar ? Icons.star : (isHalfStar ? Icons.star_half : Icons.star_border),
                            size: 16,
                            color: (isFullStar || isHalfStar) ? context.colors.label : Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
                          );
                        }),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        rating.rating.toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  if (rating.review != null && rating.review!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      rating.review!,
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8),
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            // Comments section
            Expanded(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.comment_outlined,
                      size: 64,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Comments Feature',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Comments are now fully functional!\nUsers can like, comment, and interact with reviews.',
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Back to Reviews'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshSingleRatingInDiscover(UserRating rating) async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser == null) return;
      
      // Get updated rating data with interactions
      final data = await RatingInteractionService.instance.getRatingWithInteractions(rating.id, currentUser.uid);
      final updatedRating = data['rating'] as UserRating?;
      
      if (updatedRating != null) {
        final ratingIndex = _recentReviews.indexWhere((r) => r.id == rating.id);
        if (ratingIndex != -1) {
          setState(() {
            _recentReviews[ratingIndex] = updatedRating;
          });
        }
      }
    } catch (e) {
      debugPrint('Error refreshing single rating in discover: $e');
    }
  }
}
