import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../models/game.dart';

/// A game from the person's Steam library, with GameLog's match if there is one.
class SteamGame {
  final int appId;
  final String name;
  final int minutes;
  final int minutes2w;
  final DateTime? lastPlayed;
  final String? igdbId;

  /// Played online with others and never really finished (MMOs, battle
  /// royales, multiplayer-only games). These go on the shelf as Playing.
  final bool online;

  const SteamGame({
    required this.appId,
    required this.name,
    required this.minutes,
    required this.minutes2w,
    required this.lastPlayed,
    required this.igdbId,
    this.online = false,
  });

  factory SteamGame.fromJson(Map<String, dynamic> j) {
    final last = (j['lastPlayed'] as num?)?.toInt() ?? 0;
    return SteamGame(
      appId: (j['appId'] as num).toInt(),
      name: j['name'] as String? ?? 'Unknown game',
      minutes: (j['minutes'] as num?)?.toInt() ?? 0,
      minutes2w: (j['minutes2w'] as num?)?.toInt() ?? 0,
      lastPlayed: last > 0 ? DateTime.fromMillisecondsSinceEpoch(last * 1000) : null,
      igdbId: j['igdbId'] == null ? null : '${j['igdbId']}',
      online: j['online'] == true,
    );
  }

  bool get playedRecently => minutes2w > 0;
  bool get played => minutes > 0;
}

class SteamLibrary {
  final String steamId;
  final String? profileName;
  final String? avatarUrl;
  final bool isPrivate;
  final List<SteamGame> games;

  const SteamLibrary({
    required this.steamId,
    required this.profileName,
    required this.avatarUrl,
    required this.isPrivate,
    required this.games,
  });

  /// Games GameLog recognises, one per GameLog game (the Steam copy with the
  /// most hours wins when several Steam apps are the same game).
  List<SteamGame> get matched {
    final best = <String, SteamGame>{};
    for (final g in games) {
      final id = g.igdbId;
      if (id == null) continue;
      if (!best.containsKey(id) || g.minutes > best[id]!.minutes) best[id] = g;
    }
    return best.values.toList()..sort((a, b) => b.minutes.compareTo(a.minutes));
  }

  int get unmatchedCount => games.where((g) => g.igdbId == null).length;
}

/// The person's saved Steam connection (users/{uid}/private/steam, only they can read it).
class SteamLink {
  final String steamId;
  final String linkToken;
  final String? name;
  final String? avatarUrl;
  final DateTime? lastSync;

  const SteamLink({
    required this.steamId,
    required this.linkToken,
    this.name,
    this.avatarUrl,
    this.lastSync,
  });
}

class SteamException implements Exception {
  final String message;
  const SteamException(this.message);
  @override
  String toString() => message;
}

/// Connects a Steam account through GameLog's Worker and imports its games.
class SteamService {
  static const String _baseUrl = 'https://gamelog-igdb.gamelogigdb.workers.dev';
  static const String callbackScheme = 'gamelog';

  static final SteamService instance = SteamService._();
  SteamService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Steam sign-in returns to the app through a gamelog:// link, which only
  /// the phone apps can receive.
  static bool get isSupported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  DocumentReference<Map<String, dynamic>> _linkRef(String uid) =>
      _db.collection('users').doc(uid).collection('private').doc('steam');

  Future<Map<String, String>> _headers() async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw const SteamException('Sign in to connect Steam.');
    return {'Authorization': 'Bearer $token', 'Content-Type': 'application/json', 'Accept': 'application/json'};
  }

  Future<Map<String, dynamic>> _post(String path, [Map<String, dynamic>? body]) async {
    final http.Response res;
    try {
      res = await http
          .post(Uri.parse('$_baseUrl/$path'), headers: await _headers(), body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 60));
    } on SteamException {
      rethrow;
    } catch (_) {
      throw const SteamException("Couldn't reach GameLog's server. Check your connection and try again.");
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      data = {};
    }
    if (res.statusCode != 200) {
      throw SteamException(data['error'] as String? ?? 'Something went wrong (error ${res.statusCode}). Try again.');
    }
    return data;
  }

  Future<SteamLink?> getLink(String uid) async {
    final doc = await _linkRef(uid).get();
    final d = doc.data();
    if (d == null || d['steamId'] == null || d['linkToken'] == null) return null;
    return SteamLink(
      steamId: d['steamId'] as String,
      linkToken: d['linkToken'] as String,
      name: d['name'] as String?,
      avatarUrl: d['avatar'] as String?,
      lastSync: (d['lastSyncAt'] as num?) == null ? null : DateTime.fromMillisecondsSinceEpoch((d['lastSyncAt'] as num).toInt()),
    );
  }

  /// Opens Steam's sign-in page and saves the connection when it succeeds.
  /// Returns null if the person closed the sign-in page.
  Future<SteamLink?> connect(String uid) async {
    final start = await _post('steam/start');
    final String result;
    try {
      result = await FlutterWebAuth2.authenticate(url: start['url'] as String, callbackUrlScheme: callbackScheme);
    } catch (e) {
      // Closing the browser or Auth Tab ends up here.
      debugPrint('Steam sign-in ended: $e');
      return null;
    }
    final params = Uri.parse(result).queryParameters;
    if (params['error'] != null) throw SteamException(params['error']!);
    final token = params['token'];
    final steamId = params['steamId'];
    if (token == null || steamId == null) throw const SteamException("Steam sign-in didn't finish. Try again.");

    await _linkRef(uid).set({
      'steamId': steamId,
      'linkToken': token,
      'linkedAt': DateTime.now().millisecondsSinceEpoch,
    });
    return SteamLink(steamId: steamId, linkToken: token);
  }

  Future<void> disconnect(String uid) => _linkRef(uid).delete();

  /// Loads the linked Steam library, with hours and GameLog matches.
  Future<SteamLibrary> fetchLibrary(String uid, SteamLink link) async {
    final data = await _post('steam/library', {'linkToken': link.linkToken});
    final profile = data['profile'] as Map<String, dynamic>?;
    final lib = SteamLibrary(
      steamId: data['steamId'] as String,
      profileName: profile?['name'] as String?,
      avatarUrl: profile?['avatar'] as String?,
      isPrivate: data['private'] == true,
      games: (data['games'] as List<dynamic>? ?? [])
          .map((g) => SteamGame.fromJson(g as Map<String, dynamic>))
          .toList(),
    );
    // Keep the shown name and picture current.
    await _linkRef(uid).set({
      'name': lib.profileName,
      'avatar': lib.avatarUrl,
    }, SetOptions(merge: true));
    return lib;
  }

  static Map<String, dynamic> _steamFields(SteamGame s, int now) => {
        'steamAppId': s.appId,
        'steamMinutes': s.minutes,
        'steamMinutes2w': s.minutes2w,
        'steamLastPlayed': s.lastPlayed?.millisecondsSinceEpoch,
        'steamSyncedAt': now,
      };

  /// GameLog game IDs already on the person's shelf.
  Future<Set<String>> libraryGameIds(String uid) async {
    final snap = await _db.collection('users').doc(uid).collection('library').get();
    return snap.docs.map((d) => d.id).toSet();
  }

  /// Adds the chosen games to the library with the given statuses and their
  /// Steam hours. Games already on the shelf only get their hours updated:
  /// their status, rating and review stay as they are.
  Future<int> importGames(String uid, List<({SteamGame steam, Game game, String status})> picks) async {
    final existing = await libraryGameIds(uid);
    final now = DateTime.now().millisecondsSinceEpoch;
    final writes = <(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)>[];

    for (final p in picks) {
      final g = p.game;
      final entryId = '${uid}_${g.id}';
      final base = <String, dynamic>{
        'id': entryId,
        'userId': uid,
        'gameId': g.id,
        ..._steamFields(p.steam, now),
      };
      final data = existing.contains(g.id)
          ? base
          : {
              ...base,
              'gameTitle': g.title,
              'gameCoverImage': g.coverImage,
              'gameDeveloper': g.developer,
              'gameReleaseDate': g.releaseDate,
              'gameGenres': g.genres,
              'gamePlatforms': g.platforms,
              'status': p.status,
              'userRating': 0.0,
              'dateAdded': now,
              'dateUpdated': now,
            };
      writes.add((_db.collection('users').doc(uid).collection('library').doc(g.id), data));
      writes.add((_db.collection('user_library').doc(entryId), data));
    }
    await _commit(writes);
    await _linkRef(uid).set({'lastSyncAt': now}, SetOptions(merge: true));
    return picks.length;
  }

  /// Refreshes Steam hours on games already on the shelf. Returns how many changed.
  Future<int> syncHours(String uid, SteamLink link) async {
    final lib = await fetchLibrary(uid, link);
    if (lib.isPrivate) {
      throw const SteamException('Your Steam game details are private, so GameLog can\'t read your hours.');
    }
    final existing = await libraryGameIds(uid);
    final now = DateTime.now().millisecondsSinceEpoch;
    final writes = <(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)>[];
    for (final s in lib.matched) {
      final id = s.igdbId!;
      if (!existing.contains(id)) continue;
      final data = {'id': '${uid}_$id', 'userId': uid, 'gameId': id, ..._steamFields(s, now)};
      writes.add((_db.collection('users').doc(uid).collection('library').doc(id), data));
      writes.add((_db.collection('user_library').doc('${uid}_$id'), data));
    }
    await _commit(writes);
    await _linkRef(uid).set({'lastSyncAt': now}, SetOptions(merge: true));
    return writes.length ~/ 2;
  }

  /// How often hours refresh on their own while the app is in use.
  static const autoSyncEvery = Duration(hours: 3);
  bool _autoSyncRunning = false;

  /// Refreshes Steam hours quietly if Steam is connected and the last update
  /// is older than [autoSyncEvery]. Safe to call often (app start, resume).
  /// Returns true if hours were updated.
  Future<bool> autoSyncIfDue(String uid) async {
    if (!isSupported || _autoSyncRunning) return false;
    _autoSyncRunning = true;
    try {
      final link = await getLink(uid);
      if (link == null) return false;
      final last = link.lastSync;
      if (last != null && DateTime.now().difference(last) < autoSyncEvery) return false;
      await syncHours(uid, link);
      return true;
    } catch (e) {
      debugPrint('Steam auto-update skipped: $e'); // try again next time
      return false;
    } finally {
      _autoSyncRunning = false;
    }
  }

  Future<void> _commit(List<(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)> writes) async {
    // Firestore allows 500 writes per batch.
    for (var i = 0; i < writes.length; i += 400) {
      final batch = _db.batch();
      for (final (ref, data) in writes.skip(i).take(400)) {
        batch.set(ref, data, SetOptions(merge: true));
      }
      await batch.commit();
    }
  }
}

/// "12.5 h", "45 min" or "Not played".
String formatPlaytime(int minutes) {
  if (minutes <= 0) return 'Not played';
  if (minutes < 60) return '$minutes min';
  final hours = minutes / 60;
  return hours >= 100 ? '${hours.round()} h' : '${hours.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')} h';
}
