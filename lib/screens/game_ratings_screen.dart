import '../theme/gamelog_type.dart';
import '../widgets/review_card.dart';
import 'comments_screen.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_rating.dart';
import '../services/rating_service.dart';
import '../services/user_data_service.dart';
import '../services/rating_interaction_service.dart';
import '../services/firebase_auth_service.dart';
import 'user_profile_screen.dart';

import 'package:gamelog/theme/gamelog_colors.dart';
class GameRatingsScreen extends StatefulWidget {
  final String gameId;
  final String gameName;

  const GameRatingsScreen({
    super.key,
    required this.gameId,
    required this.gameName,
  });

  @override
  State<GameRatingsScreen> createState() => _GameRatingsScreenState();
}

class _GameRatingsScreenState extends State<GameRatingsScreen> {
  List<UserRating> _ratings = [];
  Map<String, Map<String, dynamic>> _userProfiles = {};
  bool _isLoading = true;
  String _sortBy = 'recent'; // recent, highest, lowest

  @override
  void initState() {
    super.initState();
    _loadRatings();
  }

  Future<void> _loadRatings() async {
    setState(() => _isLoading = true);

    try {
      debugPrint('🔍 Loading ratings for game: ${widget.gameId}');
      
      // Get ratings from both old and new systems (same approach as GameDetailScreen)
      final oldGameRatings = await RatingService.instance.getGameRatings(widget.gameId);
      final newGameRatings = await _getAllRatingsForGame(widget.gameId);
      
      debugPrint('📊 Found ${oldGameRatings.length} old ratings and ${newGameRatings.length} new ratings');
      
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
      
      final combinedRatings = allRatingsMap.values.toList();
      debugPrint('📊 Combined total: ${combinedRatings.length} unique ratings');
      
      // Load user profiles for each rating and enrich the rating objects
      final Map<String, Map<String, dynamic>> profiles = {};
      final List<UserRating> enrichedRatings = [];
      
      for (final rating in combinedRatings) {
        Map<String, dynamic>? profile;
        if (!profiles.containsKey(rating.userId)) {
          profile = await UserDataService.getUserProfile(rating.userId);
          if (profile != null) {
            profiles[rating.userId] = profile;
            debugPrint('👤 Loaded profile for user: ${rating.userId}');
          } else {
            debugPrint('❌ No profile found for user: ${rating.userId}');
          }
        } else {
          profile = profiles[rating.userId];
        }
        
        // Create enriched rating with proper user data
        final enrichedRating = rating.copyWith(
          displayName: profile?['displayName'] ?? profile?['username'] ?? rating.displayName,
          username: profile?['username'] ?? rating.username,
          profileImage: profile?['profileImage'] ?? rating.profileImage,
        );
        enrichedRatings.add(enrichedRating);
      }

      if (mounted) {
        setState(() {
          _ratings = enrichedRatings;
          _userProfiles = profiles;
          _isLoading = false;
        });
        _sortRatings();
        debugPrint('✅ Ratings loaded and sorted');
      }
    } catch (e) {
      debugPrint('❌ Error loading ratings: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't load ratings. Try again.")),
        );
      }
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

  void _sortRatings() {
    setState(() {
      switch (_sortBy) {
        case 'highest':
          _ratings.sort((a, b) => b.rating.compareTo(a.rating));
          break;
        case 'lowest':
          _ratings.sort((a, b) => a.rating.compareTo(b.rating));
          break;
        case 'recent':
        default:
          _ratings.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reviews',
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              widget.gameName,
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                fontSize: 14,
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(Icons.sort, color: theme.colorScheme.onSurface),
            color: theme.colorScheme.surface,
            onSelected: (value) {
              setState(() => _sortBy = value);
              _sortRatings();
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'recent',
                child: Text('Most Recent', style: TextStyle(color: theme.colorScheme.onSurface)),
              ),
              PopupMenuItem(
                value: 'highest',
                child: Text('Highest Rating', style: TextStyle(color: theme.colorScheme.onSurface)),
              ),
              PopupMenuItem(
                value: 'lowest',
                child: Text('Lowest Rating', style: TextStyle(color: theme.colorScheme.onSurface)),
              ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
              ),
            )
          : _ratings.isEmpty
              ? _buildEmptyState()
              : _buildRatingsList(),
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: context.colors.board,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.star_outline,
                size: 48,
                color: context.colors.label.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'No Reviews Yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Be the first to share your thoughts about this game!',
              style: TextStyle(
                fontSize: 14,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.rate_review, size: 16),
              label: const Text('Write a Review', style: TextStyle(fontSize: 13)),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRatingsList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s, GameLogSpace.gutter, GameLogSpace.xxl),
      itemCount: _ratings.length,
      itemBuilder: (context, index) {
        final rating = _ratings[index];
        final userProfile = _userProfiles[rating.userId];
        return _buildRatingItem(rating, userProfile);
      },
    );
  }

  Widget _buildRatingItem(UserRating rating, Map<String, dynamic>? userProfile) {
    final uid = FirebaseAuthService().currentUser?.uid;
    return Padding(
      padding: const EdgeInsets.only(bottom: GameLogSpace.s),
      child: ReviewCard(
        rating: rating,
        displayName: userProfile?['displayName'] ?? userProfile?['username'],
        avatarUrl: userProfile?['profileImage'],
        liked: uid != null && rating.likedBy.contains(uid),
        onLike: uid == null ? null : () => _toggleRatingLike(rating),
        onComments: () => _openRatingComments(rating),
        onOpenProfile: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => UserProfileScreen(userId: rating.userId)),
        ),
      ),
    );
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
    final ratingIndex = _ratings.indexWhere((r) => r.id == rating.id);
    
    if (ratingIndex != -1) {
      setState(() {
        if (wasLiked) {
          // Unlike: remove user from likedBy and decrease count
          final newLikedBy = List<String>.from(_ratings[ratingIndex].likedBy);
          newLikedBy.remove(currentUser.uid);
          _ratings[ratingIndex] = _ratings[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: (_ratings[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
          );
        } else {
          // Like: add user to likedBy and increase count
          final newLikedBy = List<String>.from(_ratings[ratingIndex].likedBy);
          newLikedBy.add(currentUser.uid);
          _ratings[ratingIndex] = _ratings[ratingIndex].copyWith(
            likedBy: newLikedBy,
            likeCount: _ratings[ratingIndex].likeCount + 1,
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
            final newLikedBy = List<String>.from(_ratings[ratingIndex].likedBy);
            newLikedBy.add(currentUser.uid);
            _ratings[ratingIndex] = _ratings[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: _ratings[ratingIndex].likeCount + 1,
            );
          } else {
            // Revert like: remove user and decrease count
            final newLikedBy = List<String>.from(_ratings[ratingIndex].likedBy);
            newLikedBy.remove(currentUser.uid);
            _ratings[ratingIndex] = _ratings[ratingIndex].copyWith(
              likedBy: newLikedBy,
              likeCount: (_ratings[ratingIndex].likeCount - 1).clamp(0, double.infinity).toInt(),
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
      // Comments screen handles its own state, no need to refresh here
    });
  }

  Widget _FullFunctionalCommentsScreen({required UserRating rating}) {
    return CommentsScreen(rating: rating);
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
