import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/game.dart';
import '../services/library_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/user_data_service.dart';
import '../services/igdb_service.dart';
import '../services/event_bus.dart';
import 'game_detail_screen.dart';

import 'package:gamelog/theme/gamelog_colors.dart';
import '../widgets/tab_title_bar.dart';
import 'main_screen.dart';
import '../widgets/cover_card.dart';
import '../theme/gamelog_type.dart';
import '../services/steam_service.dart';
import 'settings/steam_screen.dart';
class LibraryScreen extends StatefulWidget {
  final String? initialPlaylistId;
  
  const LibraryScreen({super.key, this.initialPlaylistId});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _libraryGames = [];
  Map<String, dynamic> _libraryStats = {};
  bool _isLoading = true;
  StreamSubscription<LibraryUpdatedEvent>? _libraryUpdateSubscription;
  StreamSubscription<RatingSubmittedEvent>? _ratingSubmittedSubscription;
  
  late TabController _tabController;
  
  // Track expanded playlists
  Set<String> _expandedPlaylists = <String>{};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    
    // If we have an initial playlist ID, switch to playlists tab and expand it
    if (widget.initialPlaylistId != null) {
      _tabController.index = 1; // Switch to playlists tab
      _expandedPlaylists.add(widget.initialPlaylistId!);
    }
    
    _loadLibrary();
    _setupEventListeners();
  }

  void _setupEventListeners() {
    _libraryUpdateSubscription = EventBus().on<LibraryUpdatedEvent>().listen((event) {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null && event.userId == currentUser.uid) {
                // Force refresh with loading state
        setState(() => _isLoading = true);
        _loadLibrary();
      }
    });
    
    _ratingSubmittedSubscription = EventBus().on<RatingSubmittedEvent>().listen((event) {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
                // Force refresh with loading state
        setState(() => _isLoading = true);
        _loadLibrary();
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _libraryUpdateSubscription?.cancel();
    _ratingSubmittedSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    final authService = FirebaseAuthService();
    final currentUser = authService.currentUser;
    
    if (currentUser == null) {
      setState(() => _isLoading = false);
      return;
    }

    try {
      final library = await LibraryService.instance.getUserLibrary(currentUser.uid, limit: 1000);
      final stats = await LibraryService.instance.getUserLibraryStats(currentUser.uid);
      
      // Debug: Print each game's status
      for (final _ in library) {
        // Debug logging can be added here if needed
      }
      
      if (mounted) {
        setState(() {
          _libraryGames = library;
          _libraryStats = stats;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't load library. Try again.")),
        );
      }
    }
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
            _buildTabBar(theme),
            Expanded(
              child: _isLoading
                  ? Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
                      ),
                    )
                  : _buildTabContent(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return const TabTitleBar(title: 'Library');
  }

  Widget _buildTabBar(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: context.colors.ledge,
          borderRadius: BorderRadius.circular(6),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: context.colors.label,
        unselectedLabelColor: theme.colorScheme.onSurface.withValues(alpha: 0.6),
        labelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.normal,
        ),
        tabs: const [
          Tab(text: 'Games'),
          Tab(text: 'Playlists'),
        ],
      ),
    );
  }

  Widget _buildTabContent() {
    return TabBarView(
      controller: _tabController,
      children: [
        _buildGamesTab(),
        _buildPlaylistsTab(),
      ],
    );
  }

  Widget _buildGamesTab() {
    return Column(
      children: [
        // Stats bar at the top
        if (_libraryStats.isNotEmpty) _buildTopStatsBar(),
        Expanded(
          child: _libraryGames.isEmpty
              ? _buildEmptyState()
              : _buildHorizontalSectionsView(),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GameLogSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bookmarks_outlined, size: 40, color: c.muted),
            const SizedBox(height: GameLogSpace.m),
            Text('Your shelf is empty', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: GameLogSpace.xs),
            Text(
              'Add the games you are playing, have finished, or want to play next.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: GameLogType.body, color: c.muted),
            ),
            const SizedBox(height: GameLogSpace.l),
            ElevatedButton.icon(
              onPressed: () => context.findAncestorStateOfType<MainScreenState>()?.switchToTab(2),
              icon: const Icon(Icons.search),
              label: const Text('Find a game'),
            ),
            if (SteamService.isSupported) ...[
              const SizedBox(height: GameLogSpace.s),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => const SteamScreen()),
                ),
                icon: const Icon(Icons.sports_esports_outlined),
                label: const Text('Import from Steam'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlaylistsTab() {
    return Scaffold(
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _loadUserPlaylists(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          
          final playlists = snapshot.data ?? [];
          
          if (playlists.isEmpty) {
            return _buildEmptyPlaylistsState();
          }
          
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              return _buildPlaylistItemWithGames(playlist);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showCreatePlaylistDialog,
        backgroundColor: context.colors.save,
        child: Icon(Icons.add, color: context.colors.onSave),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadUserPlaylists() async {
    final user = FirebaseAuthService().currentUser;
    if (user == null) return [];
    
    // In library screen, user is always viewing their own playlists, so show all
    return await UserDataService.getUserPlaylistsWithGamesFiltered(user.uid, currentUserId: user.uid);
  }

  Future<void> _showCreatePlaylistDialog() async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    bool isCreating = false;
    bool isPublic = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.colors.board,
          title: Text(
            'Create Playlist',
            style: TextStyle(color: context.colors.onSave, fontSize: 18),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                style: TextStyle(color: context.colors.label),
                decoration: InputDecoration(
                  labelText: 'Playlist Name',
                  labelStyle: TextStyle(color: context.colors.muted),
                  hintText: 'Enter playlist name',
                  hintStyle: TextStyle(color: context.colors.muted),
                  border: OutlineInputBorder(),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.ledge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.label),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: descriptionController,
                style: TextStyle(color: context.colors.label),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Description (Optional)',
                  labelStyle: TextStyle(color: context.colors.muted),
                  hintText: 'Enter playlist description',
                  hintStyle: TextStyle(color: context.colors.muted),
                  border: OutlineInputBorder(),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.ledge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.label),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.colors.ledge,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: context.colors.ledge),
                ),
                child: Row(
                  children: [
                    Icon(
                      isPublic ? Icons.public : Icons.lock,
                      color: isPublic ? context.colors.finished : context.colors.muted,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isPublic ? 'Public Playlist' : 'Private Playlist',
                            style: TextStyle(
                              color: context.colors.label,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            isPublic 
                                ? 'Others can see this playlist on your profile'
                                : 'Only you can see this playlist',
                            style: TextStyle(
                              color: context.colors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: isPublic,
                      onChanged: (value) {
                        setDialogState(() {
                          isPublic = value;
                        });
                      },
                      activeThumbColor: context.colors.finished,
                      activeTrackColor: context.colors.finished.withValues(alpha: 0.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isCreating ? null : () => Navigator.of(context).pop(),
              child: Text('Cancel', style: TextStyle(color: context.colors.muted)),
            ),
            ElevatedButton(
              onPressed: isCreating ? null : () async {
                if (nameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Please enter a playlist name'),
                    ),
                  );
                  return;
                }

                setDialogState(() => isCreating = true);

                try {
                  await _createPlaylist(
                    nameController.text.trim(),
                    descriptionController.text.trim(),
                    isPublic,
                  );
                  
                  if (mounted) {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Playlist "${nameController.text.trim()}" created!'),
                      ),
                    );
                    // Refresh the playlists tab
                    setState(() {});
                  }
                } catch (e) {
                  if (mounted) {
                    setDialogState(() => isCreating = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text("Couldn't create playlist. Try again."),
                      ),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.save,
                foregroundColor: context.colors.onSave,
              ),
              child: isCreating
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: context.colors.onSave,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createPlaylist(String name, String description, bool isPublic) async {
    final user = FirebaseAuthService().currentUser;
    if (user == null) throw Exception('User not logged in');

    await UserDataService.createPlaylistWithGames(
      userId: user.uid,
      playlistName: name,
      description: description,
      gameIds: [], // Empty playlist initially
      isPublic: isPublic,
    );
  }

  Widget _buildPlaylistItemWithGames(Map<String, dynamic> playlist) {
    final games = List<Map<String, dynamic>>.from(playlist['games'] ?? []);
    final playlistId = playlist['id'] ?? '';
    final isExpanded = _expandedPlaylists.contains(playlistId);
    
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.board,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.ledge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedPlaylists.remove(playlistId);
                } else {
                  _expandedPlaylists.add(playlistId);
                }
              });
            },
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: context.colors.save.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    _getPlaylistIcon(playlist),
                    color: context.colors.label,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(playlist['name'] ?? 'Unnamed Playlist',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: context.colors.onSave,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            playlist['isPublic'] == true ? Icons.public : Icons.lock,
                            size: 14,
                            color: playlist['isPublic'] == true ? context.colors.finished : context.colors.muted,
                          ),
                        ],
                      ),
                      if ((playlist['description'] ?? '').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(playlist['description'],
                          style: TextStyle(
                            fontSize: 14,
                            color: context.colors.muted,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                Text(
                  '${games.length} games',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  isExpanded ? Icons.expand_less : Icons.expand_more,
                  color: context.colors.muted,
                  size: 20,
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: context.colors.muted, size: 20),
                  color: context.colors.ledge,
                  onSelected: (value) {
                    switch (value) {
                      case 'add_games':
                        _showAddGamesToPlaylistDialog(playlist);
                        break;
                      case 'toggle_privacy':
                        _togglePlaylistPrivacy(playlist);
                        break;
                      case 'edit':
                        _showEditPlaylistDialog(playlist);
                        break;
                      case 'delete':
                        _showDeletePlaylistDialog(playlist);
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'add_games',
                      child: Row(
                        children: [
                          Icon(Icons.add, color: context.colors.finished, size: 16),
                          SizedBox(width: 8),
                          Text('Add Games', style: TextStyle(color: context.colors.label)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle_privacy',
                      child: Row(
                        children: [
                          Icon(
                            playlist['isPublic'] == true ? Icons.lock : Icons.public,
                            color: context.colors.label,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            playlist['isPublic'] == true ? 'Make Private' : 'Make Public',
                            style: TextStyle(color: context.colors.label),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit, color: context.colors.label, size: 16),
                          SizedBox(width: 8),
                          Text('Edit', style: TextStyle(color: context.colors.label)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete, color: context.colors.error, size: 16),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: context.colors.error)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Show games based on expansion state
          if (games.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (isExpanded) ...[
              // Expanded view - show games as a vertical list
              Column(
                children: games.map((game) => _buildPlaylistGameItem(game)).toList(),
              ),
            ] else ...[
              // Collapsed view - show horizontal thumbnails
              SizedBox(
                height: 80,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: games.length,
                  itemBuilder: (context, index) {
                    final game = games[index];
                    return Container(
                      width: 60,
                      margin: const EdgeInsets.only(right: 8),
                      child: Column(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: game['gameCoverImage']?.isNotEmpty == true
                                  ? CachedNetworkImage(
                                      imageUrl: sizedCoverUrl(game['gameCoverImage'] ?? '', 120, 2),
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      placeholder: (context, url) => Container(
                                        color: context.colors.ledge,
                                        child: Icon(Icons.videogame_asset,
                                          color: context.colors.muted,
                                          size: 20,
                                        ),
                                      ),
                                      errorWidget: (context, url, error) => Container(
                                        color: context.colors.ledge,
                                        child: Icon(Icons.videogame_asset,
                                          color: context.colors.muted,
                                          size: 20,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      color: context.colors.ledge,
                                      child: Icon(Icons.videogame_asset,
                                        color: context.colors.muted,
                                        size: 20,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            game['gameTitle'] ?? 'Unknown',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.colors.label,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.colors.ledge,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: context.colors.muted, size: 16),
                  SizedBox(width: 8),
                  Text(
                    'No games in this playlist yet',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showEditPlaylistDialog(Map<String, dynamic> playlist) async {
    final nameController = TextEditingController(text: playlist['name'] ?? '');
    final descriptionController = TextEditingController(text: playlist['description'] ?? '');
    bool isUpdating = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.colors.board,
          title: Text(
            'Edit Playlist',
            style: TextStyle(color: context.colors.label, fontSize: 18),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                style: TextStyle(color: context.colors.label),
                decoration: InputDecoration(
                  labelText: 'Playlist Name',
                  labelStyle: TextStyle(color: context.colors.muted),
                  border: OutlineInputBorder(),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.ledge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.label),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: descriptionController,
                style: TextStyle(color: context.colors.label),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Description (Optional)',
                  labelStyle: TextStyle(color: context.colors.muted),
                  border: OutlineInputBorder(),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.ledge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: context.colors.label),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isUpdating ? null : () => Navigator.of(context).pop(),
              child: Text('Cancel', style: TextStyle(color: context.colors.muted)),
            ),
            ElevatedButton(
              onPressed: isUpdating ? null : () async {
                if (nameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Please enter a playlist name'),
                    ),
                  );
                  return;
                }

                setDialogState(() => isUpdating = true);

                try {
                  await _updatePlaylist(
                    playlist['id'],
                    nameController.text.trim(),
                    descriptionController.text.trim(),
                  );
                  
                  if (mounted) {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Playlist updated!'),
                      ),
                    );
                    setState(() {});
                  }
                } catch (e) {
                  if (mounted) {
                    setDialogState(() => isUpdating = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text("Couldn't update playlist. Try again."),
                      ),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.save,
                foregroundColor: context.colors.onSave,
              ),
              child: isUpdating
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: context.colors.onSave,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Update'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDeletePlaylistDialog(Map<String, dynamic> playlist) async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.colors.board,
        title: Text(
          'Delete Playlist',
          style: TextStyle(color: context.colors.label, fontSize: 18),
        ),
        content: Text(
          'Are you sure you want to delete "${playlist['name']}"? This action cannot be undone.',
          style: TextStyle(color: context.colors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel', style: TextStyle(color: context.colors.muted)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              
              try {
                await _deletePlaylist(playlist['id']);
                
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Playlist "${playlist['name']}" deleted'),
                    ),
                  );
                  setState(() {});
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text("Couldn't delete playlist. Try again."),
                    ),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.error,
              foregroundColor: context.colors.onSave,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistGameItem(Map<String, dynamic> game) {
    final gameTitle = game['gameTitle'] ?? 'Unknown Game';
    final gameCoverImage = game['gameCoverImage'] ?? '';
    final gameDeveloper = game['gameDeveloper'] ?? 'Unknown Developer';
    final gameId = game['gameId'] ?? '';

    return GestureDetector(
      onTap: () {
        if (gameId.isNotEmpty) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => GameDetailScreen(
                gameId: gameId,
              ),
            ),
          );
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.colors.ledge,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: gameCoverImage.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: sizedCoverUrl(gameCoverImage ?? '', 120, 2),
                      width: 50,
                      height: 70,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        width: 50,
                        height: 70,
                        color: context.colors.board,
                        child: Icon(Icons.videogame_asset,
                          color: context.colors.muted,
                          size: 20,
                        ),
                      ),
                      errorWidget: (context, url, error) => Container(
                        width: 50,
                        height: 70,
                        color: context.colors.board,
                        child: Icon(Icons.videogame_asset,
                          color: context.colors.muted,
                          size: 20,
                        ),
                      ),
                    )
                  : Container(
                      width: 50,
                      height: 70,
                      color: context.colors.board,
                      child: Icon(Icons.videogame_asset,
                        color: context.colors.muted,
                        size: 20,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    gameTitle,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.colors.label,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    gameDeveloper,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              color: context.colors.muted,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _updatePlaylist(String playlistId, String name, String description) async {
    final user = FirebaseAuthService().currentUser;
    if (user == null) throw Exception('User not logged in');

    // Get current playlist data
    final currentPlaylist = await UserDataService.getPlaylistDetails(user.id, playlistId);
    if (currentPlaylist == null) throw Exception('Playlist not found');

    // Update the playlist with new name and description
    final updatedPlaylist = {
      ...currentPlaylist,
      'name': name,
      'description': description,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };

    // Update in user's subcollection
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.id)
        .collection('playlists')
        .doc(playlistId)
        .set(updatedPlaylist);

    // Update in global collection
    await FirebaseFirestore.instance
        .collection('playlists')
        .doc(playlistId)
        .set(updatedPlaylist);

    // Update user profile playlist reference
    final userProfile = await UserDataService.getUserProfile(user.id);
    final playlists = List<Map<String, dynamic>>.from(userProfile?['playlists'] ?? []);
    final playlistIndex = playlists.indexWhere((p) => p['id'] == playlistId);
    if (playlistIndex != -1) {
      playlists[playlistIndex]['name'] = name;
      playlists[playlistIndex]['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
      
      await UserDataService.createOrUpdateUserProfile(
        userId: user.id,
        playlists: playlists,
      );
    }
  }

  Future<void> _deletePlaylist(String playlistId) async {
    final user = FirebaseAuthService().currentUser;
    if (user == null) throw Exception('User not logged in');

    await UserDataService.deletePlaylist(
      userId: user.id,
      playlistId: playlistId,
    );
  }

  Future<void> _showAddGamesToPlaylistDialog(Map<String, dynamic> playlist) async {
    final searchController = TextEditingController();
    List<Game> searchResults = [];
    bool isSearching = false;
    
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.colors.board,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.colors.finished.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.add, color: context.colors.finished, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Add Games to "${playlist['name']}"',
                  style: TextStyle(color: context.colors.onSave, fontSize: 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: MediaQuery.of(context).size.width * 0.9,
            height: MediaQuery.of(context).size.height * 0.6,
            child: Column(
              children: [
                // Search field
                TextField(
                  controller: searchController,
                  style: TextStyle(color: context.colors.label),
                  decoration: InputDecoration(
                    hintText: 'Search for games...',
                    hintStyle: TextStyle(color: context.colors.muted),
                    prefixIcon: Icon(Icons.search, color: context.colors.label),
                    suffixIcon: isSearching
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
                            ),
                          )
                        : null,
                    filled: true,
                    fillColor: context.colors.ledge,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (query) async {
                    if (query.trim().isEmpty) {
                      setDialogState(() {
                        searchResults = [];
                        isSearching = false;
                      });
                      return;
                    }
                    
                    setDialogState(() => isSearching = true);
                    
                    try {
                      final results = await IGDBService.instance.searchGames(query.trim());
                      setDialogState(() {
                        searchResults = results;
                        isSearching = false;
                      });
                    } catch (e) {
                      setDialogState(() => isSearching = false);
                    }
                  },
                ),
                
                const SizedBox(height: 16),
                
                // Search results
                Expanded(
                  child: searchResults.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.search,
                                size: 48,
                                color: context.colors.muted,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                searchController.text.isEmpty
                                    ? 'Search for games to add to your playlist'
                                    : 'No games found',
                                style: TextStyle(
                                  color: context.colors.muted,
                                  fontSize: 14,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: searchResults.length,
                          itemBuilder: (context, index) {
                            final game = searchResults[index];
                            final isAlreadyInPlaylist = (playlist['games'] as List?)
                                ?.any((g) => g['gameId'] == game.id) ?? false;
                            
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: game.coverImage.isNotEmpty
                                      ? Image.network(
                                          game.coverImage,
                                          width: 50,
                                          height: 70,
                                          fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) =>
                                              Container(
                                            width: 50,
                                            height: 70,
                                            color: context.colors.ledge,
                                            child: Icon(
                                              Icons.videogame_asset,
                                              color: context.colors.muted,
                                            ),
                                          ),
                                        )
                                      : Container(
                                          width: 50,
                                          height: 70,
                                          color: context.colors.ledge,
                                          child: Icon(
                                            Icons.videogame_asset,
                                            color: context.colors.muted,
                                          ),
                                        ),
                                ),
                                title: Text(
                                  game.title,
                                  style: TextStyle(
                                    color: context.colors.label,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  game.releaseDate.isNotEmpty ? game.releaseDate : 'Unknown release date',
                                  style: TextStyle(
                                    color: context.colors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                                trailing: isAlreadyInPlaylist
                                    ? Icon(
                                        Icons.check_circle,
                                        color: context.colors.finished,
                                      )
                                    : IconButton(
                                        icon: Icon(
                                          Icons.add_circle_outline,
                                          color: context.colors.onSave,
                                        ),
                                        onPressed: () async {
                                          try {
                                            final user = FirebaseAuthService().currentUser;
                                            if (user != null) {
                                              await UserDataService.addGameToPlaylist(
                                                userId: user.id,
                                                playlistId: playlist['id'],
                                                gameId: game.id,
                                                gameTitle: game.title,
                                                gameCoverImage: game.coverImage,
                                                gameDeveloper: game.developer,
                                                gameGenres: game.genres,
                                              );
                                              
                                              // Update local playlist data
                                              final games = List<Map<String, dynamic>>.from(playlist['games'] ?? []);
                                              games.add({
                                                'gameId': game.id,
                                                'gameTitle': game.title,
                                                'gameCoverImage': game.coverImage,
                                                'gameDeveloper': game.developer,
                                                'gameGenres': game.genres,
                                                'addedAt': DateTime.now().millisecondsSinceEpoch,
                                              });
                                              playlist['games'] = games;
                                              
                                              setDialogState(() {});
                                              
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text('${game.title} added to playlist'),
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text("Couldn't add game. Try again."),
                                              ),
                                            );
                                          }
                                        },
                                      ),
                                tileColor: context.colors.ledge,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                // Refresh the playlists to show updated game count
                setState(() {});
              },
              child: Text('Done', style: TextStyle(color: context.colors.label)),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getPlaylistIcon(Map<String, dynamic> playlist) {
    final games = List<Map<String, dynamic>>.from(playlist['games'] ?? []);
    final gameCount = games.length;
    
    // Choose icon based on playlist characteristics
    if (gameCount == 0) {
      return Icons.playlist_add;
    } else if (gameCount < 5) {
      return Icons.playlist_play;
    } else if (gameCount < 15) {
      return Icons.library_music;
    } else {
      return Icons.collections;
    }
  }

  Future<void> _togglePlaylistPrivacy(Map<String, dynamic> playlist) async {
    try {
      final user = FirebaseAuthService().currentUser;
      if (user != null) {
        final newPrivacy = !(playlist['isPublic'] == true);
        
        await UserDataService.updatePlaylistPrivacy(
          user.id,
          playlist['id'],
          newPrivacy,
        );
        
        // Update local state
        setState(() {
          playlist['isPublic'] = newPrivacy;
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              newPrivacy 
                  ? 'Playlist is now public' 
                  : 'Playlist is now private',
            ),
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Couldn't update playlist privacy. Try again."),
        ),
      );
    }
  }

  Widget _buildEmptyPlaylistsState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.playlist_play_outlined,
            size: 64,
            color: context.colors.muted,
          ),
          const SizedBox(height: 16),
          Text(
            'No Playlists Yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: context.colors.muted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Create playlists to organize your games\ninto custom collections',
            style: TextStyle(
              fontSize: 14,
              color: context.colors.muted,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _showCreatePlaylistDialog,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Create Playlist'),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.save,
              foregroundColor: context.colors.onSave,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalSectionsView() {
    final theme = Theme.of(context);
    final c = context.colors;

    // Group games by status. A rated game counts as completed.
    final backlogGames = _libraryGames.where((game) {
      final status = game['status'] as String?;
      final userRating = (game['userRating'] ?? 0.0).toDouble();
      return (status == 'want_to_play' || status == 'planToPlay' || status == 'backlog') && userRating == 0;
    }).toList();
    final playingGames = _libraryGames.where((game) => game['status'] == 'playing').toList();
    final completedGames = _libraryGames.where((game) {
      final status = game['status'] as String?;
      final userRating = (game['userRating'] ?? 0.0).toDouble();
      return status == 'completed' || (userRating > 0 && status != 'dropped' && status != 'playing');
    }).toList();
    final droppedGames = _libraryGames.where((game) => game['status'] == 'dropped').toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: GameLogSpace.s, bottom: GameLogSpace.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (playingGames.isNotEmpty) _buildGameSection('Playing', playingGames, c.playing, theme),
          if (backlogGames.isNotEmpty) _buildGameSection('Backlog', backlogGames, c.backlog, theme),
          if (completedGames.isNotEmpty) _buildGameSection('Completed', completedGames, c.finished, theme),
          if (droppedGames.isNotEmpty) _buildGameSection('Dropped', droppedGames, c.dropped, theme),
        ],
      ),
    );
  }

  /// Your numbers in one plain strip, the same as on a game page.
  Widget _buildTopStatsBar() {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.m, GameLogSpace.gutter, GameLogSpace.s),
      padding: const EdgeInsets.symmetric(vertical: GameLogSpace.m),
      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: c.ledge))),
      child: IntrinsicHeight(
        child: Row(
          children: [
            _buildTopStatItem((_libraryStats['totalGames'] ?? 0).toString(), 'Games', Icons.videogame_asset, c.label),
            VerticalDivider(color: c.ledge, width: 1),
            _buildTopStatItem((_libraryStats['ratedGames'] ?? 0).toString(), 'Rated', Icons.star, c.label),
            VerticalDivider(color: c.ledge, width: 1),
            _buildTopStatItem((_libraryStats['backlogGames'] ?? 0).toString(), 'Backlog', Icons.bookmark_border, c.label),
            VerticalDivider(color: c.ledge, width: 1),
            _buildTopStatItem(
              (_libraryStats['averageRating'] ?? 0.0) > 0 ? (_libraryStats['averageRating'] ?? 0.0).toStringAsFixed(1) : '–',
              'Your average',
              Icons.star,
              c.save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopStatItem(String value, String label, IconData icon, Color color) {
    final c = context.colors;
    final showStar = color == c.save && value != '–';
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showStar) ...[Icon(Icons.star_rounded, size: 18, color: c.save), const SizedBox(width: 2)],
                Text(value, style: GameLogType.displayStyle(c.label).copyWith(fontSize: 24)),
              ],
            ),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: GameLogType.label, color: c.muted)),
          ],
        ),
      ),
    );
  }

  Widget _buildGameSection(String title, List<Map<String, dynamic>> games, Color statusColor, ThemeData theme) {
    final c = context.colors;
    const cardWidth = 112.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.l, GameLogSpace.s, GameLogSpace.m),
          child: Row(
            children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
              const SizedBox(width: GameLogSpace.s),
              Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              const SizedBox(width: GameLogSpace.s),
              Text('${games.length}', style: TextStyle(fontSize: GameLogType.body, color: c.muted)),
              const Spacer(),
              if (games.length > 3)
                TextButton(
                  onPressed: () => _showCategoryGames(title, games),
                  child: Text('See all', semanticsLabel: 'See all $title games'),
                ),
            ],
          ),
        ),
        SizedBox(
          height: cardWidth * 4 / 3 + 80,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
            itemCount: games.length,
            separatorBuilder: (_, __) => const SizedBox(width: GameLogSpace.m),
            itemBuilder: (context, index) => _buildHorizontalGameCard(games[index], theme),
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalGameCard(Map<String, dynamic> gameData, ThemeData theme) {
    final c = context.colors;
    const width = 112.0;
    final gameTitle = (gameData['gameTitle'] ?? 'Unknown game') as String;
    final gameCoverImage = (gameData['gameCoverImage'] ?? '') as String;
    final userRating = (gameData['userRating'] ?? 0.0).toDouble();
    final gameId = (gameData['gameId'] ?? '') as String;
    final steamMinutes = ((gameData['steamMinutes'] ?? 0) as num).toInt();

    return Semantics(
      button: true,
      label: [
        gameTitle,
        if (userRating > 0) 'you rated it $userRating',
        if (steamMinutes > 0) '${formatPlaytime(steamMinutes)} played on Steam',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(GameLogRadius.small),
        onTap: gameId.isEmpty
            ? null
            : () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => GameDetailScreen(gameId: gameId)),
                ),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GameCover(url: gameCoverImage, width: width, height: width * 4 / 3),
              const SizedBox(height: GameLogSpace.s),
              Text(
                gameTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w600, color: c.label, height: 1.25),
              ),
              if (userRating > 0) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.star_rounded, color: c.save, size: 13),
                    const SizedBox(width: 2),
                    Text('You: ${userRating.toStringAsFixed(1)}', style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted)),
                  ],
                ),
              ],
              if (steamMinutes > 0) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.schedule, color: c.muted, size: 12),
                    const SizedBox(width: 3),
                    Text(formatPlaytime(steamMinutes), style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showCategoryGames(String category, List<Map<String, dynamic>> games) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _CategoryGamesScreen(
          category: category,
          games: games,
        ),
      ),
    );
  }
}

class _CategoryGamesScreen extends StatelessWidget {
  final String category;
  final List<Map<String, dynamic>> games;

  const _CategoryGamesScreen({
    required this.category,
    required this.games,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          '$category (${games.length})',
          style: TextStyle(
            fontSize: 18,
            color: theme.colorScheme.onSurface,
          ),
        ),
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: games.length,
        itemBuilder: (context, index) {
          final gameData = games[index];
          return _buildFullGameItem(gameData, theme, context);
        },
      ),
    );
  }

  Widget _buildFullGameItem(Map<String, dynamic> gameData, ThemeData theme, BuildContext context) {
    final gameTitle = gameData['gameTitle'] ?? 'Unknown Game';
    final gameCoverImage = gameData['gameCoverImage'] ?? '';
    final gameDeveloper = gameData['gameDeveloper'] ?? 'Unknown Developer';
    final userRating = (gameData['userRating'] ?? 0.0).toDouble();
    final userReview = gameData['userReview'];
    final gameId = gameData['gameId'] ?? '';
    final steamMinutes = ((gameData['steamMinutes'] ?? 0) as num).toInt();

    return GestureDetector(
      onTap: () {
        if (gameId.isNotEmpty) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => GameDetailScreen(
                gameId: gameId,
              ),
            ),
          );
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: gameCoverImage.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: sizedCoverUrl(gameCoverImage ?? '', 120, 2),
                      width: 60,
                      height: 80,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        width: 60,
                        height: 80,
                        color: theme.colorScheme.outline.withValues(alpha: 0.3),
                        child: Icon(Icons.videogame_asset,
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                          size: 24,
                        ),
                      ),
                      errorWidget: (context, url, error) => Container(
                        width: 60,
                        height: 80,
                        color: theme.colorScheme.outline.withValues(alpha: 0.3),
                        child: Icon(Icons.videogame_asset,
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                          size: 24,
                        ),
                      ),
                    )
                  : Container(
                      width: 60,
                      height: 80,
                      color: theme.colorScheme.outline.withValues(alpha: 0.3),
                      child: Icon(Icons.videogame_asset,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                        size: 24,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    gameTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    gameDeveloper,
                    style: TextStyle(
                      fontSize: 14,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                  if (userRating > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ...List.generate(5, (index) {
                          return Icon(
                            index < userRating ? Icons.star : Icons.star_border,
                            color: context.colors.save,
                            size: 16,
                          );
                        }),
                        const SizedBox(width: 8),
                        Text(
                          userRating.toStringAsFixed(1),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (steamMinutes > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${formatPlaytime(steamMinutes)} on Steam',
                      style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                    ),
                  ],
                  if (userReview != null && userReview.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      userReview,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                        fontStyle: FontStyle.italic,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}