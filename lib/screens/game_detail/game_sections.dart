import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/game.dart';
import '../../services/event_bus.dart';
import '../../services/firebase_auth_service.dart';
import '../../services/library_service.dart';
import '../../services/rating_service.dart';
import '../../services/steam_service.dart' show formatPlaytime;
import '../../services/user_data_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';

// Self-contained parts of the game page. Each one loads its own data, shows
// its own loading state, and refreshes itself when an event says its data
// changed, so an action in one part never reloads the whole page.

const libraryStatuses = <String>['playing', 'completed', 'backlog', 'dropped'];

const _statusLabel = {
  'playing': 'Playing',
  'completed': 'Completed',
  'backlog': 'Backlog',
  'dropped': 'Dropped',
};

const _statusHint = {
  'playing': 'You are playing it now',
  'completed': 'You finished it',
  'backlog': 'You want to play it later',
  'dropped': 'You stopped playing it',
};

const _statusIcon = {
  'playing': Icons.play_circle_outline,
  'completed': Icons.check_circle_outline,
  'backlog': Icons.bookmark_border,
  'dropped': Icons.cancel_outlined,
};

String statusLabel(String status) => _statusLabel[status] ?? status;
IconData statusIcon(String status) => _statusIcon[status] ?? Icons.bookmark_border;

/// Old entries used other names for the same statuses.
String? normalizeStatus(String? s) {
  switch (s) {
    case null:
      return null;
    case 'want_to_play':
    case 'planToPlay':
      return 'backlog';
    case 'rated':
      return 'completed';
    default:
      return s;
  }
}

/// The sheet for choosing where a game goes. Returns the chosen status,
/// 'remove' to take it off the shelf, or null if dismissed.
Future<String?> showLibrarySheet(BuildContext context, {required String gameTitle, String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final c = context.colors;
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, 0, GameLogSpace.gutter, GameLogSpace.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(current == null ? 'Add to your shelf' : 'Move on your shelf', style: text.titleLarge),
              const SizedBox(height: 2),
              Text(gameTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
              const SizedBox(height: GameLogSpace.l),
              for (final s in libraryStatuses) ...[
                _StatusOption(
                  status: s,
                  selected: current == s,
                  onTap: () => Navigator.of(context).pop(s),
                ),
                const SizedBox(height: GameLogSpace.s),
              ],
              if (current != null) ...[
                const SizedBox(height: GameLogSpace.xs),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).pop('remove'),
                  style: TextButton.styleFrom(foregroundColor: c.error),
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  label: const Text('Remove from shelf'),
                ),
                Text(
                  'Your rating and review stay.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: GameLogType.label + 1, color: c.muted),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _StatusOption extends StatelessWidget {
  const _StatusOption({required this.status, required this.selected, required this.onTap});

  final String status;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = c.forStatus(status);
    return Semantics(
      button: true,
      selected: selected,
      label: '${statusLabel(status)}. ${_statusHint[status]}${selected ? ', current' : ''}',
      excludeSemantics: true,
      child: Material(
        color: selected ? color.withValues(alpha: 0.12) : c.shelf,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          side: BorderSide(color: selected ? color : c.ledge, width: selected ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.l, vertical: GameLogSpace.m),
            child: Row(
              children: [
                Icon(statusIcon(status), color: color, size: 24),
                const SizedBox(width: GameLogSpace.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        statusLabel(status),
                        style: TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w700, color: c.label),
                      ),
                      Text(_statusHint[status]!, style: TextStyle(fontSize: GameLogType.meta, color: c.muted)),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

/// The library button. Loads the game's status for the signed-in user,
/// saves changes itself with a spinner in the button, and tells the rest of
/// the app through [LibraryStatusChangedEvent].
class LibraryStatusButton extends StatefulWidget {
  const LibraryStatusButton({super.key, required this.game});

  final Game game;

  @override
  State<LibraryStatusButton> createState() => _LibraryStatusButtonState();
}

class _LibraryStatusButtonState extends State<LibraryStatusButton> {
  String? _status;
  int _steamMinutes = 0;
  DateTime? _steamLastPlayed;
  bool _loading = true;
  bool _saving = false;
  StreamSubscription? _sub;

  String? get _uid => FirebaseAuthService().currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _load();
    // Rating a game can also place it on the shelf.
    _sub = EventBus().on<LibraryStatusChangedEvent>().listen((e) {
      if (e.gameId == widget.game.id && e.userId == _uid && mounted && e.status != _status) {
        setState(() => _status = e.status);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) {
      setState(() => _loading = false);
      return;
    }
    final entry = await LibraryService.instance.getGameFromLibrary(uid, widget.game.id);
    if (!mounted) return;
    setState(() {
      _status = normalizeStatus(entry?['status'] as String?);
      _steamMinutes = ((entry?['steamMinutes'] ?? 0) as num).toInt();
      final last = entry?['steamLastPlayed'] as num?;
      _steamLastPlayed = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last.toInt());
      _loading = false;
    });
  }

  Future<void> _choose() async {
    final uid = _uid;
    if (uid == null || _saving) return;
    final picked = await showLibrarySheet(context, gameTitle: widget.game.title, current: _status);
    if (picked == null || picked == _status || !mounted) return;

    final previous = _status;
    final next = picked == 'remove' ? null : picked;
    HapticFeedback.selectionClick();
    setState(() {
      _saving = true;
      _status = next; // show the change straight away
      if (next == null) _steamMinutes = 0;
    });
    try {
      if (next == null) {
        await LibraryService.instance.removeLibraryEntry(uid, widget.game.id);
      } else {
        await LibraryService.instance.setLibraryStatus(userId: uid, game: widget.game, status: next);
      }
      EventBus().fire(LibraryStatusChangedEvent(userId: uid, gameId: widget.game.id, status: next));
      EventBus().fire(LibraryUpdatedEvent(userId: uid));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(next == null ? 'Removed from your shelf' : 'Moved to ${statusLabel(next)}'),
        ));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = previous); // put it back
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Couldn't update your shelf. Check your connection and try again."),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final status = _status;
    final busy = _loading || _saving;

    Widget leading(Color color, IconData icon) => SizedBox(
          width: 22,
          height: 22,
          child: busy
              ? CircularProgressIndicator(strokeWidth: 2, color: color)
              : Icon(icon, color: color, size: 22),
        );

    final button = SizedBox(
      width: double.infinity,
      height: 52,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: status == null
            ? ElevatedButton(
                key: const ValueKey('add'),
                onPressed: busy ? null : _choose,
                style: ElevatedButton.styleFrom(
                  disabledBackgroundColor: c.save.withValues(alpha: 0.7),
                  disabledForegroundColor: c.onSave,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    leading(c.onSave, Icons.add),
                    const SizedBox(width: GameLogSpace.s),
                    const Text('Add to shelf'),
                  ],
                ),
              )
            : OutlinedButton(
                key: const ValueKey('status'),
                onPressed: busy ? null : _choose,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: c.forStatus(status)),
                  disabledForegroundColor: c.label,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    leading(c.forStatus(status), statusIcon(status)),
                    const SizedBox(width: GameLogSpace.s),
                    Text(
                      'On your shelf: ${statusLabel(status)}',
                      style: const TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.expand_more, size: 20),
                  ],
                ),
              ),
      ),
    );
    if (_steamMinutes <= 0) return button;
    final last = _steamLastPlayed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        button,
        const SizedBox(height: GameLogSpace.s),
        Row(
          children: [
            Icon(Icons.schedule, size: 16, color: c.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                [
                  '${formatPlaytime(_steamMinutes)} on Steam',
                  if (last != null) 'last played ${_shortDate(last)}',
                ].join(' · '),
                style: TextStyle(fontSize: GameLogType.meta, color: c.muted),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _shortDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days days ago';
  return d.year == now.year ? '${d.day} ${months[d.month - 1]}' : '${d.day} ${months[d.month - 1]} ${d.year}';
}

// ---------------------------------------------------------------------------

/// Heart button for the user's favorite game. Loads and saves on its own.
class FavoriteButton extends StatefulWidget {
  const FavoriteButton({super.key, required this.game});

  final Game game;

  @override
  State<FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<FavoriteButton> {
  bool _favorite = false;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = FirebaseAuthService().currentUser?.uid;
    if (uid != null) {
      try {
        final profile = await UserDataService.getUserProfile(uid);
        final fav = profile?['favoriteGame'] as Map<String, dynamic>?;
        _favorite = fav?['gameId'] == widget.game.id;
      } catch (_) {}
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggle() async {
    final uid = FirebaseAuthService().currentUser?.uid;
    if (uid == null || _busy) return;
    final next = !_favorite;
    HapticFeedback.selectionClick();
    setState(() {
      _busy = true;
      _favorite = next;
    });
    try {
      await UserDataService.saveUserProfile(uid, {
        'favoriteGame': next
            ? {
                'gameId': widget.game.id,
                'gameName': widget.game.title,
                'gameImage': widget.game.coverImage,
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              }
            : null,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(next ? '${widget.game.title} is now your favorite' : 'Removed from favorites'),
        ));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _favorite = !next);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Couldn't update your favorite. Try again."),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: IconButton(
        onPressed: _busy ? null : _toggle,
        tooltip: _favorite ? 'Remove from favorites' : 'Make this your favorite',
        style: IconButton.styleFrom(
          backgroundColor: c.board.withValues(alpha: 0.85),
          disabledBackgroundColor: c.board.withValues(alpha: 0.85),
        ),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
          child: Icon(
            _favorite ? Icons.favorite : Icons.favorite_border,
            key: ValueKey(_favorite),
            color: _favorite ? c.save : c.label,
            size: 22,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

/// The numbers under the title: GameLog rating and count (from public
/// ratings) and the IGDB score. Refreshes when anyone's rating of this game
/// is saved or removed in the app.
class GameStatsStrip extends StatefulWidget {
  const GameStatsStrip({super.key, required this.game});

  final Game game;

  @override
  State<GameStatsStrip> createState() => _GameStatsStripState();
}

class _GameStatsStripState extends State<GameStatsStrip> {
  double? _average;
  int? _count;
  final _subs = <StreamSubscription>[];

  @override
  void initState() {
    super.initState();
    _load();
    _subs.add(EventBus().on<RatingSubmittedEvent>().listen((e) {
      if (e.gameId == widget.game.id) _load();
    }));
    _subs.add(EventBus().on<RatingDeletedEvent>().listen((e) {
      if (e.gameId == widget.game.id) _load();
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      RatingService.clearAllCache();
      final ratings = await RatingService.instance.getGameRatings(widget.game.id, limit: 200);
      final values = ratings.map((r) => r.rating).where((r) => r > 0).toList();
      if (!mounted) return;
      setState(() {
        _count = values.length;
        _average = values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;
      });
    } catch (_) {
      if (mounted) setState(() => _count ??= 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final igdb = widget.game.averageRating;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: GameLogSpace.m),
      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: c.ledge))),
      child: IntrinsicHeight(
        child: Row(
          children: [
            _stat(
              _count == null ? null : ((_average ?? 0) > 0 ? _average!.toStringAsFixed(1) : '–'),
              'GameLog rating',
              star: (_average ?? 0) > 0,
            ),
            VerticalDivider(color: c.ledge, width: 1),
            _stat(_count?.toString(), _count == 1 ? 'Rating' : 'Ratings'),
            VerticalDivider(color: c.ledge, width: 1),
            _stat(igdb > 0 ? igdb.toStringAsFixed(1) : '–', 'IGDB rating'),
          ],
        ),
      ),
    );
  }

  /// null value = still loading.
  Widget _stat(String? value, String label, {bool star = false}) {
    final c = context.colors;
    return Expanded(
      child: Semantics(
        label: value == null ? '$label: loading' : '$label: $value',
        excludeSemantics: true,
        child: Column(
          children: [
            SizedBox(
              height: 28,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: value == null
                    ? Container(
                        key: const ValueKey('loading'),
                        width: 34,
                        height: 18,
                        margin: const EdgeInsets.only(top: 5),
                        decoration: BoxDecoration(color: c.board, borderRadius: BorderRadius.circular(4)),
                      )
                    : Row(
                        key: ValueKey(value),
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (star) ...[Icon(Icons.star_rounded, color: c.save, size: 18), const SizedBox(width: 2)],
                          Text(value, style: GameLogType.displayStyle(c.label).copyWith(fontSize: 24)),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: GameLogType.label, color: c.muted)),
          ],
        ),
      ),
    );
  }
}
