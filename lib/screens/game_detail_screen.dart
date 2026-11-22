import 'user_profile_screen.dart';
import '../widgets/review_card.dart';
import 'game_detail/game_sections.dart';
import 'dart:ui' as ui;
import '../theme/gamelog_type.dart';
import '../widgets/cover_card.dart';
import '../widgets/rating_input.dart';
import '../widgets/star_rating_widget.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/game.dart';
import '../models/user_rating.dart';
import '../services/igdb_service.dart';
import '../services/rating_service.dart';
import '../services/library_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/recommendation_service.dart';
import '../services/user_data_service.dart';
import '../services/follow_service.dart';
import '../services/friends_service.dart';
import '../services/event_bus.dart';
import '../services/rating_interaction_service.dart';
import 'game_ratings_screen.dart';
import 'comments_screen.dart';
import 'package:gamelog/theme/gamelog_colors.dart';
// Forum functionality disabled - keeping import commented
// import 'create_forum_post_screen.dart';

class GameDetailScreen extends StatefulWidget {
  final String gameId;
  final Game? initialGame;

  const GameDetailScreen({
    super.key,
    required this.gameId,
    this.initialGame,
  });

  @override
  State<GameDetailScreen> createState() => _GameDetailScreenState();
}

class _GameDetailScreenState extends State<GameDetailScreen> {
  Game? _game;
  bool _isLoading = true;
  bool _isLoadingSimilarGames = false;
  List<Game> _similarGames = [];
  
  // Rating data
  UserRating? _userRating;
  List<UserRating> _gameRatings = [];
  List<UserRating> _friendRatings = [];
  Map<String, Map<String, dynamic>> _ratingUserProfiles = {};
  double _averageRating = 0.0;
  int _totalRatings = 0;
  bool _isLoadingUserRating = true;
  
  // Library status
  String? _currentLibraryStatus;
  
  // Favorite status
  
  // Rating form
  double _selectedRating = 0.0;
  final TextEditingController _reviewController = TextEditingController();
  bool _isSubmittingRating = false;
  bool _isDescriptionExpanded = false;
  final GlobalKey _ratingSectionKey = GlobalKey();
  
  // Event subscriptions
  StreamSubscription<LibraryStatusChangedEvent>? _libraryUpdateSubscription;
  Timer? _ratingUpdateTimer;

  @override
  void initState() {
    super.initState();
    _game = widget.initialGame;
    _loadGameData();
    _setupEventListeners();
  }

  @override
  void dispose() {
    _reviewController.dispose();
    _libraryUpdateSubscription?.cancel();
    _ratingUpdateTimer?.cancel();
    super.dispose();
  }

  void _setupEventListeners() {
    // The library button saves status changes itself; keep a copy here only
    // so rating knows whether to ask where the game goes. No rebuild needed.
    _libraryUpdateSubscription = EventBus().on<LibraryStatusChangedEvent>().listen((event) {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null && event.userId == currentUser.uid && event.gameId == widget.gameId) {
        _currentLibraryStatus = event.status;
      }
    });
  }

  Future<void> _loadGameData() async {
    // Only the very first load, without a game to show yet, blocks the page.
    if (_game == null) setState(() => _isLoading = true);

    try {
      _game ??= await IGDBService.instance.getGameDetails(widget.gameId);
    } catch (e) {
      debugPrint('Error loading game: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }

    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser != null) {
      // Each of these updates only its own part of the page.
      _loadUserRating();
      _loadCommunityRatings();
      LibraryService.instance.getGameFromLibrary(currentUser.uid, widget.gameId).then((entry) {
        _currentLibraryStatus = normalizeStatus(entry?['status'] as String?);
      });
    }
    _loadSimilarGames();
  }

  Future<void> _loadUserRating() async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null) return;

    try {
      // Direct query for this specific game rating - much more efficient
      final ratingDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .collection('ratings')
          .doc(widget.gameId)
          .get();
      
      Map<String, dynamic>? userRating;
      if (ratingDoc.exists) {
        userRating = ratingDoc.data();
        userRating?['id'] = ratingDoc.id;
      }
      
      // Fallback: check legacy user_ratings collection
      if (userRating == null) {
        final legacyRatingDoc = await FirebaseFirestore.instance
            .collection('user_ratings')
            .doc('${currentUser.uid}_${widget.gameId}')
            .get();
        
        if (legacyRatingDoc.exists) {
          userRating = legacyRatingDoc.data();
          userRating?['id'] = legacyRatingDoc.id;
        }
      }
      
      debugPrint('🔍 User rating for game ${widget.gameId}: $userRating');
      
      if (mounted) {
        setState(() {
          // Convert user rating data to UserRating object if it exists
          if (userRating != null && userRating.isNotEmpty) {
            _userRating = UserRating(
              id: userRating['id'] ?? '${currentUser.uid}_${widget.gameId}',
              gameId: userRating['gameId'] ?? widget.gameId,
              userId: userRating['userId'] ?? currentUser.uid,
              username: userRating['username'] ?? currentUser.email?.split('@')[0] ?? 'user',
              rating: (userRating['rating'] ?? 0.0).toDouble(),
              review: userRating['review'],
              createdAt: userRating['createdAt'] != null 
                  ? (userRating['createdAt'] is Timestamp 
                      ? (userRating['createdAt'] as Timestamp).toDate()
                      : DateTime.fromMillisecondsSinceEpoch(userRating['createdAt']))
                  : DateTime.now(),
              updatedAt: userRating['updatedAt'] != null 
                  ? (userRating['updatedAt'] is Timestamp 
                      ? (userRating['updatedAt'] as Timestamp).toDate()
                      : DateTime.fromMillisecondsSinceEpoch(userRating['updatedAt']))
                  : DateTime.now(),
            );
            
            _selectedRating = _userRating!.rating;
            _reviewController.text = _userRating!.review ?? '';
          } else {
            _userRating = null;
          }
          _isLoadingUserRating = false;
          // Recalculate total ratings to include current user's rating
          _updateTotalRatingsCount();
        });
      }
    } catch (e) {
      debugPrint('Error loading user rating: $e');
      if (mounted) {
        setState(() {
          _isLoadingUserRating = false;
          // Recalculate total ratings count
          _updateTotalRatingsCount();
        });
      }
    }
  }

  void _updateTotalRatingsCount() {
    // Calculate total ratings including current user's rating
    final communityRatingsCount = _gameRatings.length;
    final userRatingCount = _userRating != null ? 1 : 0;
    
    // Total is community + user rating
    _totalRatings = communityRatingsCount + userRatingCount;
    
    // Also update average rating to include current user's rating
    _updateAverageRating();
  }

  void _updateAverageRating() {
    if (_gameRatings.isEmpty && _userRating == null) {
      _averageRating = 0.0;
      return;
    }
    
    double totalRatingSum = 0.0;
    int totalCount = 0;
    
    // Add community ratings
    for (final rating in _gameRatings) {
      totalRatingSum += rating.rating;
      totalCount++;
    }
    
    // Add current user's rating
    if (_userRating != null) {
      totalRatingSum += _userRating!.rating;
      totalCount++;
    }
    
    _averageRating = totalCount > 0 ? totalRatingSum / totalCount : 0.0;
  }

  Future<void> _loadCommunityRatings() async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null) return;

    try {
      // Get ALL ratings for this game from both old and new structures
      final oldGameRatings = await RatingService.instance.getGameRatings(widget.gameId);
      final newGameRatings = await _getAllRatingsForGame(widget.gameId);
      
      // Combine and deduplicate ratings
      final Map<String, UserRating> allRatingsMap = {};
      
      // Add old ratings
      for (final rating in oldGameRatings) {
        allRatingsMap[rating.userId] = rating;
      }
      
      // Add new ratings (will override old ones if same user)
      for (final rating in newGameRatings) {
        allRatingsMap[rating.userId] = rating;
      }
      
      final gameRatings = allRatingsMap.values.toList();
      gameRatings.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      
      // Load interaction data for each rating (likes and comments)
      final enrichedRatings = <UserRating>[];
      for (final rating in gameRatings) {
        try {
          final interactionData = await RatingInteractionService.instance
              .getRatingWithInteractions(rating.id, currentUser.uid);
          final enrichedRating = interactionData['rating'] as UserRating? ?? rating;
          enrichedRatings.add(enrichedRating);
        } catch (e) {
          debugPrint('Error loading interactions for rating ${rating.id}: $e');
          // Fallback to original rating if interaction loading fails
          enrichedRatings.add(rating);
        }
      }
      
      // Load friend ratings for this game
      final friendRatings = await _getFriendRatingsForGame(widget.gameId);
      
      // Enrich friend ratings with interaction data
      final enrichedFriendRatings = <UserRating>[];
      for (final rating in friendRatings) {
        try {
          final interactionData = await RatingInteractionService.instance
              .getRatingWithInteractions(rating.id, currentUser.uid);
          final enrichedRating = interactionData['rating'] as UserRating? ?? rating;
          enrichedFriendRatings.add(enrichedRating);
        } catch (e) {
          debugPrint('Error loading interactions for friend rating ${rating.id}: $e');
          // Fallback to original rating if interaction loading fails
          enrichedFriendRatings.add(rating);
        }
      }
      
      // Load user profiles for ALL ratings and enrich the rating objects
      final Map<String, Map<String, dynamic>> profiles = {};
      final List<UserRating> finalEnrichedRatings = [];
      final List<UserRating> finalEnrichedFriendRatings = [];
      
      // Process community ratings (exclude current user's own review)
      for (final rating in enrichedRatings) {
        // Skip current user's own review in community section
        if (rating.userId == currentUser.uid) continue;
        
        Map<String, dynamic>? profile;
        if (!profiles.containsKey(rating.userId)) {
          profile = await UserDataService.getUserProfile(rating.userId);
          if (profile != null) {
            profiles[rating.userId] = profile;
          }
        } else {
          profile = profiles[rating.userId];
        }
        
        // Create final enriched rating with both interaction data and user profile data
        final finalRating = rating.copyWith(
          displayName: profile?['displayName'] ?? profile?['username'] ?? rating.displayName,
          username: profile?['username'] ?? rating.username,
          profileImage: profile?['profileImage'] ?? rating.profileImage,
        );
        finalEnrichedRatings.add(finalRating);
      }
      
      // Process friend ratings
      for (final rating in enrichedFriendRatings) {
        Map<String, dynamic>? profile;
        if (!profiles.containsKey(rating.userId)) {
          profile = await UserDataService.getUserProfile(rating.userId);
          if (profile != null) {
            profiles[rating.userId] = profile;
          }
        } else {
          profile = profiles[rating.userId];
        }
        
        // Create final enriched friend rating with both interaction data and user profile data
        final finalRating = rating.copyWith(
          displayName: profile?['displayName'] ?? profile?['username'] ?? rating.displayName,
          username: profile?['username'] ?? rating.username,
          profileImage: profile?['profileImage'] ?? rating.profileImage,
        );
        finalEnrichedFriendRatings.add(finalRating);
      }
      
      if (mounted) {
        setState(() {
          _gameRatings = finalEnrichedRatings;
          _friendRatings = finalEnrichedFriendRatings;
          _ratingUserProfiles = profiles;
          // Update total ratings count and average rating properly
          _updateTotalRatingsCount();
        });
        
        // Load library stats for this game in background (non-blocking)
      }
    } catch (e) {
      debugPrint('Error loading community ratings: $e');
    }
  }

  Future<List<UserRating>> _getAllRatingsForGame(String gameId) async {
    try {
      // Get all users who have rated this game from the new structure
      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .get();
      
      final List<UserRating> ratings = [];
      
      for (final userDoc in usersSnapshot.docs) {
        final ratingsSnapshot = await userDoc.reference
            .collection('ratings')
            .where('gameId', isEqualTo: gameId)
            .get();
        
        for (final ratingDoc in ratingsSnapshot.docs) {
          final data = ratingDoc.data();
          final rating = UserRating(
            id: data['id'] ?? '${userDoc.id}_$gameId',
            gameId: data['gameId'] ?? gameId,
            userId: data['userId'] ?? userDoc.id,
            username: data['username'] ?? 'user',
            rating: (data['rating'] ?? 0.0).toDouble(),
            review: data['review'],
            createdAt: data['createdAt'] != null 
                ? (data['createdAt'] is Timestamp 
                    ? (data['createdAt'] as Timestamp).toDate()
                    : DateTime.fromMillisecondsSinceEpoch(data['createdAt']))
                : DateTime.now(),
            updatedAt: data['updatedAt'] != null 
                ? (data['updatedAt'] is Timestamp 
                    ? (data['updatedAt'] as Timestamp).toDate()
                    : DateTime.fromMillisecondsSinceEpoch(data['updatedAt']))
                : DateTime.now(),
            likeCount: data['likeCount'] ?? 0,
            likedBy: List<String>.from(data['likedBy'] ?? []),
            commentCount: data['commentCount'] ?? 0,
          );
          ratings.add(rating);
        }
      }
      
      return ratings;
    } catch (e) {
      debugPrint('Error getting all ratings for game: $e');
      return [];
    }
  }

  Future<List<UserRating>> _getFriendRatingsForGame(String gameId) async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser == null) return [];

      // Get user's friends
      final friends = await FriendsService.instance.getFriends(currentUser.uid);
      final friendIds = friends.map((friend) => friend['id'] as String).toList();
      
      if (friendIds.isEmpty) return [];

      final List<UserRating> friendRatings = [];
      
      // Get ratings from friends for this game
      for (final friendId in friendIds) {
        try {
          final friendRatingSnapshot = await FirebaseFirestore.instance
              .collection('users')
              .doc(friendId)
              .collection('ratings')
              .where('gameId', isEqualTo: gameId)
              .get();
          
          for (final ratingDoc in friendRatingSnapshot.docs) {
            final data = ratingDoc.data();
            final rating = UserRating(
              id: data['id'] ?? '${friendId}_$gameId',
              gameId: data['gameId'] ?? gameId,
              userId: data['userId'] ?? friendId,
              username: data['username'] ?? 'user',
              rating: (data['rating'] ?? 0.0).toDouble(),
              review: data['review'],
              createdAt: data['createdAt'] != null 
                  ? (data['createdAt'] is Timestamp 
                      ? (data['createdAt'] as Timestamp).toDate()
                      : DateTime.fromMillisecondsSinceEpoch(data['createdAt']))
                  : DateTime.now(),
              updatedAt: data['updatedAt'] != null 
                  ? (data['updatedAt'] is Timestamp 
                      ? (data['updatedAt'] as Timestamp).toDate()
                      : DateTime.fromMillisecondsSinceEpoch(data['updatedAt']))
                  : DateTime.now(),
              likeCount: data['likeCount'] ?? 0,
              likedBy: List<String>.from(data['likedBy'] ?? []),
              commentCount: data['commentCount'] ?? 0,
            );
            friendRatings.add(rating);
          }
        } catch (e) {
          debugPrint('Error getting rating for friend $friendId: $e');
        }
      }
      
      // Sort by most recent
      friendRatings.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      
      return friendRatings;
    } catch (e) {
      debugPrint('Error getting friend ratings for game: $e');
      return [];
    }
  }

  Future<void> _loadSimilarGames() async {
    if (!mounted) return;
    
    setState(() => _isLoadingSimilarGames = true);

    try {
      final similarGames = await RecommendationService.instance.getSimilarGames(
        widget.gameId,
      );
      
      if (mounted) {
        setState(() {
          _similarGames = similarGames;
          _isLoadingSimilarGames = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingSimilarGames = false);
      }
    }
  }

  Future<void> _submitRating() async {
    if (_selectedRating == 0.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a rating')),
      );
      return;
    }

    // Ask where the game goes only if it isn't on the shelf yet (or is
    // still in Backlog); otherwise keep its current status.
    String? selectedStatus = _currentLibraryStatus;
    if (selectedStatus == null || selectedStatus == 'backlog') {
      selectedStatus = await _showStatusSelectionDialog();
      if (selectedStatus == null) return; // User cancelled
    }

    setState(() => _isSubmittingRating = true);

    try {
      final currentUser = FirebaseAuthService().currentUser;
      debugPrint('🔍 Current user: ${currentUser?.id} (${currentUser?.email})');
      debugPrint('🎮 Game ID: ${widget.gameId}');
      debugPrint('⭐ Rating: $_selectedRating');
      debugPrint('📊 Status: $selectedStatus');
      
      if (currentUser != null && _game != null) {
        debugPrint('📝 Submitting rating to UserDataService...');
        
        // Use the comprehensive UserDataService method for rating submission
        await UserDataService.submitUserRating(
          userId: currentUser.uid,
          gameId: widget.gameId,
          gameTitle: _game!.title,
          rating: _selectedRating,
          review: _reviewController.text.trim().isEmpty ? null : _reviewController.text.trim(),
        );
        
        debugPrint('✅ UserDataService rating submitted successfully');

        // Also submit to the old rating service for backward compatibility
        debugPrint('📝 Submitting rating to RatingService...');
        await RatingService.instance.submitRating(
          gameId: widget.gameId,
          userId: currentUser.uid,
          username: currentUser.email != null ? currentUser.email!.split('@')[0] : 'user',
          rating: _selectedRating,
          review: _reviewController.text.trim().isEmpty ? null : _reviewController.text.trim(),
          gameTitle: _game!.title,
        );
        
        debugPrint('✅ RatingService rating submitted successfully');

        // Add to library with selected status
        debugPrint('📚 Adding to library with status: $selectedStatus');
        await _addToLibrary(selectedStatus);

        // Clear rating cache to ensure fresh data
        RatingService.clearAllCache();

        // Instead of reloading all game data, just update the specific rating data
        await _updateRatingDataOnly();

        // Update the game object with new community rating
        if (_game != null && _totalRatings > 0) {
          _game = Game(
            id: _game!.id,
            title: _game!.title,
            developer: _game!.developer,
            publisher: _game!.publisher,
            releaseDate: _game!.releaseDate,
            platforms: _game!.platforms,
            genres: _game!.genres,
            coverImage: _game!.coverImage,
            description: _game!.description,
            averageRating: _averageRating, // Use the updated community rating
            totalReviews: _totalRatings, // Use the updated total count
            releasedAt: _game!.releasedAt,
          );
        }

        // Trigger library refresh event for stats tracking
        EventBus().fire(RatingSubmittedEvent(
          userId: currentUser.uid,
          gameId: widget.gameId,
          rating: _selectedRating,
        ));

        // Notify followers about the rating
        await FollowService.notifyFollowersOfRating(
          userId: currentUser.uid,
          gameId: widget.gameId,
          gameTitle: _game!.title,
          rating: _selectedRating,
          review: _reviewController.text.trim().isEmpty ? null : _reviewController.text.trim(),
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_userRating != null ? 'Rating updated' : 'Rating saved'),
            ),
          );
        }
      } else {
        debugPrint('❌ Current user is null or game is null');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Please log in to rate games'),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('❌ Error submitting rating: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Couldn't save your rating. Check your connection and try again."),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmittingRating = false);
      }
    }
  }

  Future<String?> _showStatusSelectionDialog() async {
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.colors.board,
        title: Text(
          'How would you categorize this game?',
          style: TextStyle(color: context.colors.label, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Since you\'re rating this game, where should it go in your library?',
              style: TextStyle(color: context.colors.muted, fontSize: 14),
            ),
            const SizedBox(height: 16),
            _buildStatusOption(
              'Completed',
              'You finished this game',
              Icons.check_circle,
              context.colors.finished,
              'completed',
            ),
            const SizedBox(height: 8),
            _buildStatusOption(
              'Dropped',
              'You stopped playing this game',
              Icons.cancel,
              context.colors.error,
              'dropped',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel', style: TextStyle(color: context.colors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusOption(String title, String description, IconData icon, Color color, String status) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => Navigator.of(context).pop(status),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.colors.ledge,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: 16,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.colors.label,
                      ),
                    ),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteRating() async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        // Delete from both the new structure (user's ratings subcollection) and old structure
        await FirebaseFirestore.instance
            .collection('users')
            .doc(currentUser.uid)
            .collection('ratings')
            .doc(widget.gameId)
            .delete();
        
        // Also delete from the old rating service structure for backward compatibility
        await RatingService.deleteRating(widget.gameId, currentUser.uid);
        
        // Reset the UI state
        setState(() {
          _userRating = null;
          _selectedRating = 0.0;
          _reviewController.clear();
        });

        // Refresh only the rating parts of the page.
        EventBus().fire(RatingDeletedEvent(gameId: widget.gameId, userId: currentUser.uid));
        RatingService.clearAllCache();
        _loadCommunityRatings();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Rating deleted successfully!'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Couldn't delete rating. Try again."),
          ),
        );
      }
    }
  }

  Future<void> _updateRatingDataOnly() async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        // Load user's rating first for immediate update
        await _loadUserRating();
        
        // Load community ratings in background
        await _loadCommunityRatings();
      }
    } catch (e) {
      debugPrint('Error updating rating data: $e');
    }
  }

  Future<void> _addToLibrary(String status) async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null || _game == null) return;
    try {
      // Status only: keeps any rating, review and the date first added.
      await LibraryService.instance.setLibraryStatus(userId: currentUser.uid, game: _game!, status: status);
      _currentLibraryStatus = status;
      EventBus().fire(LibraryStatusChangedEvent(userId: currentUser.uid, gameId: widget.gameId, status: status));
      EventBus().fire(LibraryUpdatedEvent(userId: currentUser.uid));
    } catch (e) {
      debugPrint('Error updating library status: $e');
    }
  }

  void _showCompletionRatingDialog() {
    showDialog(
      context: context,
      barrierDismissible: false, // User must make a choice
      builder: (context) => AlertDialog(
        backgroundColor: context.colors.board,
        title: Row(
          children: [
            Icon(Icons.check_circle, color: context.colors.finished, size: 24),
            const SizedBox(width: 8),
            Text(
              'Game Completed!',
              style: TextStyle(color: context.colors.label, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Congratulations on completing ${_game?.title ?? 'this game'}!',
              style: TextStyle(color: context.colors.label, fontSize: 14),
            ),
            const SizedBox(height: 16),
            Text(
              'Would you like to rate and review this game?',
              style: TextStyle(color: context.colors.muted, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: Text(
              'Maybe Later',
              style: TextStyle(color: context.colors.muted),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              // Scroll to the rating section
              _scrollToRatingSection();
            },
            icon: const Icon(Icons.star, size: 16),
            label: const Text('Rate Game'),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.save,
              foregroundColor: context.colors.onSave,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _scrollToRatingSection() {
    final ctx = _ratingSectionKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 0.1);
    }
  }


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    if (_isLoading) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: theme.colorScheme.surface,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
          ),
        ),
      );
    }

    if (_game == null) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: theme.colorScheme.surface,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: Text(
            'Game not found',
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontSize: 18,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: CustomScrollView(
        slivers: [
          _buildSliverAppBar(),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s, GameLogSpace.gutter, GameLogSpace.xxl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildGameHeader(),
                  const SizedBox(height: GameLogSpace.xl),
                  _buildGameInfo(),
                  const SizedBox(height: GameLogSpace.xl),
                  _buildRatingSection(),
                  const SizedBox(height: GameLogSpace.xl),
                  _buildCommunityRatingsSection(),
                  const SizedBox(height: GameLogSpace.xl),
                  _buildSimilarGamesSection(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Top of the game page: backdrop, title, library button, stats, about, rating.
  // ---------------------------------------------------------------------------

  Widget _buildSliverAppBar() {
    final c = context.colors;
    final game = _game!;
    final topInset = MediaQuery.of(context).padding.top;
    const expanded = 300.0;

    Widget roundButton({required IconData icon, required String tooltip, required VoidCallback? onPressed, Color? color}) {
      return Padding(
        padding: const EdgeInsets.all(6),
        child: IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          style: IconButton.styleFrom(backgroundColor: c.board.withValues(alpha: 0.85)),
          icon: Icon(icon, color: color ?? c.label, size: 22),
        ),
      );
    }

    return SliverAppBar(
      expandedHeight: expanded,
      pinned: true,
      backgroundColor: c.shelf,
      automaticallyImplyLeading: false,
      leading: roundButton(
        icon: Icons.arrow_back,
        tooltip: 'Back',
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      actions: [
        FavoriteButton(game: game),
      ],
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          final collapsed = box.maxHeight <= kToolbarHeight + topInset + 8;
          return FlexibleSpaceBar(
            titlePadding: const EdgeInsetsDirectional.only(start: 64, end: 64, bottom: 16),
            title: AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              opacity: collapsed ? 1 : 0,
              child: Text(
                game.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GameLogType.titleStyle(c.label).copyWith(fontSize: 18),
              ),
            ),
            background: Stack(
              fit: StackFit.expand,
              children: [
                // Blurred cover fills the backdrop; the sharp cover sits on top.
                if (game.coverImage.isNotEmpty)
                  ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: CachedNetworkImage(imageUrl: sizedCoverUrl(game.coverImage, 90, 1), fit: BoxFit.cover),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [c.shelf.withValues(alpha: 0.35), c.shelf.withValues(alpha: 0.75), c.shelf],
                      stops: const [0, 0.6, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: GameLogSpace.gutter,
                  right: GameLogSpace.gutter,
                  bottom: GameLogSpace.l,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(GameLogRadius.small),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 18, offset: const Offset(0, 8))],
                        ),
                        child: GameCover(url: game.coverImage, width: 112, height: 150),
                      ),
                      const SizedBox(width: GameLogSpace.l),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              game.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: GameLogType.displayStyle(c.label).copyWith(fontSize: 30, height: 1.0),
                            ),
                            const SizedBox(height: GameLogSpace.s),
                            Text(
                              [
                                if (game.releaseDate.isNotEmpty) game.releaseDate,
                                if (game.developer.isNotEmpty && game.developer != 'Unknown Developer') game.developer,
                              ].join(', '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.label.withValues(alpha: 0.8), fontSize: GameLogType.meta),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildGameHeader() {
    final c = context.colors;
    final game = _game!;
    final platforms = game.platforms;
    final shown = platforms.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (game.genres.isNotEmpty || platforms.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final g in game.genres.take(3)) _buildPlatformChip(shortGenre(g), strong: true),
              for (final p in shown) _buildPlatformChip(p),
              if (platforms.length > shown.length) _buildPlatformChip('+${platforms.length - shown.length} more'),
            ],
          ),
        const SizedBox(height: GameLogSpace.l),
        LibraryStatusButton(game: game),
      ],
    );
  }

  Widget _buildPlatformChip(String label, {bool strong = false}) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: strong ? c.ledge : c.board,
        borderRadius: BorderRadius.circular(GameLogRadius.medium),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: GameLogType.label + 1,
          color: strong ? c.label : c.muted,
          fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
    );
  }

  void _showAllRatings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => GameRatingsScreen(
          gameId: widget.gameId,
          gameName: _game?.title ?? 'Game',
        ),
      ),
    );
  }

  Widget _buildGameInfo() {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final description = (_game?.description.isNotEmpty ?? false) ? _game!.description : 'No description yet.';
    final isLong = description.length > 220;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GameStatsStrip(game: _game!),
        const SizedBox(height: GameLogSpace.xl),
        Semantics(header: true, child: Text('About', style: text.titleLarge)),
        const SizedBox(height: GameLogSpace.s),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: Text(
            description,
            maxLines: _isDescriptionExpanded || !isLong ? null : 5,
            overflow: _isDescriptionExpanded || !isLong ? null : TextOverflow.ellipsis,
            style: TextStyle(fontSize: GameLogType.body, color: c.label.withValues(alpha: 0.85), height: 1.5),
          ),
        ),
        if (isLong)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
            onPressed: () => setState(() => _isDescriptionExpanded = !_isDescriptionExpanded),
            child: Text(_isDescriptionExpanded ? 'Show less' : 'Read more'),
          ),
      ],
    );
  }

  /// Your rating: the big half-star control when you haven't rated, or your
  /// rating and review with Edit and Remove when you have.
  Widget _buildRatingSection() {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final rated = _userRating;

    Widget body;
    if (_isLoadingUserRating) {
      body = const Padding(
        padding: EdgeInsets.all(GameLogSpace.xl),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (rated != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                rated.rating == rated.rating.roundToDouble() ? rated.rating.toStringAsFixed(1) : '${rated.rating}',
                style: GameLogType.displayStyle(c.label).copyWith(fontSize: 44),
              ),
              const SizedBox(width: GameLogSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StarRatingWidget(rating: rated.rating, size: 20),
                    const SizedBox(height: 2),
                    Text(ratingWord(rated.rating), style: TextStyle(color: c.muted, fontSize: GameLogType.meta)),
                  ],
                ),
              ),
            ],
          ),
          if (rated.review?.trim().isNotEmpty == true) ...[
            const SizedBox(height: GameLogSpace.m),
            Text(
              rated.review!.trim(),
              style: TextStyle(fontSize: GameLogType.body, color: c.label.withValues(alpha: 0.9), height: 1.45, fontStyle: FontStyle.italic),
            ),
          ],
          const SizedBox(height: GameLogSpace.s),
          Text('Rated ${_formatDate(rated.updatedAt)}', style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted)),
          const SizedBox(height: GameLogSpace.m),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _selectedRating = rated.rating;
                      _reviewController.text = rated.review ?? '';
                    });
                    _showEditRatingDialog();
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit rating'),
                ),
              ),
              const SizedBox(width: GameLogSpace.s),
              TextButton(
                onPressed: _confirmDeleteRating,
                style: TextButton.styleFrom(foregroundColor: c.error),
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RatingInput(
            value: _selectedRating,
            onChanged: (v) => setState(() => _selectedRating = v),
          ),
          const SizedBox(height: GameLogSpace.l),
          TextField(
            controller: _reviewController,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Review (optional)',
              hintText: 'What stuck with you?',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: GameLogSpace.m),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _isSubmittingRating || _selectedRating == 0 ? null : _submitRating,
              child: _isSubmittingRating
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: c.onSave))
                  : Text(_selectedRating == 0 ? 'Pick a rating to save' : 'Save rating'),
            ),
          ),
        ],
      );
    }

    return Container(
      key: _ratingSectionKey,
      padding: const EdgeInsets.all(GameLogSpace.l),
      decoration: BoxDecoration(
        color: c.board,
        borderRadius: BorderRadius.circular(GameLogRadius.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(rated != null ? 'Your rating' : 'Rate this game', style: text.titleLarge),
          ),
          const SizedBox(height: GameLogSpace.l),
          body,
        ],
      ),
    );
  }

  Future<void> _confirmDeleteRating() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove your rating?'),
        content: const Text('Your rating and review for this game will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: context.colors.error),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) await _deleteRating();
  }

  String _formatDate(DateTime date) {
    final difference = DateTime.now().difference(date);
    if (difference.inDays > 30) return 'on ${shortDate(date)}';
    if (difference.inDays > 0) return '${difference.inDays} day${difference.inDays == 1 ? '' : 's'} ago';
    if (difference.inHours > 0) return '${difference.inHours} hour${difference.inHours == 1 ? '' : 's'} ago';
    return 'just now';
  }

  /// Edit an existing rating in a bottom sheet with the same control.
  Future<void> _showEditRatingDialog() async {
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            GameLogSpace.gutter,
            0,
            GameLogSpace.gutter,
            GameLogSpace.l + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Edit your rating', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: GameLogSpace.l),
                RatingInput(
                  value: _selectedRating,
                  onChanged: (v) {
                    setSheet(() {});
                    setState(() => _selectedRating = v);
                  },
                ),
                const SizedBox(height: GameLogSpace.l),
                TextField(
                  controller: _reviewController,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Review (optional)', alignLabelWithHint: true),
                ),
                const SizedBox(height: GameLogSpace.l),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('Save changes'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (save == true) await _submitRating();
  }

  /// Reviews: one list, friends first, each review shown once.
  Widget _buildCommunityRatingsSection() {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final currentUser = FirebaseAuthService().currentUser;
    final friendIds = _friendRatings.map((r) => r.userId).toSet();

    // Community list holds every review (and is the one likes update);
    // friends' reviews go first. Your own review is shown above, not here.
    final reviews = [..._gameRatings]
      ..removeWhere((r) => r.userId == currentUser?.uid)
      ..sort((x, y) {
        final fx = friendIds.contains(x.userId) ? 0 : 1;
        final fy = friendIds.contains(y.userId) ? 0 : 1;
        if (fx != fy) return fx - fy;
        return y.updatedAt.compareTo(x.updatedAt);
      });
    const shown = 5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: Semantics(header: true, child: Text('Reviews', style: text.titleLarge))),
            if (reviews.length > shown)
              TextButton(onPressed: _showAllRatings, child: Text('See all ${reviews.length}')),
          ],
        ),
        const SizedBox(height: GameLogSpace.m),
        if (reviews.isEmpty)
          Container(
            padding: const EdgeInsets.all(GameLogSpace.l),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(GameLogRadius.medium),
              border: Border.all(color: c.ledge),
            ),
            child: Text(
              _userRating == null
                  ? 'No reviews yet. Rate it above to write the first one.'
                  : 'No one else has reviewed this game yet.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: GameLogType.body, color: c.muted),
            ),
          )
        else
          for (final r in reviews.take(shown)) ...[
            ReviewCard(
              rating: r,
              isFriend: friendIds.contains(r.userId),
              liked: currentUser != null && r.likedBy.contains(currentUser.uid),
              displayName: _ratingUserProfiles[r.userId]?['displayName'] ?? _ratingUserProfiles[r.userId]?['username'],
              avatarUrl: _ratingUserProfiles[r.userId]?['profileImage'],
              onLike: currentUser == null ? null : () => _toggleRatingLike(r),
              onComments: currentUser == null ? null : () => _openRatingComments(r),
              onOpenProfile: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => UserProfileScreen(userId: r.userId)),
              ),
            ),
            const SizedBox(height: GameLogSpace.s),
          ],
        if (reviews.length > shown)
          OutlinedButton(onPressed: _showAllRatings, child: Text('See all ${reviews.length} reviews')),
      ],
    );
  }

  Future<void> _toggleRatingLike(UserRating rating) async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null) return;

    // Optimistic update - update UI immediately
    final wasLiked = rating.likedBy.contains(currentUser.uid);
    final ratingIndex = _gameRatings.indexWhere((r) => r.id == rating.id);
    
    if (ratingIndex != -1) {
      setState(() {
        if (wasLiked) {
          // Unlike: remove user from likedBy and decrease count
          final newLikedBy = List<String>.from(_gameRatings[ratingIndex].likedBy);
          newLikedBy.remove(currentUser.uid);
          _gameRatings[ratingIndex] = _gameRatings[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: (_gameRatings[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
          );
        } else {
          // Like: add user to likedBy and increase count
          final newLikedBy = List<String>.from(_gameRatings[ratingIndex].likedBy);
          newLikedBy.add(currentUser.uid);
          _gameRatings[ratingIndex] = _gameRatings[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: _gameRatings[ratingIndex].likeCount + 1,
          );
        }
      });
    }

    try {
      await RatingInteractionService.instance.toggleRatingLike(rating.id, currentUser.uid);
      
      // Refresh all rating data to get real-time updates
      // The like is already shown; no need to refetch every rating.
      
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
            final newLikedBy = List<String>.from(_gameRatings[ratingIndex].likedBy);
            newLikedBy.add(currentUser.uid);
            _gameRatings[ratingIndex] = _gameRatings[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: _gameRatings[ratingIndex].likeCount + 1,
            );
          } else {
            // Revert like: remove user and decrease count
            final newLikedBy = List<String>.from(_gameRatings[ratingIndex].likedBy);
            newLikedBy.remove(currentUser.uid);
            _gameRatings[ratingIndex] = _gameRatings[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: (_gameRatings[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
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
      // Refresh the entire rating data when returning from comments to get real-time updates
      _refreshAllRatingData();
    });
  }

  Widget _FullFunctionalCommentsScreen({required UserRating rating}) {
    return CommentsScreen(rating: rating);
  }

  Future<void> _refreshAllRatingData() async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser == null) return;
      
      // Get ALL ratings for this game from both old and new structures
      final oldGameRatings = await RatingService.instance.getGameRatings(widget.gameId);
      final newGameRatings = await _getAllRatingsForGame(widget.gameId);
      
      // Combine and deduplicate ratings
      final Map<String, UserRating> allRatingsMap = {};
      
      // Add old ratings
      for (final rating in oldGameRatings) {
        allRatingsMap[rating.userId] = rating;
      }
      
      // Add new ratings (will override old ones if same user)
      for (final rating in newGameRatings) {
        allRatingsMap[rating.userId] = rating;
      }
      
      final gameRatings = allRatingsMap.values.toList();
      gameRatings.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      
      // Load interaction data for each rating (likes and comments)
      final enrichedRatings = <UserRating>[];
      for (final rating in gameRatings.take(10)) { // Limit to first 10 for performance
        try {
          final interactionData = await RatingInteractionService.instance
              .getRatingWithInteractions(rating.id, currentUser.uid);
          final enrichedRating = interactionData['rating'] as UserRating? ?? rating;
          enrichedRatings.add(enrichedRating);
        } catch (e) {
          debugPrint('Error loading interactions for rating ${rating.id}: $e');
          // Fallback to original rating if interaction loading fails
          enrichedRatings.add(rating);
        }
      }
      
      // Load friend ratings for this game
      final friendRatings = await _getFriendRatingsForGame(widget.gameId);
      
      // Enrich friend ratings with interaction data
      final enrichedFriendRatings = <UserRating>[];
      for (final rating in friendRatings) {
        try {
          final interactionData = await RatingInteractionService.instance
              .getRatingWithInteractions(rating.id, currentUser.uid);
          final enrichedRating = interactionData['rating'] as UserRating? ?? rating;
          enrichedFriendRatings.add(enrichedRating);
        } catch (e) {
          debugPrint('Error loading interactions for friend rating ${rating.id}: $e');
          // Fallback to original rating if interaction loading fails
          enrichedFriendRatings.add(rating);
        }
      }
      
      // Load user profiles for ratings and enrich the rating objects
      final Map<String, Map<String, dynamic>> profiles = {};
      final List<UserRating> finalEnrichedRatings = [];
      final List<UserRating> finalEnrichedFriendRatings = [];
      
      // Process community ratings (exclude current user's own review)
      for (final rating in enrichedRatings) {
        // Skip current user's own review in community section
        if (rating.userId == currentUser.uid) continue;
        
        Map<String, dynamic>? profile;
        if (!profiles.containsKey(rating.userId)) {
          profile = await UserDataService.getUserProfile(rating.userId);
          if (profile != null) {
            profiles[rating.userId] = profile;
          }
        } else {
          profile = profiles[rating.userId];
        }
        
        // Create final enriched rating with both interaction data and user profile data
        final finalRating = rating.copyWith(
          displayName: profile?['displayName'] ?? profile?['username'] ?? rating.displayName,
          username: profile?['username'] ?? rating.username,
          profileImage: profile?['profileImage'] ?? rating.profileImage,
        );
        finalEnrichedRatings.add(finalRating);
      }
      
      // Process friend ratings
      for (final rating in enrichedFriendRatings) {
        Map<String, dynamic>? profile;
        if (!profiles.containsKey(rating.userId)) {
          profile = await UserDataService.getUserProfile(rating.userId);
          if (profile != null) {
            profiles[rating.userId] = profile;
          }
        } else {
          profile = profiles[rating.userId];
        }
        
        // Create final enriched friend rating with both interaction data and user profile data
        final finalRating = rating.copyWith(
          displayName: profile?['displayName'] ?? profile?['username'] ?? rating.displayName,
          username: profile?['username'] ?? rating.username,
          profileImage: profile?['profileImage'] ?? rating.profileImage,
        );
        finalEnrichedFriendRatings.add(finalRating);
      }
      
      if (mounted) {
        setState(() {
          _gameRatings = finalEnrichedRatings;
          _friendRatings = finalEnrichedFriendRatings;
          _ratingUserProfiles = profiles;
          _averageRating = gameRatings.isEmpty 
              ? 0.0 
              : gameRatings.map((r) => r.rating).reduce((a, b) => a + b) / gameRatings.length;
          _totalRatings = gameRatings.length;
        });
      }
    } catch (e) {
      debugPrint('Error refreshing rating data: $e');
    }
  }

  Widget _buildSimilarGamesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('More like this', style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: GameLogSpace.m),
        if (_isLoadingSimilarGames)
          const Center(child: CircularProgressIndicator())
        else if (_similarGames.isEmpty)
          Center(
            child: Text(
              'No similar games found',
              style: TextStyle(color: context.colors.muted, fontSize: 13), // Smaller text
            ),
          )
        else
          SizedBox(
            height: 160, // Reduced from 200
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _similarGames.length,
              itemBuilder: (context, index) {
                final game = _similarGames[index];
                return _buildSimilarGameCard(game);
              },
            ),
          ),
      ],
    );
  }

  Widget _buildSimilarGameCard(Game game) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => GameDetailScreen(
              gameId: game.id,
              initialGame: game,
            ),
          ),
        );
      },
      child: Container(
        width: 100, // Reduced from 120
        margin: const EdgeInsets.only(right: 10), // Reduced from 12
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6), // Reduced from 8
                child: game.coverImage.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: sizedCoverUrl(game.coverImage, 120, 2),
                        fit: BoxFit.cover,
                        width: double.infinity,
                        placeholder: (context, url) => Container(
                          color: context.colors.board,
                          child: const Center(child: CircularProgressIndicator()),
                        ),
                        errorWidget: (context, url, error) => Container(
                          color: context.colors.board,
                          child: Icon(Icons.games, color: context.colors.label),
                        ),
                      )
                    : Container(
                        color: context.colors.board,
                        child: Icon(Icons.games, color: context.colors.label),
                      ),
              ),
            ),
            const SizedBox(height: 6), // Reduced from 8
            Text(
              game.title,
              style: TextStyle(
                fontSize: 11, // Reduced from 12
                fontWeight: FontWeight.w500,
                color: context.colors.label,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class HalfStarClipper extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) {
    return Rect.fromLTRB(0, 0, size.width / 2, size.height);
  }

  @override
  bool shouldReclip(CustomClipper<Rect> oldClipper) => false;
}