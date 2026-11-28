import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'profile_screen.dart';
import 'discover_screen.dart';
import 'search_screen.dart';
// Forum functionality disabled - keeping import commented
// import 'forum_screen.dart';
import '../services/update_service.dart';
import '../services/steam_service.dart';
import '../services/event_bus.dart';
import '../widgets/shelf_nav_bar.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => MainScreenState();
}

class MainScreenState extends State<MainScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  late PageController _pageController;
  late AnimationController _animationController;
  String? _libraryPlaylistId;

  List<Widget> get _screens => [
        const HomeScreen(),
        const DiscoverScreen(),
        const SearchScreen(),
        // Forum disabled - keeping code but removing from navigation
        // const ForumScreen(),
        LibraryScreen(initialPlaylistId: _libraryPlaylistId),
        ProfileScreen(userId: FirebaseAuth.instance.currentUser?.uid ?? ''),
      ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );

    // Check for updates after a short delay to let the UI settle
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          UpdateService.instance.checkForUpdatesAndShowDialog(context);
        }
      });
      Future.delayed(const Duration(seconds: 5), _refreshSteam);
    });
    WidgetsBinding.instance.addObserver(this);
  }

  /// Keeps Steam hours current: refreshes on start and when the app comes
  /// back to the foreground, at most every few hours (see SteamService).
  Future<void> _refreshSteam() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted || uid == null) return;
    if (await SteamService.instance.autoSyncIfDue(uid)) {
      EventBus.instance.fire(LibraryUpdatedEvent(userId: uid));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshSteam();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  void switchToTab(int index) {
    _onTabTapped(index);
  }

  void switchToLibraryPlaylist(String playlistId) {
    setState(() {
      _libraryPlaylistId = playlistId;
    });
    _onTabTapped(3); // Switch to library tab (now index 3, forum removed)
  }

  void _onTabTapped(int index) {
    if (_currentIndex == index) {
      return;
    }

    // Clear library playlist ID when switching away from library
    if (_currentIndex == 3 && index != 3) {
      // Library is now index 3
      _libraryPlaylistId = null;
    }

    setState(() => _currentIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
    _animationController.forward().then((_) => _animationController.reverse());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex == 0, // Only allow pop if on home tab
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _currentIndex != 0) {
          _onTabTapped(0); // Navigate to home tab
        }
      },
      child: Scaffold(
        body: PageView(
          controller: _pageController,
          onPageChanged: (index) => setState(() => _currentIndex = index),
          physics: const NeverScrollableScrollPhysics(),
          children: _screens,
        ),
        bottomNavigationBar: ShelfNavBar(
          currentIndex: _currentIndex,
          onSelect: _onTabTapped,
          items: const [
            ShelfNavItem(
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                label: 'Home'),
            ShelfNavItem(
                icon: Icons.explore_outlined,
                activeIcon: Icons.explore,
                label: 'Discover'),
            ShelfNavItem(
                icon: Icons.search,
                activeIcon: Icons.manage_search,
                label: 'Search'),
            // Forum removed from navigation
            ShelfNavItem(
                icon: Icons.bookmarks_outlined,
                activeIcon: Icons.bookmarks,
                label: 'Library'),
            ShelfNavItem(
                icon: Icons.person_outline,
                activeIcon: Icons.person,
                label: 'Profile'),
          ],
        ),
      ),
    );
  }
}
