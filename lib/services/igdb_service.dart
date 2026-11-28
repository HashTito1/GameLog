import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../models/game.dart';
import 'cache_service.dart';
import 'content_filter_service.dart';

class IGDBService {
  // IGDB is reached through GameLog's own Cloudflare Worker (igdb-proxy/),
  // which holds the Twitch client secret and renews the IGDB token itself.
  // Nothing secret ships in the app. `npx wrangler deploy` prints this URL.
  static const String _baseUrl = 'https://gamelog-igdb.gamelogigdb.workers.dev';

  // The proxy only needs a signed-in user.
  static bool get isConfigured => true;

  // Singleton pattern
  static final IGDBService _instance = IGDBService._internal();
  factory IGDBService() => _instance;
  IGDBService._internal();
  static IGDBService get instance => _instance;
  
  /// Headers for the proxy: the signed-in user's Firebase ID token.
  /// The token is cached by Firebase and refreshed automatically.
  static Future<Map<String, String>> _authHeaders() async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      'Content-Type': 'text/plain',
    };
  }

  // Search games with filters and caching
  /// Searches IGDB by name and/or filters.
  ///
  /// [platformIds] are IGDB platform IDs. [yearFrom]/[yearTo] limit the first
  /// release year, [minRating]/[maxRating] the 0–100 critic+user rating
  /// (games without a rating are kept unless [minRating] is above 0).
  /// [ordering]: 'relevance', 'popular', 'newest', 'rating', 'name', '-name'.
  /// With a name, IGDB returns matches by relevance; other orderings are then
  /// applied to those matches.
  Future<List<Game>> searchGames(
    String query, {
    int limit = 20,
    List<String>? genres,
    List<int>? platformIds,
    String? ordering,
    int? yearFrom,
    int? yearTo,
    double? minRating,
    double? maxRating,
    bool includeAdultContent = false,
  }) async {
    final q = query.trim().replaceAll('"', '').replaceAll(r'\', '');
    final cacheKey = [
      'igdb_search2', q, genres?.join(','), platformIds?.join(','), ordering,
      yearFrom, yearTo, minRating, maxRating, includeAdultContent,
    ].join('_');
    final cachedGames = await CacheService.getCachedGameList(cacheKey);
    if (cachedGames != null && cachedGames.isNotEmpty) {
      return cachedGames.take(limit).toList();
    }

    final where = <String>[
      'version_parent = null',
      // Games, expansions, standalone expansions, remakes, remasters and
      // expanded games. Leaves out DLC, bundles, mods, episodes and packs.
      'game_type = (0,2,4,8,9,10)',
      if (!includeAdultContent) 'themes != (42)',
      if (genres != null && genres.isNotEmpty) 'genres.name = (${genres.map((g) => '"$g"').join(',')})',
      if (platformIds != null && platformIds.isNotEmpty) 'platforms = (${platformIds.join(',')})',
      if (yearFrom != null) 'first_release_date >= ${_unix(DateTime.utc(yearFrom))}',
      if (yearTo != null) 'first_release_date < ${_unix(DateTime.utc(yearTo + 1))}',
      if (minRating != null && minRating > 0) 'total_rating >= ${minRating.round()}',
      if (maxRating != null && maxRating < 100) '(total_rating <= ${maxRating.round()} | total_rating = null)',
      // Browsing without a name: only show games people know.
      if (q.isEmpty) 'cover != null & total_rating_count > 5',
    ];
    final sort = switch (ordering) {
      'newest' => 'first_release_date desc',
      'rating' => 'total_rating desc',
      'name' => 'name asc',
      '-name' => 'name desc',
      _ => 'total_rating_count desc',
    };
    final igdbQuery = '$_listFields '
        '${q.isNotEmpty ? 'search "$q"; ' : ''}'
        'where ${where.join(' & ')}; '
        '${q.isEmpty ? 'sort $sort; ' : ''}'
        'limit ${q.isEmpty ? limit : 50};';

    final response = await http.post(
      Uri.parse('$_baseUrl/games'),
      headers: await _authHeaders(),
      body: igdbQuery,
    );
    if (response.statusCode != 200) {
      if (kDebugMode) debugPrint('IGDB search failed (${response.statusCode}): ${response.body}');
      throw Exception('IGDB API request failed with status: ${response.statusCode}');
    }
    final results = json.decode(response.body) as List<dynamic>;
    var games = _filterAndDeduplicateGames(
      results.map((g) => _parseGameFromIGDB(g as Map<String, dynamic>)).toList(),
    );

    if (q.isNotEmpty) {
      games = games.where((g) => _isRelevantGame(g, q)).toList();
      final score = {for (final g in games) g.id: _calculateRelevanceScore(g, q)};
      // Best name match first; among equally good matches, the better-known game.
      int byRelevance(Game a, Game b) {
        final r = score[b.id]!.compareTo(score[a.id]!);
        return r != 0 ? r : b.totalReviews.compareTo(a.totalReviews);
      }
      int then(int first, Game a, Game b) => first != 0 ? first : byRelevance(a, b);
      games.sort(switch (ordering) {
        'popular' => (a, b) => then(b.totalReviews.compareTo(a.totalReviews), a, b),
        'newest' => (a, b) => then((b.releasedAt ?? DateTime(0)).compareTo(a.releasedAt ?? DateTime(0)), a, b),
        'rating' => (a, b) => then(b.averageRating.compareTo(a.averageRating), a, b),
        'name' => (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        '-name' => (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        _ => byRelevance,
      });
    }

    final finalResults = games.take(limit).toList();
    if (finalResults.isNotEmpty) await CacheService.cacheGameList(cacheKey, finalResults);
    return finalResults;
  }

  // Get popular games with caching and pagination

  // ---------------------------------------------------------------------------
  // Shared query builder for the home rows and category screens.
  // ---------------------------------------------------------------------------

  static const String _listFields =
      'fields name, summary, cover.url, first_release_date, rating, rating_count, '
      'total_rating, total_rating_count, hypes, '
      'involved_companies.company.name, involved_companies.developer, involved_companies.publisher, '
      'genres.name, platforms.name;';

  static int _unix(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  /// "More like this": IGDB's own similar-games list for this game, falling
  /// back to well-known games that share its genres and themes.
  Future<List<Game>> getSimilarGames(String gameId, {int limit = 10, bool includeAdultContent = false}) async {
    final id = int.tryParse(gameId);
    if (id == null) return [];
    final response = await http.post(
      Uri.parse('$_baseUrl/games'),
      headers: await _authHeaders(),
      body: 'fields similar_games, genres, themes; where id = $id;',
    );
    if (response.statusCode != 200) {
      throw Exception('IGDB request failed with status ${response.statusCode}');
    }
    final rows = json.decode(response.body) as List<dynamic>;
    if (rows.isEmpty) return [];
    final row = rows.first as Map<String, dynamic>;
    List<int> ids(String key) => ((row[key] as List<dynamic>?) ?? []).map((e) => (e as num).toInt()).toList();

    final results = <Game>[];
    final similar = ids('similar_games');
    if (similar.isNotEmpty) {
      results.addAll(await _queryGames(
        where: 'id = (${similar.join(',')})',
        sort: 'total_rating_count desc',
        limit: limit,
        includeAdultContent: includeAdultContent,
        cacheKey: 'similar_$id',
      ));
    }
    if (results.length < limit) {
      final genres = ids('genres');
      final themes = ids('themes').where((t) => t != 42).toList();
      if (genres.isNotEmpty) {
        final taken = {id, ...results.map((g) => int.tryParse(g.id) ?? 0)};
        final more = await _queryGames(
          where: [
            'genres = (${genres.join(',')})',
            if (themes.isNotEmpty) 'themes = (${themes.join(',')})',
            'id != (${taken.join(',')})',
            'total_rating_count > 20',
          ].join(' & '),
          sort: 'total_rating_count desc',
          limit: limit - results.length,
          includeAdultContent: includeAdultContent,
          cacheKey: 'similar_fill_$id',
        );
        results.addAll(more);
      }
    }
    return results.where((g) => g.id != gameId).take(limit).toList();
  }

  /// Loads many games by IGDB ID (used by the Steam import). Unknown IDs are
  /// skipped. Sent in small batches to stay under the proxy's query limit.
  Future<List<Game>> getGamesByIds(List<String> ids) async {
    final clean = ids.where((id) => int.tryParse(id) != null).toSet().toList();
    final games = <Game>[];
    for (var i = 0; i < clean.length; i += 200) {
      final batch = clean.sublist(i, i + 200 > clean.length ? clean.length : i + 200);
      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: '$_listFields where id = (${batch.join(',')}); limit 500;',
      );
      if (response.statusCode != 200) {
        throw Exception('IGDB request failed with status ${response.statusCode}');
      }
      final results = json.decode(response.body) as List<dynamic>;
      games.addAll(results.map((g) => _parseGameFromIGDB(g as Map<String, dynamic>)));
    }
    return games;
  }

  /// Runs one IGDB games query. `where` is combined with the standard filters
  /// (has a cover, not an edition of another game, adult themes off unless
  /// enabled) into a single where clause, which IGDB requires.
  Future<List<Game>> _queryGames({
    required String where,
    required String sort,
    required int limit,
    int page = 1,
    required bool includeAdultContent,
    String? cacheKey,
  }) async {
    final key = cacheKey == null ? null : '${cacheKey}_${includeAdultContent ? 'adult' : 'safe'}';
    if (page == 1 && key != null) {
      final cached = await CacheService.getCachedGameList(key);
      if (cached != null && cached.length >= limit ~/ 2) {
        return cached.take(limit).toList();
      }
    }

    final filters = [
      '($where)',
      'cover != null',
      'version_parent = null',
      // Skip editions, ports and expansions of another game.
      'parent_game = null',
      if (!includeAdultContent) 'themes != (42)',
    ].join(' & ');
    final query = '$_listFields where $filters; sort $sort; limit $limit; offset ${(page - 1) * limit};';

    final response = await http.post(
      Uri.parse('$_baseUrl/games'),
      headers: await _authHeaders(),
      body: query,
    );
    if (response.statusCode != 200) {
      throw Exception('IGDB request failed with status ${response.statusCode}');
    }
    final results = json.decode(response.body) as List<dynamic>;
    final games = _filterAndDeduplicateGames(
      results.map((g) => _parseGameFromIGDB(g as Map<String, dynamic>)).toList(),
    );
    final filtered = await _filterAdultContent(games, includeAdultContent);
    if (page == 1 && key != null && filtered.isNotEmpty) {
      await CacheService.cacheGameList(key, filtered);
    }
    return filtered;
  }

  /// Notable games released in the last 45 days, newest first.
  Future<List<Game>> getNewReleases({int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final now = DateTime.now();
    final from = _unix(now.subtract(const Duration(days: 45)));
    return _queryGames(
      where: 'first_release_date >= $from & first_release_date <= ${_unix(now)} & (hypes >= 2 | total_rating_count >= 1)',
      sort: 'first_release_date desc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_new_releases_v3',
    );
  }

  /// Anticipated games coming out in the next year, soonest first.
  Future<List<Game>> getUpcomingGames({int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final now = DateTime.now();
    final until = _unix(now.add(const Duration(days: 365)));
    return _queryGames(
      where: 'first_release_date > ${_unix(now)} & first_release_date <= $until & hypes >= 8',
      sort: 'first_release_date asc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_upcoming_v3',
    );
  }

  /// Best-known games in an IGDB genre (exact IGDB name, e.g. "Role-playing (RPG)"),
  /// most-rated first, so classics lead instead of obscure one-review games.
  Future<List<Game>> browseGenre(String igdbGenre, {int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final safe = igdbGenre.replaceAll('"', '');
    return _queryGames(
      where: 'genres.name = "$safe" & total_rating_count >= 10',
      sort: 'total_rating_count desc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_genre_v3_${safe.replaceAll(RegExp(r'[^A-Za-z]'), '')}',
    );
  }

  /// The best-received games first released in `year`.
  Future<List<Game>> getBestOfYear(int year, {int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final from = _unix(DateTime(year));
    final to = _unix(DateTime(year + 1));
    return _queryGames(
      where: 'first_release_date >= $from & first_release_date < $to & total_rating >= 80 & total_rating_count >= 10',
      sort: 'total_rating_count desc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_best_of_${year}_v1',
    );
  }

  /// Games from the last four months that people are following and rating most.
  Future<List<Game>> _getTrendingNow({int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final now = DateTime.now();
    final from = _unix(now.subtract(const Duration(days: 120)));
    return _queryGames(
      where: 'first_release_date >= $from & first_release_date <= ${_unix(now)} & (hypes >= 5 | total_rating_count >= 5)',
      sort: 'hypes desc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_trending_v3',
    );
  }

  /// Well-rated games from the last three years, most-rated first.
  Future<List<Game>> _getPopularRecent({int limit = 20, int page = 1, bool includeAdultContent = false}) {
    final now = DateTime.now();
    final from = _unix(now.subtract(const Duration(days: 1095)));
    return _queryGames(
      where: 'first_release_date >= $from & first_release_date <= ${_unix(now)} & total_rating >= 75 & total_rating_count >= 5',
      sort: 'total_rating_count desc',
      limit: limit,
      page: page,
      includeAdultContent: includeAdultContent,
      cacheKey: 'igdb_popular_v3',
    );
  }

  Future<List<Game>> getPopularGames({int limit = 20, int page = 1, bool includeAdultContent = false}) async {
    try {
      final games = await _getPopularRecent(limit: limit, page: page, includeAdultContent: includeAdultContent);
      if (games.isNotEmpty) return games;
    } catch (e) {
      if (kDebugMode) debugPrint('Popular query failed, using the older query: $e');
    }
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // For page 1, try to get from cache first
      if (page == 1) {
        final currentYear = DateTime.now().year;
        final cacheKey = 'igdb_popular_games_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
        final cachedGames = await CacheService.getCachedGameList(cacheKey);
        if (cachedGames != null && cachedGames.length >= limit) {
          return cachedGames.take(limit).toList();
        }
      }

      final offset = (page - 1) * limit;
      
      // Get recent popular games (last 3 years with good ratings)
      final now = DateTime.now();
      final threeYearsAgo = now.subtract(const Duration(days: 1095)); // 3 years
      final timestampThreeYearsAgo = (threeYearsAgo.millisecondsSinceEpoch / 1000).round();
      final timestampNow = (now.millisecondsSinceEpoch / 1000).round();
      
      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
        offset $offset;
        where rating >= 75 & rating_count >= 5 & first_release_date >= $timestampThreeYearsAgo & first_release_date <= $timestampNow${includeAdultContent ? '' : ' & themes != (42)'};
        sort rating desc;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Filter and deduplicate games for better quality
        final filteredGames = _filterAndDeduplicateGames(games);
        
        // Cache only the first page for performance
        if (page == 1) {
          final currentYear = DateTime.now().year;
          final cacheKey = 'igdb_popular_games_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
          await CacheService.cacheGameList(cacheKey, filteredGames);
        }
        
        return filteredGames;
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error fetching popular games: $e');
      }
      rethrow;
    }
  }

  // Get trending games with caching and pagination
  Future<List<Game>> getTrendingGames({int limit = 20, int page = 1, bool includeAdultContent = false}) async {
    try {
      final games = await _getTrendingNow(limit: limit, page: page, includeAdultContent: includeAdultContent);
      if (games.isNotEmpty) return games;
    } catch (e) {
      if (kDebugMode) debugPrint('Trending query failed, using the older query: $e');
    }
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // For page 1, try to get from cache first
      if (page == 1) {
        final currentYear = DateTime.now().year;
        final cacheKey = 'igdb_trending_games_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
        final cachedGames = await CacheService.getCachedGameList(cacheKey);
        if (cachedGames != null && cachedGames.isNotEmpty) {
          final filteredGames = await _filterAdultContent(cachedGames, includeAdultContent);
          return filteredGames.take(limit).toList();
        }
      }

      final offset = (page - 1) * limit;
      final now = DateTime.now();
      // Use a much broader timeframe - 2 years for trending games
      final twoYearsAgo = now.subtract(const Duration(days: 730));
      final timestampTwoYearsAgo = (twoYearsAgo.millisecondsSinceEpoch / 1000).round();
      final timestampNow = (now.millisecondsSinceEpoch / 1000).round();
      
      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
        offset $offset;
        where first_release_date >= $timestampTwoYearsAgo & first_release_date <= $timestampNow;
        sort first_release_date desc;
      ''';

      if (kDebugMode) {
        debugPrint('🔍 IGDB Trending Query: $igdbQuery');
        debugPrint('📅 Date range: ${DateTime.fromMillisecondsSinceEpoch(timestampTwoYearsAgo * 1000)} to ${DateTime.fromMillisecondsSinceEpoch(timestampNow * 1000)}');
      }

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        if (results.isEmpty) {
          // Try a broader query with just recent games (no rating requirement)
          String fallbackQuery = '''
            fields name, summary, cover.url, first_release_date, rating, rating_count, 
                   involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
                   genres.name, platforms.name, screenshots.url;
            limit $limit;
            offset $offset;
            where first_release_date >= $timestampTwoYearsAgo;
            sort first_release_date desc;
          ''';
          
          final fallbackResponse = await http.post(
            Uri.parse('$_baseUrl/games'),
            headers: await _authHeaders(),
            body: fallbackQuery,
          );
          
          if (fallbackResponse.statusCode == 200) {
            final fallbackResults = json.decode(fallbackResponse.body) as List<dynamic>;
            if (fallbackResults.isNotEmpty) {
              final games = fallbackResults.map((gameData) => _parseGameFromIGDB(gameData)).toList();
              
              // Filter and deduplicate games for better quality
              final filteredGames = _filterAndDeduplicateGames(games);
              
              // Cache the results only for page 1
              if (page == 1) {
                final currentYear = DateTime.now().year;
                final cacheKey = 'igdb_trending_games_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
                await CacheService.cacheGameList(cacheKey, filteredGames);
              }
              
              // Cache individual games
              for (final game in filteredGames) {
                await CacheService.cacheGame(game);
              }
              
              return await _filterAdultContent(filteredGames, includeAdultContent);
            }
          }
          
          // If still no results, return empty list
          return [];
        }
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Filter and deduplicate games for better quality
        final filteredGames = _filterAndDeduplicateGames(games);
        
        // Cache the results only for page 1
        if (page == 1) {
          final currentYear = DateTime.now().year;
          final cacheKey = 'igdb_trending_games_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
          await CacheService.cacheGameList(cacheKey, filteredGames);
        }
        
        // Cache individual games
        for (final game in filteredGames) {
          await CacheService.cacheGame(game);
        }
        
        return await _filterAdultContent(filteredGames, includeAdultContent);
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      // Fallback to popular games on error
      return await getPopularGames(limit: limit, page: page, includeAdultContent: includeAdultContent);
    }
  }

  // Get game details by ID with caching
  Future<Game?> getGameDetails(String gameId) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // Try to get from cache first
      final cachedGame = await CacheService.getCachedGame(gameId);
      // A cached copy without a cover, or with an old full-HD cover link, is
      // fetched again so the cover shows and loads quickly.
      if (cachedGame != null && cachedGame.coverImage.isNotEmpty && !cachedGame.coverImage.contains('/t_1080p/')) {
        return cachedGame;
      }

      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        where id = $gameId;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );
      
      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        if (results.isEmpty) {
          return null;
        }
        
        final game = _parseGameFromIGDB(results.first, useHighestQuality: true);
        
        // Cache the game
        await CacheService.cacheGame(game);
        
        return game;
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error fetching game details: $e');
      }
      rethrow;
    }
  }

  // Get games by genre with caching and pagination
  Future<List<Game>> getGamesByGenre(String genre, {int limit = 20, int page = 1, bool includeAdultContent = false}) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      final currentYear = DateTime.now().year;
      final cacheKey = 'igdb_genre_${genre}_${currentYear}_${includeAdultContent ? 'adult' : 'safe'}';
      
      // For page 1, try to get from cache first
      if (page == 1) {
        final cachedGames = await CacheService.getCachedGameList(cacheKey);
        if (cachedGames != null && cachedGames.isNotEmpty) {
          final filteredGames = await _filterAdultContent(cachedGames, includeAdultContent);
          return filteredGames.take(limit).toList();
        }
      }

      final offset = (page - 1) * limit;

      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
        offset $offset;
        where genres.name = "$genre";
        sort rating desc;
      ''';

      if (kDebugMode) {
        debugPrint('🔍 IGDB Genre Query for "$genre": $igdbQuery');
      }

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        if (results.isEmpty) {
          // Try alternative genre names for better compatibility
          String alternativeGenre = genre;
          switch (genre.toLowerCase()) {
            case 'action':
              alternativeGenre = 'Shooter'; // Try Shooter as alternative
              break;
            case 'role-playing (rpg)':
              alternativeGenre = 'RPG'; // Try shorter RPG name
              break;
            case 'indie':
              alternativeGenre = 'Independent'; // Try full name
              break;
          }
          
          if (alternativeGenre != genre) {
            // Try with alternative genre name
            String alternativeQuery = '''
              fields name, summary, cover.url, first_release_date, rating, rating_count, 
                     involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
                     genres.name, platforms.name, screenshots.url;
              limit $limit;
              offset $offset;
              where genres.name = "$alternativeGenre";
              sort rating desc;
            ''';
            
            final alternativeResponse = await http.post(
              Uri.parse('$_baseUrl/games'),
              headers: await _authHeaders(),
              body: alternativeQuery,
            );
            
            if (alternativeResponse.statusCode == 200) {
              final alternativeResults = json.decode(alternativeResponse.body) as List<dynamic>;
              if (alternativeResults.isNotEmpty) {
                final games = alternativeResults.map((gameData) => _parseGameFromIGDB(gameData)).toList();
                
                // Cache the results only for page 1
                if (page == 1) {
                  await CacheService.cacheGameList(cacheKey, games);
                }
                
                // Cache individual games
                for (final game in games) {
                  await CacheService.cacheGame(game);
                }
                
                return await _filterAdultContent(games, includeAdultContent);
              }
            }
          }
          
          // Try a broader search without rating requirement
          String broadQuery = '''
            fields name, summary, cover.url, first_release_date, rating, rating_count, 
                   involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
                   genres.name, platforms.name, screenshots.url;
            limit $limit;
            offset $offset;
            where genres.name = "$genre";
            sort rating desc;
          ''';
          
          final broadResponse = await http.post(
            Uri.parse('$_baseUrl/games'),
            headers: await _authHeaders(),
            body: broadQuery,
          );
          
          if (broadResponse.statusCode == 200) {
            final broadResults = json.decode(broadResponse.body) as List<dynamic>;
            if (broadResults.isNotEmpty) {
              final games = broadResults.map((gameData) => _parseGameFromIGDB(gameData)).toList();
              
              // Cache the results only for page 1
              if (page == 1) {
                await CacheService.cacheGameList(cacheKey, games);
              }
              
              // Cache individual games
              for (final game in games) {
                await CacheService.cacheGame(game);
              }
              
              return await _filterAdultContent(games, includeAdultContent);
            }
          }
          
          // Final fallback - return empty list
          return [];
        }
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Cache the results only for page 1
        if (page == 1) {
          await CacheService.cacheGameList(cacheKey, games);
        }
        
        // Cache individual games
        for (final game in games) {
          await CacheService.cacheGame(game);
        }
        
        return await _filterAdultContent(games, includeAdultContent);
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      // Fallback to popular games on error
      return await getPopularGames(limit: limit, page: page, includeAdultContent: includeAdultContent);
    }
  }

  /// Filter adult content based on user preferences
  Future<List<Game>> _filterAdultContent(List<Game> games, bool includeAdultContent) async {
    if (includeAdultContent) {
      return games; // No filtering when adult content is explicitly requested
    }

    final adultContentEnabled = await ContentFilterService.instance.isAdultContentEnabled();
    if (adultContentEnabled) {
      return games; // No filtering when user has enabled adult content
    }

    // Filter out adult content - this is a basic implementation
    return games.where((game) {
      // Basic filtering based on game title and description
      final title = game.title.toLowerCase();
      final description = game.description.toLowerCase();
      
      // Filter out games with explicit adult keywords
      const adultKeywords = [
        'adult',
        'erotic',
        'nsfw',
        'mature',
        'sexual',
        'nude',
        'xxx',
        '18+',
        'hentai',
      ];
      
      for (final keyword in adultKeywords) {
        if (title.contains(keyword) || description.contains(keyword)) {
          return false;
        }
      }
      
      return true;
    }).toList();
  }

  // Get highly rated games from any year with caching and pagination
  Future<List<Game>> getHighlyRatedGames({int limit = 20, int page = 1, bool includeAdultContent = false}) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      final currentYear = DateTime.now().year;
      final cacheKey = 'igdb_highly_rated_games_$currentYear';
      
      // For page 1, try to get from cache first
      if (page == 1) {
        final cachedGames = await CacheService.getCachedGameList(cacheKey);
        if (cachedGames != null && cachedGames.isNotEmpty) {
          final filteredGames = await _filterAdultContent(cachedGames, includeAdultContent);
          return filteredGames.take(limit).toList();
        }
      }

      final offset = (page - 1) * limit;

      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
        offset $offset;
        where rating >= 70;
        sort rating desc;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        if (results.isEmpty) {
          // Try with lower rating threshold
          String fallbackQuery = '''
            fields name, summary, cover.url, first_release_date, rating, rating_count, 
                   involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
                   genres.name, platforms.name, screenshots.url;
            limit $limit;
            offset $offset;
            where rating >= 65;
            sort rating desc;
          ''';
          
          final fallbackResponse = await http.post(
            Uri.parse('$_baseUrl/games'),
            headers: await _authHeaders(),
            body: fallbackQuery,
          );
          
          if (fallbackResponse.statusCode == 200) {
            final fallbackResults = json.decode(fallbackResponse.body) as List<dynamic>;
            if (fallbackResults.isNotEmpty) {
              final games = fallbackResults
                  .map((gameData) => _parseGameFromIGDB(gameData))
                  .where((game) => game.averageRating >= 3.0) // Only games with 3.0+ rating
                  .take(limit)
                  .toList();
              
              // Cache the results only for page 1
              if (page == 1) {
                await CacheService.cacheGameList(cacheKey, games);
              }
              
              // Cache individual games
              for (final game in games) {
                await CacheService.cacheGame(game);
              }
              
              return await _filterAdultContent(games, includeAdultContent);
            }
          }
          
          // Final fallback - return empty list
          return [];
        }
        
        final games = results
            .map((gameData) => _parseGameFromIGDB(gameData))
            .where((game) => game.averageRating >= 4.0) // Only games with 4.0+ rating
            .take(limit)
            .toList();
        
        // Cache the results only for page 1
        if (page == 1) {
          await CacheService.cacheGameList(cacheKey, games);
        }
        
        // Cache individual games
        for (final game in games) {
          await CacheService.cacheGame(game);
        }
        
        return await _filterAdultContent(games, includeAdultContent);
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      // Fallback to popular games on error
      return await getPopularGames(limit: limit, page: page, includeAdultContent: includeAdultContent);
    }
  }

  // Get available genres from IGDB with caching
  Future<List<String>> getGenres() async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // Try to get from cache first
      final cachedGenres = await CacheService.getCachedGenres();
      if (cachedGenres != null && cachedGenres.isNotEmpty) {
        return cachedGenres;
      }

      String igdbQuery = '''
        fields name;
        limit 50;
        sort name asc;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/genres'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        final genres = results.map((genre) => genre['name'] as String).toList();
        
        // Cache the results
        await CacheService.cacheGenres(genres);
        
        return genres;
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error getting genres: $e');
      }
      rethrow;
    }
  }

  // Get available platforms from IGDB with caching
  Future<List<Map<String, dynamic>>> getPlatforms() async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // Try to get from cache first
      final cachedPlatforms = await CacheService.getCachedPlatforms();
      if (cachedPlatforms != null && cachedPlatforms.isNotEmpty) {
        return cachedPlatforms;
      }

      String igdbQuery = '''
        fields name;
        limit 100;
        sort name asc;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/platforms'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        final platforms = results.map((platform) => {
          'id': platform['id'].toString(),
          'name': platform['name'] as String,
        }).toList();
        
        // Cache the results
        await CacheService.cachePlatforms(platforms);
        
        return platforms;
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error getting platforms: $e');
      }
      rethrow;
    }
  }

  // Debug method to log image URLs for troubleshooting
  static void logImageUrl(String gameTitle, String imageUrl) {
    if (kDebugMode) {
      if (imageUrl.isEmpty) {
        debugPrint('⚠️ Empty image URL for game: $gameTitle');
      } else if (!imageUrl.startsWith('https://')) {
        debugPrint('⚠️ Non-HTTPS image URL for $gameTitle: $imageUrl');
      } else {
        debugPrint('✅ Valid image URL for $gameTitle: $imageUrl');
      }
    }
  }

  // Validate image URL and provide fallback
  static String _validateImageUrl(String imageUrl, {bool useHighestQuality = false}) {
    if (imageUrl.isEmpty) return '';
    
    // IGDB images come as //images.igdb.com/... format, need to add https:
    if (imageUrl.startsWith('//')) {
      imageUrl = 'https:$imageUrl';
    }
    
    // Ensure HTTPS
    if (imageUrl.startsWith('http://')) {
      imageUrl = imageUrl.replaceFirst('http://', 'https://');
    }
    
    // Covers: t_cover_big (264x374) for lists, t_cover_big_2x (528x748) for a
    // game's own page. Never t_1080p: a full-HD file per thumbnail is slow and
    // fails often on weak connections. GameCover picks a smaller size when
    // the cover is drawn small.
    final target = useHighestQuality ? 't_cover_big_2x' : 't_cover_big';
    imageUrl = imageUrl.replaceFirst(RegExp(r'/t_(thumb|cover_small|cover_big|cover_big_2x|1080p|720p|screenshot_big)/'), '/$target/');

    return imageUrl;
  }

  Game _parseGameFromIGDB(Map<String, dynamic> data, {bool useHighestQuality = false}) {
    // Extract cover image URL with validation
    String coverImage = '';
    if (data['cover'] != null && data['cover']['url'] != null) {
      coverImage = _validateImageUrl(data['cover']['url'], useHighestQuality: useHighestQuality);
    }
    
    String gameTitle = data['name'] ?? 'Unknown Title';
    
    // Extract developers and publishers
    String developer = 'Unknown Developer';
    String publisher = 'Unknown Publisher';
    
    if (data['involved_companies'] != null) {
      final companies = data['involved_companies'] as List;
      for (final companyData in companies) {
        if (companyData['company'] != null && companyData['company']['name'] != null) {
          final companyName = companyData['company']['name'] as String;
          if (companyData['developer'] == true && developer == 'Unknown Developer') {
            developer = companyName;
          }
          if (companyData['publisher'] == true && publisher == 'Unknown Publisher') {
            publisher = companyName;
          }
        }
      }
    }
    
    // If no publisher found, use developer
    if (publisher == 'Unknown Publisher' && developer != 'Unknown Developer') {
      publisher = developer;
    }

    // Extract genres
    List<String> genres = [];
    if (data['genres'] != null) {
      final genresList = data['genres'] as List;
      genres = genresList
          .map((genre) => genre['name'] as String)
          .toList();
    }

    // Extract platforms
    List<String> platforms = [];
    if (data['platforms'] != null) {
      final platformsList = data['platforms'] as List;
      platforms = platformsList
          .map((platform) => platform['name'] as String)
          .toList();
    }

    // Convert release date
    String releaseDate = 'TBA';
    DateTime? releasedAt;
    if (data['first_release_date'] != null) {
      try {
        final timestamp = data['first_release_date'] as int;
        final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
        releasedAt = date;
        releaseDate = date.year.toString();
      } catch (e) {
        releaseDate = 'TBA';
      }
    }

    // Convert rating (IGDB uses 0-100 scale, convert to 0-5)
    double averageRating = 0.0;
    if (data['rating'] != null) {
      averageRating = (data['rating'] as num).toDouble() / 20.0; // Convert to 0-5 scale
    }

    // Get review count
    int totalReviews = data['rating_count'] ?? 0;

    return Game(
      id: data['id'].toString(),
      title: gameTitle,
      developer: developer,
      publisher: publisher,
      releaseDate: releaseDate,
      platforms: platforms,
      genres: genres,
      coverImage: coverImage,
      description: data['summary'] ?? '',
      averageRating: averageRating,
      totalReviews: totalReviews,
      releasedAt: releasedAt,
    );
  }

  // Filter and deduplicate games to improve quality
  List<Game> _filterAndDeduplicateGames(List<Game> games) {
    // Remove games with poor data quality
    final filteredGames = games.where((game) {
      // Skip games with no cover image AND no developer info
      if (game.coverImage.isEmpty && game.developer == 'Unknown Developer') {
        return false;
      }
      
      // Skip games with generic or placeholder titles
      final title = game.title.toLowerCase();
      if (title.contains('untitled') || 
          title.contains('placeholder') || 
          title.contains('test game') ||
          title == 'unknown title') {
        return false;
      }
      
      return true;
    }).toList();
    
    // Deduplicate by title (keep the one with better data)
    final Map<String, Game> uniqueGames = {};
    
    for (final game in filteredGames) {
      final normalizedTitle = game.title.toLowerCase().trim();
      
      if (!uniqueGames.containsKey(normalizedTitle)) {
        uniqueGames[normalizedTitle] = game;
      } else {
        // Keep the game with better data quality
        final existing = uniqueGames[normalizedTitle]!;
        final current = game;
        
        // Scoring system for data quality
        int existingScore = _calculateGameQualityScore(existing);
        int currentScore = _calculateGameQualityScore(current);
        
        if (currentScore > existingScore) {
          uniqueGames[normalizedTitle] = current;
        }
      }
    }
    
    return uniqueGames.values.toList();
  }
  
  // Calculate quality score for a game (higher is better)
  int _calculateGameQualityScore(Game game) {
    int score = 0;
    
    // Has cover image
    if (game.coverImage.isNotEmpty) score += 3;
    
    // Has developer info
    if (game.developer != 'Unknown Developer') score += 2;
    
    // Has rating
    if (game.averageRating > 0) score += 2;
    
    // Has review count
    if (game.totalReviews > 0) score += 1;
    
    // Has genres
    if (game.genres.isNotEmpty) score += 1;
    
    // Has platforms
    if (game.platforms.isNotEmpty) score += 1;
    
    // Has description
    if (game.description.isNotEmpty) score += 1;
    
    // Has release date
    if (game.releaseDate != 'TBA') score += 1;
    
    return score;
  }

  // Test API connection
  Future<bool> testConnection() async {
    if (!isConfigured) {
      return false;
    }
    
    try {
      final games = await searchGames('test', limit: 1);
      return games.isNotEmpty;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error checking API availability: $e');
      }
      return false;
    }
  }

  // Advanced search with comprehensive filters and enhanced prioritization
  Future<List<Game>> searchGamesWithFilters({
    required String query,
    String? genre,
    String? platform,
    String? ordering,
    int? metacriticMin,
    int? metacriticMax,
    String? releasedAfter,
    String? releasedBefore,
    int limit = 20,
  }) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      // Create a cache key based on all search parameters
      final cacheKey = 'igdb_advanced_search_${query}_${genre ?? 'all'}_${platform ?? 'all'}_${ordering ?? 'relevance'}_${metacriticMin ?? 0}_${metacriticMax ?? 100}_${releasedAfter ?? ''}_${releasedBefore ?? ''}';
      
      // Try to get from cache first
      final cachedGames = await CacheService.getCachedGameList(cacheKey);
      if (cachedGames != null && cachedGames.isNotEmpty) {
        return cachedGames.take(limit).toList();
      }

      // Build IGDB query - start with basic structure
      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
      ''';

      // Add search if query is provided
      if (query.isNotEmpty) {
        igdbQuery += 'search "$query"; ';
      }

      // Build where clause components
      List<String> whereConditions = [];

      if (genre != null && genre != 'all') {
        whereConditions.add('genres.name = "$genre"');
      }

      if (platform != null && platform != 'all') {
        whereConditions.add('platforms.name = "$platform"');
      }

      if (metacriticMin != null && metacriticMax != null) {
        if (metacriticMin > 0 || metacriticMax < 100) {
          final minRating = (metacriticMin * 10).toInt(); // Convert to IGDB scale
          final maxRating = (metacriticMax * 10).toInt();
          whereConditions.add('rating >= $minRating & rating <= $maxRating');
        }
      }

      // Combine where conditions
      if (whereConditions.isNotEmpty) {
        igdbQuery += 'where ${whereConditions.join(' & ')}; ';
      }

      // Add ordering (only if not using search)
      if (query.isEmpty) {
        String finalOrdering = ordering ?? 'rating desc';
        igdbQuery += 'sort $finalOrdering; ';
      }

      if (releasedAfter != null && releasedAfter.isNotEmpty) {
        try {
          final afterDate = DateTime.parse('$releasedAfter-01-01');
          final afterTimestamp = (afterDate.millisecondsSinceEpoch / 1000).round();
          
          if (releasedBefore != null && releasedBefore.isNotEmpty) {
            final beforeDate = DateTime.parse('$releasedBefore-12-31');
            final beforeTimestamp = (beforeDate.millisecondsSinceEpoch / 1000).round();
            igdbQuery += 'where first_release_date >= $afterTimestamp & first_release_date <= $beforeTimestamp; ';
          } else {
            igdbQuery += 'where first_release_date >= $afterTimestamp; ';
          }
        } catch (e) {
          // Invalid date format, ignore
        }
      }

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        if (results.isEmpty) {
          return [];
        }
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Enhanced filtering and sorting for better search results
        List<Game> filteredGames = games;
        
        if (query.isNotEmpty) {
          // Filter out games that don't match the search query well
          filteredGames = games.where((game) {
            return _isRelevantGame(game, query);
          }).toList();
        }
        
        // Enhanced sorting for better search results
        filteredGames.sort((a, b) {
          // If it's a search query, prioritize title relevance first
          if (query.isNotEmpty) {
            final aRelevance = _calculateRelevanceScore(a, query);
            final bRelevance = _calculateRelevanceScore(b, query);
            if (aRelevance != bRelevance) {
              return bRelevance.compareTo(aRelevance);
            }
          }
          
          // Then sort by rating (popularity)
          final ratingDiff = b.averageRating.compareTo(a.averageRating);
          if (ratingDiff != 0) return ratingDiff;
          
          // Then by release year (recency)
          final yearA = int.tryParse(a.releaseDate) ?? 0;
          final yearB = int.tryParse(b.releaseDate) ?? 0;
          return yearB.compareTo(yearA);
        });
        
        // Take only the most relevant results
        final finalResults = filteredGames.take(limit).toList();
        
        // Cache the search results
        await CacheService.cacheGameList(cacheKey, finalResults);
        
        // Also cache individual games
        for (final game in finalResults.take(10)) {
          await CacheService.cacheGame(game);
        }
        
        return finalResults;
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error in advanced search: $e');
      }
      rethrow;
    }
  }

  // Check if a game is relevant to the search query
  bool _isRelevantGame(Game game, String query) {
    final queryWords = query.toLowerCase().split(' ').where((word) => word.isNotEmpty && word.length >= 2).toList();
    final queryLower = query.toLowerCase();
    final titleLower = game.title.toLowerCase();
    final developerLower = game.developer.toLowerCase();
    
    // First priority: exact phrase match
    if (titleLower.contains(queryLower)) {
      return true;
    }
    
    // Second priority: exact phrase match without punctuation
    final cleanTitle = titleLower.replaceAll(RegExp(r'[^\w\s]'), '');
    final cleanQuery = queryLower.replaceAll(RegExp(r'[^\w\s]'), '');
    if (cleanTitle.contains(cleanQuery)) {
      return true;
    }
    
    // For single word searches, be more lenient
    if (queryWords.length == 1) {
      return titleLower.contains(queryLower) || 
             developerLower.contains(queryLower) ||
             game.genres.any((genre) => genre.toLowerCase().contains(queryLower));
    }
    
    // For multi-word searches, be stricter - require ALL words to be present
    int totalWordMatches = 0;
    
    for (final word in queryWords) {
      if (titleLower.contains(word) || 
          developerLower.contains(word) ||
          game.genres.any((genre) => genre.toLowerCase().contains(word))) {
        totalWordMatches++;
      }
    }
    
    // For multi-word searches, require ALL words to match somewhere
    return totalWordMatches == queryWords.length;
  }

  // Get potential Game of the Year winners by year and rating
  Future<List<Game>> getGOTYCandidates({int? year, int limit = 20, bool includeAdultContent = false}) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      final targetYear = year ?? DateTime.now().year - 1; // Default to last year
      final cacheKey = 'igdb_goty_candidates_$targetYear';
      
      // Try to get from cache first
      final cachedGames = await CacheService.getCachedGameList(cacheKey);
      if (cachedGames != null && cachedGames.isNotEmpty) {
        return cachedGames.take(limit).toList();
      }

      // Calculate year timestamps
      final yearStart = DateTime(targetYear, 1, 1);
      final yearEnd = DateTime(targetYear, 12, 31);
      final timestampStart = (yearStart.millisecondsSinceEpoch / 1000).round();
      final timestampEnd = (yearEnd.millisecondsSinceEpoch / 1000).round();
      
      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        limit $limit;
        where first_release_date >= $timestampStart & first_release_date <= $timestampEnd & rating >= 85 & rating_count >= 10;
        sort rating desc;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Filter and deduplicate games for better quality
        final filteredGames = _filterAndDeduplicateGames(games);
        
        // Cache the results
        await CacheService.cacheGameList(cacheKey, filteredGames);
        
        // Cache individual games
        for (final game in filteredGames) {
          await CacheService.cacheGame(game);
        }
        
        return await _filterAdultContent(filteredGames, includeAdultContent);
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error fetching GOTY candidates: $e');
      }
      // Fallback to highly rated games
      return await getHighlyRatedGames(limit: limit, includeAdultContent: includeAdultContent);
    }
  }

  // Get Game of the Year Edition games (games with GOTY in title)
  Future<List<Game>> getGOTYEditions({int limit = 20, bool includeAdultContent = false}) async {
    if (!isConfigured) {
      throw Exception('IGDB API credentials not configured. Please set your Twitch Client ID and Access Token.');
    }

    try {
      final cacheKey = 'igdb_goty_editions';
      
      // Try to get from cache first
      final cachedGames = await CacheService.getCachedGameList(cacheKey);
      if (cachedGames != null && cachedGames.isNotEmpty) {
        return cachedGames.take(limit).toList();
      }

      String igdbQuery = '''
        fields name, summary, cover.url, first_release_date, rating, rating_count, 
               involved_companies.company.name, involved_companies.developer, involved_companies.publisher,
               genres.name, platforms.name, screenshots.url;
        search "Game of the Year Edition";
        limit $limit;
      ''';

      final response = await http.post(
        Uri.parse('$_baseUrl/games'),
        headers: await _authHeaders(),
        body: igdbQuery,
      );

      if (response.statusCode == 200) {
        final List<dynamic> results = json.decode(response.body);
        
        final games = results.map((gameData) => _parseGameFromIGDB(gameData)).toList();
        
        // Filter for actual GOTY editions (not joke games)
        final gotyGames = games.where((game) {
          final title = game.title.toLowerCase();
          return title.contains('game of the year') && 
                 !title.contains('420') && 
                 !title.contains('wacky') &&
                 game.averageRating > 0;
        }).toList();
        
        // Sort by rating
        gotyGames.sort((a, b) => b.averageRating.compareTo(a.averageRating));
        
        // Cache the results
        await CacheService.cacheGameList(cacheKey, gotyGames);
        
        // Cache individual games
        for (final game in gotyGames) {
          await CacheService.cacheGame(game);
        }
        
        return await _filterAdultContent(gotyGames, includeAdultContent);
      } else {
        throw Exception('IGDB API request failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error fetching GOTY editions: $e');
      }
      return [];
    }
  }

  // Calculate relevance score for search results
  int _calculateRelevanceScore(Game game, String query) {
    final queryLower = query.toLowerCase().trim();
    final titleLower = game.title.toLowerCase();
    final developerLower = game.developer.toLowerCase();
    
    int score = 0;
    
    // Handle multi-word queries
    final queryWords = queryLower.split(' ').where((word) => word.isNotEmpty).toList();
    
    // HIGHEST PRIORITY: Exact full phrase match
    if (titleLower == queryLower) {
      score += 10000; // Massive boost for exact title match
    }
    // VERY HIGH PRIORITY: Title contains the exact phrase
    else if (titleLower.contains(queryLower)) {
      score += 8000; // Very high score for exact phrase in title
    }
    // HIGH PRIORITY: Title starts with the exact phrase
    else if (titleLower.startsWith(queryLower)) {
      score += 7000;
    }
    // MEDIUM-HIGH PRIORITY: Remove punctuation and check again
    else {
      final cleanTitle = titleLower.replaceAll(RegExp(r'[^\w\s]'), '');
      final cleanQuery = queryLower.replaceAll(RegExp(r'[^\w\s]'), '');
      if (cleanTitle.contains(cleanQuery)) {
        score += 6000;
      }
    }
    
    // Multi-word scoring (only if no exact phrase match found)
    if (score < 6000 && queryWords.length > 1) {
      int wordMatches = 0;
      int wordScore = 0;
      int titleWordMatches = 0; // Count matches specifically in title
      
      for (final word in queryWords) {
        if (word.length < 2) continue; // Skip very short words
        
        if (titleLower.contains(word)) {
          wordMatches++;
          titleWordMatches++;
          
          // Higher score for longer words
          if (word.length >= 5) {
            wordScore += 300;
          } else if (word.length >= 4) {
            wordScore += 200;
          } else {
            wordScore += 100;
          }
          
          // Bonus if word appears at start of title or after space
          if (titleLower.startsWith(word) || titleLower.contains(' $word')) {
            wordScore += 150;
          }
        } else if (developerLower.contains(word)) {
          wordMatches++;
          wordScore += 50; // Less points for developer matches
        }
      }
      
      // CRITICAL: Heavy bonus for matching ALL words in title
      if (titleWordMatches == queryWords.length) {
        score += wordScore * 4; // Quadruple the score if all words match in title
      } else if (wordMatches == queryWords.length) {
        score += wordScore * 2; // Double if all words match somewhere
      } else {
        score += wordScore;
      }
      
      // CRITICAL: Heavy penalty for missing words in multi-word search
      final missingWords = queryWords.length - wordMatches;
      score -= missingWords * 1000; // Very heavy penalty for missing words
      
    } else if (queryWords.length == 1) {
      // Single word scoring
      final singleWord = queryWords.isNotEmpty ? queryWords.first : queryLower;
      
      if (titleLower.startsWith(singleWord)) {
        score += 3000;
      } else if (titleLower.contains(' $singleWord')) {
        score += 2000;
      } else if (titleLower.contains(singleWord)) {
        score += 1500;
      }
    }
    
    // Developer scoring (much less important)
    if (developerLower == queryLower) {
      score += 200;
    } else if (developerLower.contains(queryLower)) {
      score += 100;
    }
    
    // Genre matching (least important)
    for (final genre in game.genres) {
      final genreLower = genre.toLowerCase();
      if (genreLower == queryLower) {
        score += 150;
        break;
      } else if (genreLower.contains(queryLower)) {
        score += 75;
        break;
      }
    }
    
    // Boost score based on rating (but much less important than relevance)
    score += (game.averageRating * 2).round();
    
    // Boost score for games with more reviews (popularity indicator)
    if (game.totalReviews > 1000) {
      score += 10;
    } else if (game.totalReviews > 100) {
      score += 5;
    }
    
    // Slight boost for recent games
    final year = int.tryParse(game.releaseDate) ?? 0;
    final currentYear = DateTime.now().year;
    if (year >= currentYear - 2) {
      score += 5;
    }
    
    return score;
  }
}