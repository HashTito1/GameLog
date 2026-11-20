import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../services/user_data_service.dart';
import '../services/friends_service.dart';
import '../services/firebase_auth_service.dart';
import 'user_profile_screen.dart';

import 'package:gamelog/theme/gamelog_colors.dart';
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> with TickerProviderStateMixin {
  late TabController _tabController;
  List<Map<String, dynamic>> _friends = [];
  List<Map<String, dynamic>> _pendingRequests = [];
  List<Map<String, dynamic>> _sentRequests = [];
  List<Map<String, dynamic>> _searchResults = [];
  bool _isLoading = true;
  bool _isSearching = false;
  String _selectedTab = 'friends';
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_onTabChanged);
    _loadData();
    

  }



  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) {
      return;
    }
    
    final tabs = ['friends', 'requests', 'sent', 'search'];
    setState(() {
      _selectedTab = tabs[_tabController.index];
    });
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        debugPrint('Loading friends data for user: ${currentUser.uid}');
        
        final friends = await FriendsService.instance.getFriends(currentUser.uid);
        final pendingRequests = await FriendsService.instance.getPendingRequests(currentUser.uid);
        final sentRequests = await FriendsService.instance.getSentRequests(currentUser.uid);
        
        debugPrint('Loaded ${friends.length} friends, ${pendingRequests.length} pending requests, ${sentRequests.length} sent requests');
        
        if (mounted) {
          setState(() {
            _friends = friends;
            _pendingRequests = pendingRequests;
            _sentRequests = sentRequests;
            _isLoading = false;
          });
        }
      } else {
        debugPrint('No current user found');
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint('Error loading friends data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load friends: $e')),
        );
      }
    }
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      if (query.isNotEmpty) {
        _searchUsers(query);
      } else {
        setState(() {
          _searchResults = [];
          _isSearching = false;
        });
      }
    });
  }

  Future<void> _searchUsers(String query) async {
    setState(() => _isSearching = true);
    
    try {
      final results = await UserDataService.searchUsers(query);
      
      if (mounted) {
        setState(() {
          _searchResults = results;
          _isSearching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSearching = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Search failed: $e')),
        );
      }
    }
  }

  Future<void> _acceptFriendRequest(Map<String, dynamic> request) async {
    try {
      await FriendsService.acceptFriendRequest(request['fromUserId'], request['toUserId']);
      _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Friend request accepted!'),
            backgroundColor: context.colors.finished,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to accept request: $e')),
        );
      }
    }
  }

  Future<void> _declineFriendRequest(Map<String, dynamic> request) async {
    try {
      await FriendsService.declineFriendRequest(request['fromUserId'], request['toUserId']);
      _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Friend request declined'),
            backgroundColor: context.colors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to decline request: $e')),
        );
      }
    }
  }

  Future<void> _cancelFriendRequest(Map<String, dynamic> request) async {
    try {
      await FriendsService.instance.cancelFriendRequest(request['fromUserId'], request['toUserId']);
      _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Friend request canceled'),
            backgroundColor: context.colors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to cancel request: $e')),
        );
      }
    }
  }

  Future<void> _removeFriend(Map<String, dynamic> friend) async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        await FriendsService.removeFriend(currentUser.uid, friend['id']);
        _loadData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Friend removed'),
              backgroundColor: context.colors.error,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove friend: $e')),
        );
      }
    }
  }

  Widget _buildProfileAvatar(Map<String, dynamic> user, {double radius = 24}) {
    final profileImage = user['profileImage'] ?? '';
    final displayName = user['displayName'] ?? user['username'] ?? 'U';
    
    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.transparent,
      child: ClipOval(
        child: profileImage.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: profileImage,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                placeholder: (context, url) => Container(
                  width: radius * 2,
                  height: radius * 2,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        context.colors.board,
                        context.colors.board,
                      ],
                    ),
                  ),
                  child: Center(
                    child: SizedBox(
                      width: radius * 0.6,
                      height: radius * 0.6,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
                      ),
                    ),
                  ),
                ),
                errorWidget: (context, url, error) => _buildDefaultAvatar(displayName, radius),
              )
            : _buildDefaultAvatar(displayName, radius),
      ),
    );
  }

  Widget _buildDefaultAvatar(String displayName, double radius) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            context.colors.board,
            context.colors.board,
          ],
        ),
      ),
      child: Center(
        child: Text(
          displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U',
          style: TextStyle(
            fontSize: radius * 0.8,
            fontWeight: FontWeight.bold,
            color: context.colors.label,
          ),
        ),
      ),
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
            _buildHeader(theme),
            _buildTabBar(theme),
            if (_selectedTab == 'search') _buildSearchBar(theme),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface),
          ),
          const SizedBox(width: 8),
          Text(
            'Friends',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: _loadData,
            icon: Icon(Icons.refresh, color: theme.colorScheme.onSurface),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: context.colors.shelf,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: context.colors.save,
          borderRadius: BorderRadius.circular(12),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: context.colors.onSave,
        unselectedLabelColor: context.colors.muted,
        tabs: const [
          Tab(text: 'Friends'),
          Tab(text: 'Requests'),
          Tab(text: 'Sent'),
          Tab(text: 'Search'),
        ],
      ),
    );
  }

  Widget _buildSearchBar(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.all(16),
      child: TextField(
        controller: _searchController,
        onChanged: _onSearchChanged,
        decoration: InputDecoration(
          hintText: 'Search users...',
          hintStyle: TextStyle(color: context.colors.muted),
          prefixIcon: Icon(Icons.search, color: context.colors.muted),
          filled: true,
          fillColor: context.colors.shelf,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            borderSide: BorderSide.none,
          ),
        ),
        style: TextStyle(color: context.colors.label),
      ),
    );
  }

  Widget _buildTabContent() {
    switch (_selectedTab) {
      case 'friends':
        return _buildFriendsList();
      case 'requests':
        return _buildRequestsList();
      case 'sent':
        return _buildSentRequestsList();
      case 'search':
        return _buildSearchResults();
      default:
        return _buildFriendsList();
    }
  }

  Widget _buildFriendsList() {
    if (_friends.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.people_outline,
              size: 64,
              color: context.colors.muted,
            ),
            const SizedBox(height: 16),
            Text(
              'No friends yet',
              style: TextStyle(
                fontSize: 18,
                color: context.colors.muted,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Search for users to add as friends',
              style: TextStyle(
                fontSize: 14,
                color: context.colors.muted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _friends.length,
      itemBuilder: (context, index) {
        final friend = _friends[index];
        return _buildFriendCard(friend);
      },
    );
  }

  Widget _buildRequestsList() {
    if (_pendingRequests.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 64,
              color: context.colors.muted,
            ),
            const SizedBox(height: 16),
            Text(
              'No pending requests',
              style: TextStyle(
                fontSize: 18,
                color: context.colors.muted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _pendingRequests.length,
      itemBuilder: (context, index) {
        final request = _pendingRequests[index];
        return _buildRequestCard(request);
      },
    );
  }

  Widget _buildSentRequestsList() {
    if (_sentRequests.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.send_outlined,
              size: 64,
              color: context.colors.muted,
            ),
            const SizedBox(height: 16),
            Text(
              'No sent requests',
              style: TextStyle(
                fontSize: 18,
                color: context.colors.muted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _sentRequests.length,
      itemBuilder: (context, index) {
        final request = _sentRequests[index];
        return _buildSentRequestCard(request);
      },
    );
  }

  Widget _buildSearchResults() {
    if (_isSearching) {
      return Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(context.colors.label),
        ),
      );
    }

    if (_searchController.text.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search,
              size: 64,
              color: context.colors.muted,
            ),
            const SizedBox(height: 16),
            Text(
              'Search for users',
              style: TextStyle(
                fontSize: 18,
                color: context.colors.muted,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Enter a username or email to find friends',
              style: TextStyle(
                fontSize: 14,
                color: context.colors.muted,
              ),
            ),
          ],
        ),
      );
    }

    if (_searchResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search_off,
              size: 64,
              color: context.colors.muted,
            ),
            const SizedBox(height: 16),
            Text(
              'No users found',
              style: TextStyle(
                fontSize: 18,
                color: context.colors.muted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final user = _searchResults[index];
        return _buildUserCard(user);
      },
    );
  }

  Widget _buildFriendCard(Map<String, dynamic> friend) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.shelf,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.ledge),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => UserProfileScreen(userId: friend['id']),
                ),
              );
            },
            child: _buildProfileAvatar(friend),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => UserProfileScreen(userId: friend['id']),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    friend['displayName'] ?? friend['username'] ?? 'Unknown User',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: context.colors.label,
                    ),
                  ),
                  if (friend['username'] != null && friend['username'].toString().isNotEmpty && friend['username'] != friend['displayName']) ...[
                    const SizedBox(height: 4),
                    Text(
                      '@${friend['username']}',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.colors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: context.colors.muted),
            onSelected: (value) {
              if (value == 'remove') {
                _removeFriend(friend);
              } else if (value == 'profile') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => UserProfileScreen(userId: friend['id']),
                  ),
                );
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'profile',
                child: Text('View Profile'),
              ),
              const PopupMenuItem(
                value: 'remove',
                child: Text('Remove Friend'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRequestCard(Map<String, dynamic> request) {
    final senderProfile = request['senderProfile'] ?? {};
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.shelf,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.ledge),
      ),
      child: Row(
        children: [
          _buildProfileAvatar(senderProfile),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  senderProfile['displayName'] ?? senderProfile['username'] ?? 'Unknown User',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.colors.label,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Wants to be friends',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.muted,
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              ElevatedButton(
                onPressed: () => _acceptFriendRequest(request),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.colors.finished,
                  minimumSize: const Size(60, 32),
                ),
                child: const Text('Accept', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => _declineFriendRequest(request),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.colors.error,
                  minimumSize: const Size(60, 32),
                ),
                child: const Text('Decline', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSentRequestCard(Map<String, dynamic> request) {
    final recipientProfile = request['recipientProfile'] ?? {};
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.shelf,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.ledge),
      ),
      child: Row(
        children: [
          _buildProfileAvatar(recipientProfile),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recipientProfile['displayName'] ?? recipientProfile['username'] ?? 'Unknown User',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.colors.label,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Request pending',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.muted,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () => _cancelFriendRequest(request),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.error,
              minimumSize: const Size(60, 32),
            ),
            child: const Text('Cancel', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.shelf,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.ledge),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => UserProfileScreen(userId: user['id']),
                ),
              );
            },
            child: _buildProfileAvatar(user),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => UserProfileScreen(userId: user['id']),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user['displayName'] ?? user['username'] ?? 'Unknown User',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: context.colors.label,
                    ),
                  ),
                  if (user['username'] != null && user['username'].toString().isNotEmpty && user['username'] != user['displayName']) ...[
                    const SizedBox(height: 4),
                    Text(
                      '@${user['username']}',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.colors.muted,
                      ),
                    ),
                  ],
                  if (user['bio'] != null && user['bio'].toString().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      user['bio'],
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ),
          FutureBuilder<FriendshipStatus>(
            future: _getFriendshipStatus(user['id']),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  width: 80,
                  height: 32,
                  child: Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              
              final friendshipStatus = snapshot.data ?? FriendshipStatus.none;
              return _buildFriendshipButton(user, friendshipStatus);
            },
          ),
        ],
      ),
    );
  }

  Future<FriendshipStatus> _getFriendshipStatus(String userId) async {
    final currentUser = FirebaseAuthService().currentUser;
    if (currentUser == null) return FriendshipStatus.none;
    
    return await FriendsService.getFriendshipStatus(currentUser.uid, userId);
  }

  Widget _buildFriendshipButton(Map<String, dynamic> user, FriendshipStatus status) {
    switch (status) {
      case FriendshipStatus.none:
        return ElevatedButton(
          onPressed: () => _sendFriendRequestFromSearch(user['id']),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.save,
            minimumSize: const Size(80, 32),
          ),
          child: const Text('Add Friend', style: TextStyle(fontSize: 12)),
        );
      case FriendshipStatus.friends:
        return ElevatedButton(
          onPressed: null,
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.finished,
            minimumSize: const Size(80, 32),
          ),
          child: const Text('Friends', style: TextStyle(fontSize: 12)),
        );
      case FriendshipStatus.requestSent:
        return ElevatedButton(
          onPressed: null,
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.ledge,
            minimumSize: const Size(80, 32),
          ),
          child: const Text('Pending', style: TextStyle(fontSize: 12)),
        );
      case FriendshipStatus.requestReceived:
        return ElevatedButton(
          onPressed: () => _acceptFriendRequestFromSearch(user['id']),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.finished,
            minimumSize: const Size(80, 32),
          ),
          child: const Text('Accept', style: TextStyle(fontSize: 12)),
        );
      case FriendshipStatus.self:
        return ElevatedButton(
          onPressed: null,
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.ledge,
            minimumSize: const Size(80, 32),
          ),
          child: const Text('You', style: TextStyle(fontSize: 12)),
        );
    }
  }

  Future<void> _sendFriendRequestFromSearch(String userId) async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        await FriendsService.sendFriendRequest(currentUser.uid, userId);
        if (mounted) {
          setState(() {}); // Refresh to update button state
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Friend request sent!'),
              backgroundColor: context.colors.finished,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send friend request: $e'),
            backgroundColor: context.colors.error,
          ),
        );
      }
    }
  }

  Future<void> _acceptFriendRequestFromSearch(String userId) async {
    try {
      final currentUser = FirebaseAuthService().currentUser;
      if (currentUser != null) {
        await FriendsService.acceptFriendRequest(userId, currentUser.uid);
        if (mounted) {
          setState(() {}); // Refresh to update button state
          _loadData(); // Reload friends data
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Friend request accepted!'),
              backgroundColor: context.colors.finished,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to accept friend request: $e'),
            backgroundColor: context.colors.error,
          ),
        );
      }
    }
  }

}


