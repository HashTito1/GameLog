import '../theme/gamelog_type.dart';
import '../widgets/user_avatar.dart';
import 'dart:async';
import 'package:flutter/material.dart';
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
          SnackBar(content: Text("Couldn't load friends. Try again.")),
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
          SnackBar(content: Text("Couldn't search. Check your connection and try again.")),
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
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't accept request. Try again.")),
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
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't decline request. Try again.")),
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
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't cancel request. Try again.")),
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
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't remove friend. Try again.")),
        );
      }
    }
  }

  Widget _buildProfileAvatar(Map<String, dynamic> user, {double radius = 24}) {
    return UserAvatar(
      name: (user['displayName'] ?? user['username'] ?? '?').toString(),
      imageUrl: user['profileImage'] as String?,
      size: radius * 2,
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
            tooltip: 'Back',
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
            tooltip: 'Refresh',
            onPressed: _loadData,
            icon: Icon(Icons.refresh, color: theme.colorScheme.onSurface),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(ThemeData theme) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.board, borderRadius: BorderRadius.circular(GameLogRadius.medium)),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(color: c.ledge, borderRadius: BorderRadius.circular(GameLogRadius.medium - 4)),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: c.label,
        unselectedLabelColor: c.muted,
        labelStyle: const TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontSize: GameLogType.meta, fontWeight: FontWeight.w500),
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
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
                child: const Text('Accept'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _declineFriendRequest(request),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
                child: const Text('Decline'),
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
          OutlinedButton(
            onPressed: () => _cancelFriendRequest(request),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
            child: const Text('Cancel request'),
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
    // One clear action where there is one; plain labels otherwise.
    switch (status) {
      case FriendshipStatus.none:
        return ElevatedButton(
          onPressed: () => _sendFriendRequestFromSearch(user['id']),
          child: const Text('Add friend'),
        );
      case FriendshipStatus.requestReceived:
        return ElevatedButton(
          onPressed: () => _acceptFriendRequestFromSearch(user['id']),
          child: const Text('Accept'),
        );
      case FriendshipStatus.friends:
        return const OutlinedButton(onPressed: null, child: Text('Friends'));
      case FriendshipStatus.requestSent:
        return const OutlinedButton(onPressed: null, child: Text('Requested'));
      case FriendshipStatus.self:
        return const SizedBox.shrink();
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
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Couldn't send friend request. Try again."),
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
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Couldn't accept friend request. Try again."),
          ),
        );
      }
    }
  }

}


