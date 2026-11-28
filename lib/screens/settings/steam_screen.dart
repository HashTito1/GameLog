import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../models/game.dart';
import '../../services/event_bus.dart';
import '../../services/igdb_service.dart';
import '../../services/steam_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import '../../widgets/cover_card.dart';
import '../game_detail/game_sections.dart' show statusLabel, statusIcon, libraryStatuses;

String? get _uid => FirebaseAuth.instance.currentUser?.uid;

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

/// Settings › Steam: connect an account, import games, update hours.
class SteamScreen extends StatefulWidget {
  const SteamScreen({super.key});

  @override
  State<SteamScreen> createState() => _SteamScreenState();
}

class _SteamScreenState extends State<SteamScreen> {
  final _steam = SteamService.instance;
  SteamLink? _link;
  bool _loading = true;
  String? _busy; // what's running: 'connect', 'sync', 'disconnect'

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final link = await _steam.getLink(uid);
      if (mounted) setState(() => _link = link);
    } catch (e) {
      if (mounted) _toast(context, "Couldn't load your Steam connection. Try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(String what, Future<void> Function(String uid) action) async {
    final uid = _uid;
    if (uid == null || _busy != null) return;
    setState(() => _busy = what);
    try {
      await action(uid);
    } on SteamException catch (e) {
      if (mounted) _toast(context, e.message);
    } catch (e) {
      debugPrint('Steam $what failed: $e');
      if (mounted) _toast(context, 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _connect() => _run('connect', (uid) async {
        final link = await _steam.connect(uid);
        if (link == null || !mounted) return;
        setState(() => _link = link);
        _openImport();
      });

  Future<void> _sync() => _run('sync', (uid) async {
        final n = await _steam.syncHours(uid, _link!);
        EventBus.instance.fire(LibraryUpdatedEvent(userId: uid));
        await _load();
        if (mounted) _toast(context, n == 0 ? 'No Steam games on your shelf yet.' : 'Updated hours for $n ${n == 1 ? 'game' : 'games'}.');
      });

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect Steam?'),
        content: const Text(
            'GameLog stops reading your Steam library. Games you imported stay on your shelf with the hours from the last update.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (ok != true) return;
    await _run('disconnect', (uid) async {
      await _steam.disconnect(uid);
      if (mounted) setState(() => _link = null);
    });
  }

  Future<void> _openImport() async {
    final link = _link;
    if (link == null) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => SteamImportScreen(link: link)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Steam')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(GameLogSpace.gutter),
              children: [
                if (!SteamService.isSupported)
                  const _Note(
                    icon: Icons.phone_iphone,
                    text: 'Connecting Steam works in the GameLog app on Android and iPhone.',
                  )
                else if (_link == null) ...[
                  Text('Bring in your Steam games', style: GameLogType.titleStyle(c.label)),
                  const SizedBox(height: GameLogSpace.s),
                  Text(
                    'Connect your Steam account to add the games you own to your shelf, with the hours you\'ve played. '
                    'You sign in on Steam\'s own page, so GameLog never sees your password.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: GameLogSpace.xl),
                  FilledButton.icon(
                    onPressed: _busy == null ? _connect : null,
                    icon: _busy == 'connect'
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.link),
                    label: const Text('Connect Steam'),
                  ),
                  const SizedBox(height: GameLogSpace.xl),
                  const _Note(
                    icon: Icons.visibility_outlined,
                    text: 'Your Steam profile\'s "Game details" must be Public for GameLog to see your games. '
                        'You can change this on Steam under Edit Profile › Privacy Settings.',
                  ),
                ] else ...[
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(GameLogRadius.small),
                        child: _link!.avatarUrl == null
                            ? Container(width: 48, height: 48, color: c.board, child: Icon(Icons.person, color: c.muted))
                            : CachedNetworkImage(imageUrl: _link!.avatarUrl!, width: 48, height: 48),
                      ),
                      const SizedBox(width: GameLogSpace.m),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_link!.name ?? 'Steam account', style: GameLogType.titleStyle(c.label)),
                            Text(
                              _link!.lastSync == null ? 'Connected' : 'Hours updated ${_ago(_link!.lastSync!)}',
                              style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GameLogSpace.xl),
                  FilledButton.icon(
                    onPressed: _busy == null ? _openImport : null,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Import games'),
                  ),
                  const SizedBox(height: GameLogSpace.m),
                  OutlinedButton.icon(
                    onPressed: _busy == null ? _sync : null,
                    icon: _busy == 'sync'
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync),
                    label: const Text('Update hours'),
                  ),
                  const SizedBox(height: GameLogSpace.s),
                  Text(
                    'Hours also update on their own every few hours while you use GameLog. '
                    'Statuses and ratings never change.',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: GameLogSpace.xxl),
                  TextButton(
                    onPressed: _busy == null ? _disconnect : null,
                    style: TextButton.styleFrom(foregroundColor: c.error),
                    child: const Text('Disconnect Steam'),
                  ),
                ],
              ],
            ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(GameLogSpace.m),
      decoration: BoxDecoration(color: c.board, borderRadius: BorderRadius.circular(GameLogRadius.medium)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: c.muted),
          const SizedBox(width: GameLogSpace.m),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.label))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Import
// ---------------------------------------------------------------------------

class _Row {
  _Row(this.steam, this.game, this.status, {required this.selected});
  final SteamGame steam;
  final Game game;
  String status;
  bool selected;
}

/// Lists the Steam games GameLog recognises and adds the chosen ones.
class SteamImportScreen extends StatefulWidget {
  const SteamImportScreen({super.key, required this.link});
  final SteamLink link;

  @override
  State<SteamImportScreen> createState() => _SteamImportScreenState();
}

class _SteamImportScreenState extends State<SteamImportScreen> {
  final _steam = SteamService.instance;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _private = false;
  int _unmatched = 0;
  List<_Row> _online = [], _recent = [], _played = [], _unplayed = [], _onShelf = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _private = false;
    });
    try {
      final lib = await _steam.fetchLibrary(uid, widget.link);
      if (lib.isPrivate) {
        setState(() => _private = true);
        return;
      }
      final matched = lib.matched;
      final onShelf = await _steam.libraryGameIds(uid);
      final games = {for (final g in await IGDBService.instance.getGamesByIds(matched.map((m) => m.igdbId!).toList())) g.id: g};

      final online = <_Row>[], recent = <_Row>[], played = <_Row>[], unplayed = <_Row>[], shelf = <_Row>[];
      for (final s in matched) {
        final game = games[s.igdbId];
        if (game == null) continue;
        if (onShelf.contains(game.id)) {
          shelf.add(_Row(s, game, '', selected: true));
        } else if (s.online && s.played) {
          online.add(_Row(s, game, 'playing', selected: true));
        } else if (s.playedRecently) {
          recent.add(_Row(s, game, 'playing', selected: true));
        } else if (s.played) {
          played.add(_Row(s, game, 'completed', selected: true));
        } else {
          unplayed.add(_Row(s, game, 'backlog', selected: false));
        }
      }
      setState(() {
        _online = online;
        _recent = recent;
        _played = played;
        _unplayed = unplayed;
        _onShelf = shelf;
        _unmatched = lib.games.length - matched.length;
      });
    } on SteamException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      debugPrint('Steam import load failed: $e');
      setState(() => _error = "Couldn't load your Steam games. Try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _newCount => [..._online, ..._recent, ..._played, ..._unplayed].where((r) => r.selected).length;

  Future<void> _import() async {
    final uid = _uid;
    if (uid == null) return;
    final picks = [
      for (final r in [..._online, ..._recent, ..._played, ..._unplayed])
        if (r.selected) (steam: r.steam, game: r.game, status: r.status),
      for (final r in _onShelf) (steam: r.steam, game: r.game, status: ''),
    ];
    if (picks.isEmpty) return;
    setState(() => _saving = true);
    try {
      await _steam.importGames(uid, picks);
      EventBus.instance.fire(LibraryUpdatedEvent(userId: uid));
      if (!mounted) return;
      final added = _newCount;
      _toast(
        context,
        added == 0
            ? 'Updated hours for ${_onShelf.length} ${_onShelf.length == 1 ? 'game' : 'games'}.'
            : 'Added $added ${added == 1 ? 'game' : 'games'} to your shelf.',
      );
      Navigator.pop(context);
    } catch (e) {
      debugPrint('Steam import failed: $e');
      if (mounted) _toast(context, "Couldn't save your games. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: c.muted);

    Widget body;
    if (_loading) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: GameLogSpace.l),
          Text('Reading your Steam library…', style: muted),
        ]),
      );
    } else if (_private) {
      body = ListView(padding: const EdgeInsets.all(GameLogSpace.gutter), children: [
        Text('Your Steam games are hidden', style: GameLogType.titleStyle(c.label)),
        const SizedBox(height: GameLogSpace.s),
        Text(
          'Steam only shares your games and hours when your profile\'s "Game details" are Public. To change it:',
          style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
        ),
        const SizedBox(height: GameLogSpace.m),
        for (final (i, step) in [
          'Open Steam and go to your profile.',
          'Tap Edit Profile, then Privacy Settings.',
          'Set "Game details" to Public. Leave "Always keep my total playtime private" unticked.',
          'Come back here and tap Try again. Steam can take a few minutes to update.',
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: GameLogSpace.s),
            child: Text('${i + 1}. $step', style: theme.textTheme.bodyMedium?.copyWith(color: c.label)),
          ),
        const SizedBox(height: GameLogSpace.l),
        FilledButton(onPressed: _load, child: const Text('Try again')),
      ]);
    } else if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(GameLogSpace.gutter),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: c.label)),
            const SizedBox(height: GameLogSpace.l),
            FilledButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );
    } else if (_online.isEmpty && _recent.isEmpty && _played.isEmpty && _unplayed.isEmpty && _onShelf.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(GameLogSpace.gutter),
          child: Text(
            _unmatched > 0
                ? "None of your $_unmatched Steam items matched a game in GameLog's catalogue."
                : 'Your Steam library is empty.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
      );
    } else {
      body = CustomScrollView(slivers: [
        _section('Online games', _online),
        _section('Played in the last 2 weeks', _recent),
        _section('Played before', _played),
        _section('Never played', _unplayed),
        _section('Already on your shelf', _onShelf, onShelf: true),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.l, GameLogSpace.gutter, 100),
            child: Text(
              _unmatched == 0
                  ? 'Everything in your Steam library matched.'
                  : '$_unmatched Steam ${_unmatched == 1 ? 'item isn\'t' : 'items aren\'t'} listed, usually tools, soundtracks, demos or games GameLog doesn\'t know yet.',
              style: muted,
            ),
          ),
        ),
      ]);
    }

    final showBar = !_loading && !_private && _error == null && (_newCount > 0 || _onShelf.isNotEmpty);
    return Scaffold(
      appBar: AppBar(title: const Text('Import from Steam')),
      body: body,
      bottomNavigationBar: showBar
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.s, GameLogSpace.gutter, GameLogSpace.m),
                child: FilledButton(
                  onPressed: _saving ? null : _import,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_newCount == 0
                          ? 'Update hours'
                          : 'Add $_newCount ${_newCount == 1 ? 'game' : 'games'}'),
                ),
              ),
            )
          : null,
    );
  }

  Widget _section(String title, List<_Row> rows, {bool onShelf = false}) {
    if (rows.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final c = context.colors;
    final allOn = rows.every((r) => r.selected);
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GameLogSpace.gutter, GameLogSpace.xl, GameLogSpace.s, GameLogSpace.xs),
          child: Row(children: [
            Expanded(child: Text('$title (${rows.length})', style: GameLogType.titleStyle(c.label).copyWith(fontSize: GameLogType.body))),
            if (onShelf)
              Text('Hours update', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.muted))
            else ...[
              PopupMenuButton<String>(
                tooltip: 'Set all in this group',
                icon: Icon(Icons.tune, color: c.muted, size: 20),
                onSelected: (s) => setState(() {
                  for (final r in rows) {
                    r.status = s;
                  }
                }),
                itemBuilder: (_) => [
                  for (final s in libraryStatuses) PopupMenuItem(value: s, child: Text('Set all to ${statusLabel(s)}')),
                ],
              ),
              TextButton(
                onPressed: () => setState(() {
                  for (final r in rows) {
                    r.selected = !allOn;
                  }
                }),
                child: Text(allOn ? 'None' : 'All'),
              ),
            ],
          ]),
        ),
      ),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (_, i) => _tile(rows[i], onShelf),
      ),
    ]);
  }

  Widget _tile(_Row r, bool onShelf) {
    final c = context.colors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: onShelf ? null : () => setState(() => r.selected = !r.selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.gutter, vertical: GameLogSpace.xs),
        child: Row(children: [
          if (!onShelf)
            Checkbox(value: r.selected, onChanged: (v) => setState(() => r.selected = v ?? false)),
          ClipRRect(
            borderRadius: BorderRadius.circular(GameLogRadius.small),
            child: GameCover(url: r.game.coverImage, width: 40, height: 53),
          ),
          const SizedBox(width: GameLogSpace.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.game.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: c.label)),
              Text(formatPlaytime(r.steam.minutes), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
            ]),
          ),
          if (!onShelf)
            PopupMenuButton<String>(
              tooltip: 'Choose where it goes',
              enabled: r.selected,
              onSelected: (s) => setState(() => r.status = s),
              itemBuilder: (_) => [
                for (final s in libraryStatuses)
                  PopupMenuItem(value: s, child: Row(children: [Icon(statusIcon(s), size: 18), const SizedBox(width: 8), Text(statusLabel(s))])),
              ],
              child: Opacity(
                opacity: r.selected ? 1 : 0.4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.s, vertical: GameLogSpace.s),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(statusIcon(r.status), size: 16, color: c.label),
                    const SizedBox(width: 4),
                    Text(statusLabel(r.status), style: theme.textTheme.bodySmall?.copyWith(color: c.label)),
                    Icon(Icons.arrow_drop_down, size: 18, color: c.muted),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
