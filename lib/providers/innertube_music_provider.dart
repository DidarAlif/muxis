import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/storage/preferences_service.dart';
import '../shared/models/album.dart';
import '../shared/models/featured_section.dart';
import '../shared/models/playlist.dart';
import '../shared/models/track.dart';
import 'music_provider.dart';

class InnerTubeMusicProvider implements MusicProvider {
  final Dio _dio;
  final PreferencesService _prefs;

  static final Map<String, ({String url, DateTime expiresAt})> _streamUrlCache =
      {};

  static void clearStreamUrlCache() => _streamUrlCache.clear();
  static void invalidateCachedTrack(String trackId) {
    final cleanId = trackId.startsWith('yt-')
        ? trackId.replaceFirst('yt-', '')
        : trackId;
    _streamUrlCache.remove(cleanId);
    _streamUrlCache.remove(trackId);
  }

  InnerTubeMusicProvider({Dio? dio, PreferencesService? prefs})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 7),
              sendTimeout: const Duration(seconds: 5),
            ),
          ),
      _prefs = prefs ?? PreferencesService();

  static const String _youtubeMusicOrigin = 'https://music.youtube.com';
  static const String _youtubeiBaseUrl =
      'https://music.youtube.com/youtubei/v1';
  static const String _youtubePlayerUrl =
      'https://www.youtube.com/youtubei/v1/player';

  static const String _androidUserAgent =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip';
  static const String _iosUserAgent =
      'com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)';
  static const String _androidVrUserAgent =
      'com.google.android.apps.youtube.vr.oculus/1.56.21 (Linux; U; Android 12; Quest 3 Build/SQ3A.220605.009.A1) gzip';
  static const String _webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  @override
  String get name => 'YouTube Music (InnerTube)';

  @override
  MusicSource get source => MusicSource.youtube;

  Map<String, dynamic> get _webRemixContext => {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20261124.13.00',
      'hl': 'en',
      'gl': 'US',
    },
  };

  /// Sanitizes any HTTP header value to printable ASCII to avoid dart:io HttpHeaders FormatException.
  static String sanitizeHeaderValue(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
        .trim();
  }

  /// Sanitizes to ASCII and deduplicates `Cookie:` key=value pairs so Google/InnerTube
  /// never downgrades requests to a signed-out shell due to duplicate cookie names or NUL bytes.
  static String sanitizeAndDeduplicateCookie(String? raw) {
    final cleaned = sanitizeHeaderValue(raw);
    if (cleaned.isEmpty) return '';
    final dedup = <String, String>{};
    for (final part in cleaned.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final k = part.substring(0, idx).trim();
      final v = part.substring(idx + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        dedup[k] = v;
      }
    }
    return dedup.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  static String? _extractCookieValue(String cookieHeader, List<String> keys) {
    for (final key in keys) {
      final match = RegExp('(?:^|;\\s*)${RegExp.escape(key)}=([^;\\s]+)')
          .firstMatch(cookieHeader);
      if (match != null) {
        final val = match.group(1)?.trim() ?? '';
        if (val.isNotEmpty) return val;
      }
    }
    return null;
  }

  /// Builds context headers with optional user cookie and SAPISID auth.
  Future<Map<String, String>> _buildHeaders({
    bool isIos = false,
    String? userAgent,
    bool authenticated = true,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': userAgent ?? (isIos ? _iosUserAgent : _webRemixUserAgent),
      'Origin': _youtubeMusicOrigin,
      'Referer': '$_youtubeMusicOrigin/',
      if (!isIos && userAgent == null) ...{
        'X-Youtube-Client-Name': '67',
        'X-Youtube-Client-Version': '1.20261124.13.00',
      },
    };

    if (!authenticated) {
      return headers;
    }

    final rawCookie = await _prefs.getYtCookie();
    final rawSapisid = await _prefs.getYtSapisid();
    final rawAuthUser = await _prefs.getYtAuthUser();
    final rawPageId = await _prefs.getYtPageId();

    final cookie = sanitizeAndDeduplicateCookie(rawCookie);
    var sapisid = sanitizeHeaderValue(rawSapisid);
    if (sapisid.isEmpty && cookie.isNotEmpty) {
      sapisid =
          _extractCookieValue(cookie, const [
            'SAPISID',
            '__Secure-3PAPISID',
            '__Secure-1PAPISID',
          ]) ??
          '';
    }
    final authUser = RegExp(r'^\d+$').hasMatch(rawAuthUser.trim())
        ? rawAuthUser.trim()
        : '0';
    final pageId = sanitizeHeaderValue(rawPageId);

    if (sapisid.isNotEmpty) {
      final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000)
          .toString();
      final authParts = <String>[];
      final sapisid1p = cookie.isNotEmpty
          ? _extractCookieValue(cookie, const ['__Secure-1PAPISID'])
          : null;
      final sapisid3p = cookie.isNotEmpty
          ? _extractCookieValue(cookie, const ['__Secure-3PAPISID'])
          : null;

      String hashFor(String sid) {
        final raw = '$timestamp $sid $_youtubeMusicOrigin';
        return sha1.convert(utf8.encode(raw)).toString();
      }

      authParts.add('SAPISIDHASH ${timestamp}_${hashFor(sapisid)}');
      if (sapisid1p != null && sapisid1p.isNotEmpty) {
        authParts.add('SAPISID1PHASH ${timestamp}_${hashFor(sapisid1p)}');
      }
      if (sapisid3p != null && sapisid3p.isNotEmpty) {
        authParts.add('SAPISID3PHASH ${timestamp}_${hashFor(sapisid3p)}');
      }

      headers['Authorization'] = authParts.join(' ');
      headers['X-Origin'] = _youtubeMusicOrigin;
      headers['X-Goog-AuthUser'] = authUser;
      if (pageId.isNotEmpty) {
        headers['X-Goog-PageId'] = pageId;
      }

      if (cookie.isNotEmpty) {
        headers['Cookie'] = cookie;
      } else {
        headers['Cookie'] = 'SAPISID=$sapisid; __Secure-3PAPISID=$sapisid;';
      }
    } else if (cookie.isNotEmpty) {
      headers['Cookie'] = cookie;
      headers['X-Goog-AuthUser'] = authUser;
      if (pageId.isNotEmpty) {
        headers['X-Goog-PageId'] = pageId;
      }
    }

    return headers;
  }

  Map<String, dynamic>? _decodeJsonMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  Map? _findRendererRecursive(dynamic node, String key) {
    if (node is List) {
      for (final item in node) {
        final hit = _findRendererRecursive(item, key);
        if (hit != null) return hit;
      }
    } else if (node is Map) {
      if (node[key] is Map) return node[key] as Map;
      for (final val in node.values) {
        final hit = _findRendererRecursive(val, key);
        if (hit != null) return hit;
      }
    }
    return null;
  }

  String? _extractContinuationToken(dynamic node) {
    if (node is List) {
      for (final item in node) {
        final tok = _extractContinuationToken(item);
        if (tok != null && tok.isNotEmpty) return tok;
      }
    } else if (node is Map) {
      final nextCont = node['nextContinuationData']?['continuation']
          ?.toString();
      if (nextCont != null && nextCont.isNotEmpty) return nextCont;
      final cmdCont = node['continuationCommand']?['token']?.toString();
      if (cmdCont != null && cmdCont.isNotEmpty) return cmdCont;
      for (final val in node.values) {
        final tok = _extractContinuationToken(val);
        if (tok != null && tok.isNotEmpty) return tok;
      }
    }
    return null;
  }

  /// Fetches real signed-in Google / YouTube account display name and avatar via InnerTube account_menu.
  Future<Map<String, String?>> fetchUserProfile() async {
    try {
      final headers = await _buildHeaders();
      if (!headers.containsKey('Authorization') &&
          !headers.containsKey('Cookie')) {
        return {};
      }
      final res = await _dio.post(
        '$_youtubeiBaseUrl/account/account_menu',
        data: {'context': _webRemixContext},
        options: Options(
          headers: headers,
          validateStatus: (s) => s != null && s < 500,
        ),
      );

      if (res.statusCode == 200 && res.data != null) {
        final data = _decodeJsonMap(res.data);
        if (data == null) return {};
        final actions = data['actions'] as List?;
        dynamic header;
        if (actions != null && actions.isNotEmpty) {
          header =
              actions[0]?['openPopupAction']?['popup']?['multiPageMenuRenderer']?['header']?['activeAccountHeaderRenderer'];
        }
        header ??= _findRendererRecursive(data, 'activeAccountHeaderRenderer');
        if (header is Map) {
          final nameRuns = header['accountName']?['runs'] as List?;
          final name = nameRuns != null && nameRuns.isNotEmpty
              ? nameRuns[0]['text'] as String?
              : null;
          final thumbs = header['accountPhoto']?['thumbnails'] as List?;
          String? avatar;
          if (thumbs != null && thumbs.isNotEmpty) {
            final last = thumbs.last;
            if (last is Map) {
              avatar = last['url']?.toString();
            }
          }
          return {'displayName': name, 'avatarUrl': avatar};
        }
      }
    } catch (_) {}
    return {};
  }

  /// Fetches the authenticated user's personal YouTube Music playlists.
  Future<List<Playlist>> fetchUserPlaylists() async {
    for (final browseId in const [
      'FEmusic_liked_playlists',
      'FEmusic_library_landing',
    ]) {
      try {
        final headers = await _buildHeaders();
        final res = await _dio.post(
          '$_youtubeiBaseUrl/browse',
          data: {'context': _webRemixContext, 'browseId': browseId},
          options: Options(
            headers: headers,
            validateStatus: (s) => s != null && s < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final decoded = _decodeJsonMap(res.data);
          if (decoded != null) {
            final pls = _extractPlaylistsFromBrowse(decoded);
            if (pls.isNotEmpty) return pls;
          }
        }
      } catch (_) {}
    }
    return [];
  }

  String _normalizePlaylistBrowseId(String rawId) {
    var clean = rawId.trim();
    if (clean.contains('list=')) {
      final match = RegExp(r'[?&]list=([^&#\s]+)').firstMatch(clean);
      if (match != null && (match.group(1)?.isNotEmpty ?? false)) {
        clean = match.group(1)!;
      }
    }
    clean = clean.split('&').first.split('#').first.trim();
    if (clean.startsWith('VLVL')) {
      clean = clean.substring(2);
    }
    if (clean.startsWith('VL') ||
        clean.startsWith('FE') ||
        clean.startsWith('RD') ||
        clean.startsWith('OLAK') ||
        clean.startsWith('MPRE') ||
        clean.startsWith('MPLA') ||
        clean.startsWith('MPSL')) {
      return clean;
    }
    return 'VL$clean';
  }

  /// Fetches tracks inside any YouTube Music playlist (`VL...`, `PL...`, `FE...`, etc.),
  /// automatically trying authenticated browse, unauthenticated public browse, raw browse ID,
  /// and `music.youtube.com/playlist` HTML `initialData` fallback so playlists always hydrate.
  Future<List<Track>> fetchPlaylistTracks(
    String playlistId, {
    int maxPages = 6,
  }) async {
    final browseId = _normalizePlaylistBrowseId(playlistId);
    final rawListId = browseId.startsWith('VL')
        ? browseId.substring(2)
        : browseId;
    if (rawListId.isEmpty) return [];

    final candidateBrowseIds = <String>[
      browseId,
      if (rawListId != browseId &&
          !rawListId.startsWith('PL') &&
          !rawListId.startsWith('LL') &&
          !rawListId.startsWith('LM') &&
          !rawListId.startsWith('SE'))
        rawListId,
    ];

    // 1. Authenticated InnerTube WEB_REMIX browse (handles personal, private & public playlists)
    for (final bid in candidateBrowseIds) {
      final tracks = await _browsePlaylistPages(
        bid,
        authenticated: true,
        maxPages: maxPages,
      );
      if (tracks.isNotEmpty) return tracks;
    }

    // 2. Unauthenticated InnerTube WEB_REMIX browse (recovers immediately if stored cookies/authUser expired)
    for (final bid in candidateBrowseIds) {
      final tracks = await _browsePlaylistPages(
        bid,
        authenticated: false,
        maxPages: maxPages,
      );
      if (tracks.isNotEmpty) return tracks;
    }

    // 3. Direct music.youtube.com/playlist?list=... HTML initialData fallback (authenticated then public)
    for (final authed in const [true, false]) {
      final htmlTracks = await _fetchPlaylistTracksFromWebHtml(
        rawListId,
        authenticated: authed,
      );
      if (htmlTracks.isNotEmpty) return htmlTracks;
    }

    return [];
  }

  Future<List<Track>> _browsePlaylistPages(
    String browseId, {
    required bool authenticated,
    required int maxPages,
  }) async {
    final allTracks = <Track>[];
    final seenIds = <String>{};
    final seenTokens = <String>{};

    void appendTracks(List<Track> incoming) {
      for (final t in incoming) {
        if (t.id.isNotEmpty && seenIds.add(t.id)) {
          allTracks.add(t);
        }
      }
    }

    try {
      final headers = await _buildHeaders(authenticated: authenticated);
      final res = await _dio.post(
        '$_youtubeiBaseUrl/browse',
        data: {'context': _webRemixContext, 'browseId': browseId},
        options: Options(
          headers: headers,
          validateStatus: (s) => s != null && s < 500,
        ),
      );

      if (res.statusCode == 200 && res.data != null) {
        final decoded = _decodeJsonMap(res.data);
        if (decoded != null) {
          appendTracks(_extractTracksFromBrowse(decoded));
          var contToken = _extractContinuationToken(decoded);
          for (
            int page = 1;
            page < maxPages &&
                contToken != null &&
                contToken.isNotEmpty &&
                seenTokens.add(contToken);
            page++
          ) {
            final pageRes = await _dio.post(
              '$_youtubeiBaseUrl/browse',
              queryParameters: {'continuation': contToken, 'type': 'next'},
              data: {'context': _webRemixContext, 'continuation': contToken},
              options: Options(
                headers: headers,
                validateStatus: (s) => s != null && s < 500,
              ),
            );
            if (pageRes.statusCode != 200 || pageRes.data == null) break;
            final pageDecoded = _decodeJsonMap(pageRes.data);
            if (pageDecoded == null) break;
            final pageTracks = _extractTracksFromBrowse(pageDecoded);
            if (pageTracks.isEmpty) break;
            appendTracks(pageTracks);
            contToken = _extractContinuationToken(pageDecoded);
          }
        }
      }
    } catch (_) {}
    return allTracks;
  }

  Future<List<Track>> _fetchPlaylistTracksFromWebHtml(
    String rawListId, {
    required bool authenticated,
  }) async {
    try {
      final headers = <String, String>{
        'User-Agent': _webRemixUserAgent,
        'Accept-Language': 'en-US,en;q=0.9',
      };
      if (authenticated) {
        final cookie = sanitizeAndDeduplicateCookie(await _prefs.getYtCookie());
        if (cookie.isEmpty) return [];
        headers['Cookie'] = cookie;
      }

      final url =
          '$_youtubeMusicOrigin/playlist?list=${Uri.encodeComponent(rawListId)}';
      final res = await _dio.get<String>(
        url,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode != 200 || res.data == null || res.data!.isEmpty) {
        return [];
      }

      final html = res.data!;
      final matches = RegExp(
        r"initialData\.push\(\{.*?data:\s*'((?:\\.|[^'\\])*)'\s*\}\)",
        dotAll: true,
      ).allMatches(html);

      final collected = <Track>[];
      final seenIds = <String>{};
      for (final m in matches) {
        final escaped = m.group(1);
        if (escaped == null || escaped.isEmpty) continue;
        final unescaped = escaped.replaceAllMapped(
          RegExp(r"\\(?:x([0-9a-fA-F]{2})|(['\\]))"),
          (hx) {
            final hex2 = hx.group(1);
            if (hex2 != null) {
              return String.fromCharCode(int.parse(hex2, radix: 16));
            }
            return hx.group(2) ?? '';
          },
        );
        final decoded = _decodeJsonMap(unescaped);
        if (decoded == null) continue;
        for (final t in _extractTracksFromBrowse(decoded)) {
          if (t.id.isNotEmpty && seenIds.add(t.id)) {
            collected.add(t);
          }
        }
      }
      return collected;
    } catch (_) {
      return [];
    }
  }

  /// Fetches authenticated user's Liked Music tracks.
  Future<List<Track>> fetchLikedTracks() async {
    for (final id in const ['VLLM', 'LM', 'FEmusic_liked_videos']) {
      final tracks = await fetchPlaylistTracks(id, maxPages: 4);
      if (tracks.isNotEmpty) {
        return tracks.map((t) => t.copyWith(isFavorite: true)).toList();
      }
    }
    return [];
  }

  /// Fetches personalized Home Quick Picks & Recommendations (falls back to History, Explore, Charts).
  Future<List<Track>> fetchHomeRecommendations() async {
    final collected = <Track>[];
    final seenIds = <String>{};

    void addUnique(List<Track> list) {
      for (final t in list) {
        if (t.id.isNotEmpty && seenIds.add(t.id)) {
          collected.add(t);
        }
      }
    }

    for (final browseId in const ['FEmusic_home', 'FEmusic_history']) {
      try {
        final headers = await _buildHeaders();
        final res = await _dio.post(
          '$_youtubeiBaseUrl/browse',
          data: {'context': _webRemixContext, 'browseId': browseId},
          options: Options(
            headers: headers,
            validateStatus: (s) => s != null && s < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final decoded = _decodeJsonMap(res.data);
          if (decoded != null) {
            addUnique(_extractTracksFromBrowse(decoded));
            if (collected.length >= 12) return collected.take(30).toList();
          }
        }
      } catch (_) {}
    }

    if (collected.length >= 4) return collected;

    // Live public Explore & Charts tracks (real playable songs/MVs, never fake demo data)
    for (final browseId in const ['FEmusic_explore', 'FEmusic_charts']) {
      try {
        final headers = await _buildHeaders(authenticated: false);
        final res = await _dio.post(
          '$_youtubeiBaseUrl/browse',
          data: {'context': _webRemixContext, 'browseId': browseId},
          options: Options(
            headers: headers,
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        if (res.statusCode == 200 && res.data != null) {
          final decoded = _decodeJsonMap(res.data);
          if (decoded != null) {
            addUnique(_extractTracksFromBrowse(decoded));
            if (collected.isNotEmpty) return collected.take(30).toList();
          }
        }
      } catch (_) {}
    }

    // Live Global Top chart playlist fallback
    final chartTracks = await fetchPlaylistTracks(
      'VLPL4fGSI1pDJn6t3TXLGiiJdD-sZbrG3tG0',
    );
    if (chartTracks.isNotEmpty) {
      return chartTracks.take(25).toList();
    }

    return collected;
  }

  /// Extracts main-account titled shelves from YouTube Music Home (`FEmusic_home`)
  /// & Explore (`FEmusic_explore`), preserving shelf headers like "Quick picks",
  /// "Listen again", "Mixed for you", and "Trending", with both mixes & tracks.
  Future<List<FeaturedSection>> fetchHomeFeaturedSections() async {
    final sections = <FeaturedSection>[];
    final seenSectionTitles = <String>{};

    for (final browseId in const ['FEmusic_home', 'FEmusic_explore']) {
      try {
        final headers = await _buildHeaders();
        final res = await _dio.post(
          '$_youtubeiBaseUrl/browse',
          data: {'context': _webRemixContext, 'browseId': browseId},
          options: Options(
            headers: headers,
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        if (res.statusCode == 200 && res.data != null) {
          final decoded = _decodeJsonMap(res.data);
          if (decoded != null) {
            for (final sec in extractFeaturedSectionsFromBrowse(decoded)) {
              if (seenSectionTitles.add(sec.title.toLowerCase())) {
                sections.add(sec);
              }
            }
          }
        }
      } catch (_) {}
      if (sections.length >= 6) break;
    }

    return sections;
  }

  List<FeaturedSection> extractFeaturedSectionsFromBrowse(
    Map<String, dynamic> data,
  ) {
    final sections = <FeaturedSection>[];

    void walkShelves(dynamic node) {
      if (node is List) {
        for (final item in node) {
          walkShelves(item);
        }
        return;
      }
      if (node is! Map) return;

      final carousel = node['musicCarouselShelfRenderer'];
      final grid = node['musicGridRenderer'];
      final shelf = node['musicShelfRenderer'];
      final target =
          (carousel is Map ? carousel : null) ??
          (grid is Map ? grid : null) ??
          (shelf is Map ? shelf : null);

      if (target != null) {
        final headerObj = target['header'];
        final hdr =
            (headerObj is Map
                ? (headerObj['musicCarouselShelfBasicHeaderRenderer'] ??
                      headerObj['musicGridHeaderRenderer'])
                : null) ??
            target['title'];
        final dynamic rawTitleRuns = (hdr is Map && hdr['title'] is Map)
            ? hdr['title']['runs']
            : (hdr is Map ? hdr['runs'] : null);
        final titleRuns = rawTitleRuns is List ? rawTitleRuns : null;
        final title = titleRuns != null && titleRuns.isNotEmpty
            ? titleRuns.map((r) => r['text']?.toString() ?? '').join().trim()
            : '';

        if (title.isNotEmpty) {
          final rawItems =
              (target['contents'] ?? target['items']) as List? ?? const [];
          final tracks = <Track>[];
          final playlists = <Playlist>[];
          final seenTrackIds = <String>{};
          final seenPlIds = <String>{};

          for (final item in rawItems) {
            if (item is! Map) continue;
            final twoRow = item['musicTwoRowItemRenderer'];
            if (twoRow is Map) {
              final trMap = Map<String, dynamic>.from(twoRow);
              final track = _parseTwoRowTrack(trMap);
              if (track != null && seenTrackIds.add(track.id)) {
                tracks.add(track);
                continue;
              }
              final pl = _parseTwoRowPlaylist(trMap);
              if (pl != null && seenPlIds.add(pl.id)) {
                playlists.add(pl);
                continue;
              }
            }
            final resp = item['musicResponsiveListItemRenderer'];
            if (resp is Map) {
              final tr = _parseResponsiveListItem(
                Map<String, dynamic>.from(resp),
              );
              if (tr != null && seenTrackIds.add(tr.id)) {
                tracks.add(tr);
              }
            }
          }

          if (tracks.isNotEmpty || playlists.isNotEmpty) {
            sections.add(
              FeaturedSection(
                id: 'yt-sec-${sections.length}-${title.hashCode.abs()}',
                title: title,
                source: MusicSource.youtube,
                tracks: tracks,
                playlists: playlists,
              ),
            );
          }
        }
      }

      for (final val in node.values) {
        if (val is Map || val is List) walkShelves(val);
      }
    }

    walkShelves(data);
    return sections;
  }

  static List<FeaturedSection> featuredSectionsFromWebViewMaps(
    List<Map<String, dynamic>> rawSections,
  ) {
    return rawSections
        .map(FeaturedSection.fromMap)
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static List<Playlist> playlistsFromWebViewMaps(
    List<Map<String, dynamic>> rawList,
  ) {
    return rawList
        .map((m) {
          return Playlist(
            id: m['id']?.toString() ?? '',
            title: m['title']?.toString() ?? 'YouTube Music Playlist',
            description: m['description']?.toString(),
            artworkUrl: m['artworkUrl']?.toString(),
            trackCount: (m['trackCount'] as num?)?.toInt() ?? 0,
          );
        })
        .where((p) => p.id.isNotEmpty)
        .toList();
  }

  static List<Track> tracksFromWebViewMaps(
    List<Map<String, dynamic>> rawList, {
    bool isFavorite = false,
  }) {
    return rawList
        .map((m) {
          final rawId = m['id']?.toString() ?? '';
          return Track(
            id: rawId,
            title: m['title']?.toString() ?? 'Unknown Track',
            artist: m['artist']?.toString() ?? 'YouTube Artist',
            album: m['album']?.toString() ?? 'YouTube Music',
            duration: Duration(
              milliseconds: (m['durationMs'] as num?)?.toInt() ?? 200000,
            ),
            artworkUrl: m['artworkUrl']?.toString(),
            isFavorite: isFavorite || (m['isFavorite'] == true),
            source: MusicSource.youtube,
            audioFormat: 'AAC 256kbps Ad-Free',
          );
        })
        .where((t) => t.id.isNotEmpty)
        .toList();
  }

  @override
  Future<List<Track>> search(String query, {bool songsOnly = false}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    final collected = <Track>[];
    final seenIds = <String>{};

    void mergeTracks(List<Track> incoming) {
      for (final t in incoming) {
        if (t.id.isNotEmpty && seenIds.add(t.id)) {
          collected.add(t);
        }
      }
    }

    // Strategy 1: Public YouTube Music WEB_REMIX catalog search (Songs filter first for clean metadata)
    final songHits = await _searchWebRemix(cleanQuery, songsOnly: true);
    mergeTracks(songHits);

    // Strategy 2: Unfiltered WEB_REMIX catalog search if requested or songs returned sparse
    if (!songsOnly && collected.length < 4) {
      final generalHits = await _searchWebRemix(cleanQuery, songsOnly: false);
      mergeTracks(generalHits);
    }

    // Strategy 3: Fallback to standard YouTube WEB & ANDROID InnerTube search
    if (collected.isEmpty) {
      final webHits = await _searchStandardYouTube(cleanQuery);
      mergeTracks(webHits);
    }

    return collected;
  }

  Future<List<Track>> _searchWebRemix(
    String query, {
    required bool songsOnly,
  }) async {
    try {
      final headers = await _buildHeaders(authenticated: false);
      final body = <String, dynamic>{
        'context': _webRemixContext,
        'query': query,
        if (songsOnly) 'params': 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV',
      };

      final response = await _dio.post(
        '$_youtubeiBaseUrl/search',
        data: body,
        options: Options(
          headers: headers,
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
          validateStatus: (s) => s != null && s < 500,
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final rawData = _decodeJsonMap(response.data);
        if (rawData != null) {
          final tracks = <Track>[];
          _extractTracksFromSearch(rawData, tracks);
          return tracks;
        }
      }
    } catch (_) {}
    return [];
  }

  Future<List<Track>> _searchStandardYouTube(String query) async {
    for (final cfg in [
      {
        'headers': <String, String>{
          'Content-Type': 'application/json',
          'User-Agent': _androidUserAgent,
        },
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'androidSdkVersion': 34,
          'osName': 'Android',
          'osVersion': '14',
          'hl': 'en',
          'gl': 'US',
        },
      },
      {
        'headers': <String, String>{
          'Content-Type': 'application/json',
          'User-Agent': _webRemixUserAgent,
        },
        'client': {
          'clientName': 'WEB',
          'clientVersion': '2.20250101.00.00',
          'hl': 'en',
          'gl': 'US',
        },
      },
    ]) {
      try {
        final res = await _dio.post(
          'https://www.youtube.com/youtubei/v1/search',
          data: {
            'context': {'client': cfg['client']},
            'query': '$query song',
          },
          options: Options(
            headers: cfg['headers'] as Map<String, String>,
            receiveTimeout: const Duration(seconds: 8),
            sendTimeout: const Duration(seconds: 8),
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        if (res.statusCode == 200 && res.data != null) {
          final rawData = _decodeJsonMap(res.data);
          if (rawData != null) {
            final extracted = _extractStandardVideoResults(rawData);
            if (extracted.isNotEmpty) return extracted;
          }
        }
      } catch (_) {}
    }
    return [];
  }

  List<Track> _extractStandardVideoResults(Map<String, dynamic> data) {
    final results = <Track>[];
    final seenIds = <String>{};

    String runsText(dynamic field) {
      if (field is! Map) return '';
      final simple = field['simpleText']?.toString();
      if (simple != null && simple.isNotEmpty) return simple;
      final runs = field['runs'];
      if (runs is List) {
        return runs
            .whereType<Map>()
            .map((r) => r['text']?.toString() ?? '')
            .join();
      }
      return '';
    }

    void visit(dynamic node) {
      if (node is List) {
        for (final item in node) {
          visit(item);
        }
        return;
      }
      if (node is! Map) return;

      final vRenderer = node['videoRenderer'] ?? node['compactVideoRenderer'];
      if (vRenderer is Map) {
        final vid = vRenderer['videoId']?.toString() ?? '';
        final title = runsText(vRenderer['title'] ?? vRenderer['headline']);
        if (vid.isNotEmpty && title.isNotEmpty && seenIds.add(vid)) {
          final byline = runsText(
            vRenderer['longBylineText'] ??
                vRenderer['shortBylineText'] ??
                vRenderer['ownerText'],
          );
          final len = runsText(vRenderer['lengthText']);
          final thumbs = vRenderer['thumbnail']?['thumbnails'] as List?;
          String? thumbUrl;
          if (thumbs != null && thumbs.isNotEmpty) {
            final lastThumb = thumbs.last;
            if (lastThumb is Map) {
              thumbUrl = lastThumb['url']?.toString();
            }
          }
          results.add(
            Track(
              id: vid,
              title: title,
              artist: byline.isNotEmpty ? byline : 'YouTube Music',
              album: 'YouTube Music',
              duration: _parseDuration(len.isNotEmpty ? len : null),
              artworkUrl: thumbUrl,
              source: MusicSource.youtube,
              audioFormat: 'AAC 130kbps',
            ),
          );
        }
      }

      for (final value in node.values) {
        if (value is Map || value is List) {
          visit(value);
        }
      }
    }

    visit(data);
    return results;
  }

  static bool _isPlaylistBrowseId(String browseId) {
    if (browseId.isEmpty) return false;
    return browseId.startsWith('VL') ||
        browseId.startsWith('PL') ||
        browseId.startsWith('RD') ||
        browseId.startsWith('OLAK') ||
        browseId.startsWith('MPRE') ||
        browseId == 'LM';
  }

  List<Playlist> _extractPlaylistsFromBrowse(Map<String, dynamic> data) {
    final playlists = <Playlist>[];
    final seenIds = <String>{};

    void visit(dynamic node) {
      if (node is List) {
        for (final item in node) {
          visit(item);
        }
        return;
      }
      if (node is! Map) return;

      final twoRow = node['musicTwoRowItemRenderer'];
      if (twoRow is Map) {
        final pl = _parseTwoRowPlaylist(Map<String, dynamic>.from(twoRow));
        if (pl != null && !seenIds.contains(pl.id)) {
          seenIds.add(pl.id);
          playlists.add(pl);
        }
      }

      final resp = node['musicResponsiveListItemRenderer'];
      if (resp is Map) {
        final respMap = Map<String, dynamic>.from(resp);
        final col0 =
            respMap['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        var navBrowse = respMap['navigationEndpoint']?['browseEndpoint']?['browseId']
            ?.toString();
        if ((navBrowse == null || navBrowse.isEmpty) &&
            col0 != null &&
            col0.isNotEmpty) {
          final firstRun = col0.first;
          if (firstRun is Map) {
            navBrowse = firstRun['navigationEndpoint']?['browseEndpoint']?['browseId']
                ?.toString();
          }
        }
        final title = (col0 != null && col0.isNotEmpty)
            ? col0
                  .whereType<Map>()
                  .map((r) => r['text']?.toString() ?? '')
                  .join()
                  .trim()
            : null;
        if (navBrowse != null &&
            _isPlaylistBrowseId(navBrowse) &&
            title != null &&
            title.isNotEmpty &&
            !seenIds.contains(navBrowse)) {
          seenIds.add(navBrowse);
          playlists.add(
            Playlist(
              id: navBrowse,
              title: title,
              artworkUrl: _extractThumbnail(respMap['thumbnail']),
            ),
          );
        }
      }

      for (final value in node.values) {
        if (value is Map || value is List) {
          visit(value);
        }
      }
    }

    visit(data);
    return playlists;
  }

  Playlist? _parseTwoRowPlaylist(Map<String, dynamic> twoRow) {
    try {
      final runs = twoRow['title']?['runs'] as List?;
      final title = runs != null && runs.isNotEmpty
          ? runs[0]['text'] as String?
          : null;
      final browseId =
          twoRow['navigationEndpoint']?['browseEndpoint']?['browseId']
              as String?;
      if (title == null || browseId == null || !_isPlaylistBrowseId(browseId)) {
        return null;
      }

      final subRuns = twoRow['subtitle']?['runs'] as List?;
      final subtitle = subRuns != null && subRuns.isNotEmpty
          ? subRuns.map((r) => r['text']?.toString() ?? '').join()
          : 'YouTube Music Playlist';

      final thumb = _extractThumbnail(
        twoRow['thumbnailRenderer'] ?? twoRow['thumbnail'],
      );

      return Playlist(
        id: browseId,
        title: title,
        description: subtitle,
        artworkUrl: thumb,
      );
    } catch (_) {
      return null;
    }
  }

  List<Track> _extractTracksFromBrowse(Map<String, dynamic> data) {
    final tracks = <Track>[];
    final seenIds = <String>{};

    void visit(dynamic node) {
      if (node is List) {
        for (final item in node) {
          visit(item);
        }
        return;
      }
      if (node is! Map) return;

      final resp = node['musicResponsiveListItemRenderer'];
      if (resp is Map) {
        final track = _parseResponsiveListItem(Map<String, dynamic>.from(resp));
        if (track != null && !seenIds.contains(track.id)) {
          seenIds.add(track.id);
          tracks.add(track);
        }
      }

      final twoRow = node['musicTwoRowItemRenderer'];
      if (twoRow is Map) {
        final track = _parseTwoRowTrack(Map<String, dynamic>.from(twoRow));
        if (track != null && !seenIds.contains(track.id)) {
          seenIds.add(track.id);
          tracks.add(track);
        }
      }

      final pvr = node['playlistVideoRenderer'];
      if (pvr is Map) {
        final track = _parsePlaylistVideoRenderer(
          Map<String, dynamic>.from(pvr),
        );
        if (track != null && !seenIds.contains(track.id)) {
          seenIds.add(track.id);
          tracks.add(track);
        }
      }

      final ppvr = node['playlistPanelVideoRenderer'];
      if (ppvr is Map) {
        final track = _parsePlaylistVideoRenderer(
          Map<String, dynamic>.from(ppvr),
        );
        if (track != null && !seenIds.contains(track.id)) {
          seenIds.add(track.id);
          tracks.add(track);
        }
      }

      for (final value in node.values) {
        if (value is Map || value is List) {
          visit(value);
        }
      }
    }

    visit(data);
    return tracks;
  }

  Track? _parseTwoRowTrack(Map<String, dynamic> twoRow) {
    try {
      final navWatch = twoRow['navigationEndpoint']?['watchEndpoint'];
      final overlayWatch =
          twoRow['thumbnailOverlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint'];
      final videoId = (navWatch?['videoId'] ?? overlayWatch?['videoId'])
          ?.toString();
      if (videoId == null || videoId.isEmpty) return null;

      final titleRuns = twoRow['title']?['runs'] as List?;
      final title = titleRuns != null && titleRuns.isNotEmpty
          ? titleRuns[0]['text'] as String?
          : null;
      if (title == null || title.isEmpty) return null;

      final subRuns = twoRow['subtitle']?['runs'] as List?;
      String artist = 'YouTube Music';
      if (subRuns != null && subRuns.isNotEmpty) {
        final joined = subRuns
            .whereType<Map>()
            .map((r) => r['text']?.toString() ?? '')
            .where(
              (t) =>
                  t.trim().isNotEmpty &&
                  t.trim() != '•' &&
                  t.trim() != '·' &&
                  t.trim().toLowerCase() != 'song' &&
                  t.trim().toLowerCase() != 'video',
            )
            .toList();
        if (joined.isNotEmpty) artist = joined.first.trim();
      }

      final thumb = _extractThumbnail(
        twoRow['thumbnailRenderer'] ?? twoRow['thumbnail'],
      );

      return Track(
        id: videoId,
        title: title,
        artist: artist,
        album: 'YouTube Music',
        duration: const Duration(minutes: 3, seconds: 30),
        artworkUrl: thumb,
        source: MusicSource.youtube,
        audioFormat: 'AAC 256kbps Ad-Free',
      );
    } catch (_) {
      return null;
    }
  }

  void _extractTracksFromSearch(Map<String, dynamic> data, List<Track> tracks) {
    final seenIds = tracks.map((t) => t.id).toSet();

    try {
      final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'];
      final firstTab = (tabs is List && tabs.isNotEmpty) ? tabs.first : null;
      final contents =
          firstTab?['tabRenderer']?['content']?['sectionListRenderer']?['contents'];
      if (contents is! List) return;

      for (final section in contents) {
        if (section is! Map) continue;

        final card = section['musicCardShelfRenderer'];
        if (card is Map<String, dynamic>) {
          try {
            final cardRuns = card['title']?['runs'];
            final firstRun = (cardRuns is List && cardRuns.isNotEmpty)
                ? cardRuns.first
                : null;
            final videoId =
                card['onTap']?['watchEndpoint']?['videoId'] ??
                firstRun?['navigationEndpoint']?['watchEndpoint']?['videoId'];
            final title = firstRun?['text'] as String?;
            final subtitleRuns = card['subtitle']?['runs'] as List?;
            final subParts = subtitleRuns != null
                ? subtitleRuns
                      .whereType<Map>()
                      .map((r) => r['text']?.toString().trim() ?? '')
                      .where(
                        (s) =>
                            s.isNotEmpty &&
                            s != '•' &&
                            s != '·' &&
                            s.toLowerCase() != 'song' &&
                            s.toLowerCase() != 'video',
                      )
                      .toList()
                : <String>[];
            final artist = subParts.isNotEmpty
                ? subParts.first
                : 'YouTube Music';
            final thumb = _extractThumbnail(card['thumbnail']);

            if (videoId != null &&
                title != null &&
                seenIds.add(videoId.toString())) {
              tracks.add(
                Track(
                  id: videoId.toString(),
                  title: title,
                  artist: artist,
                  album: 'YouTube Music Spotlight',
                  duration: const Duration(minutes: 3, seconds: 30),
                  artworkUrl: thumb,
                  source: MusicSource.youtube,
                  audioFormat: 'AAC 130kbps / Opus',
                ),
              );
            }

            final cardItems = card['contents'];
            if (cardItems is List) {
              for (final ci in cardItems) {
                if (ci is! Map) continue;
                final r = ci['musicResponsiveListItemRenderer'];
                if (r is Map<String, dynamic>) {
                  final tr = _parseResponsiveListItem(r);
                  if (tr != null && seenIds.add(tr.id)) {
                    tracks.add(tr);
                  }
                }
              }
            }
          } catch (_) {}
        }

        final shelf =
            section['musicShelfRenderer'] ?? section['itemSectionRenderer'];
        if (shelf is Map) {
          final items = shelf['contents'];
          if (items is List) {
            for (final item in items) {
              if (item is! Map) continue;
              final renderer = item['musicResponsiveListItemRenderer'];
              if (renderer is Map<String, dynamic>) {
                final track = _parseResponsiveListItem(renderer);
                if (track != null && seenIds.add(track.id)) {
                  tracks.add(track);
                }
              }
            }
          }
        }
      }
    } catch (_) {}
  }

  Track? _parsePlaylistVideoRenderer(Map<String, dynamic> renderer) {
    try {
      final videoId =
          (renderer['videoId'] ??
                  renderer['navigationEndpoint']?['watchEndpoint']?['videoId'])
              ?.toString();
      if (videoId == null || videoId.isEmpty) return null;

      final runs = renderer['title']?['runs'] as List?;
      final title =
          (runs != null && runs.isNotEmpty
                  ? runs
                        .whereType<Map>()
                        .map((r) => r['text']?.toString() ?? '')
                        .join()
                        .trim()
                  : renderer['title']?['simpleText']?.toString())
              ?.trim();
      if (title == null || title.isEmpty) return null;

      final ownerRuns =
          (renderer['shortBylineText']?['runs'] ??
                  renderer['longBylineText']?['runs'])
              as List?;
      final artist = (ownerRuns != null && ownerRuns.isNotEmpty)
          ? (ownerRuns[0]?['text']?.toString().trim() ?? 'YouTube Music')
          : 'YouTube Music';

      final durText =
          renderer['lengthText']?['simpleText']?.toString() ??
          (renderer['lengthText']?['runs'] is List &&
                  (renderer['lengthText']['runs'] as List).isNotEmpty
              ? renderer['lengthText']['runs'][0]['text']?.toString()
              : null);
      final duration = durText != null
          ? _parseDuration(durText)
          : const Duration(minutes: 3, seconds: 20);

      return Track(
        id: videoId,
        title: title,
        artist: artist,
        album: 'YouTube Music',
        duration: duration,
        artworkUrl: _extractThumbnail(renderer['thumbnail']),
        source: MusicSource.youtube,
        audioFormat: 'AAC 256kbps Ad-Free',
      );
    } catch (_) {
      return null;
    }
  }

  Track? _parseResponsiveListItem(Map<String, dynamic> renderer) {
    try {
      final flexColumns = renderer['flexColumns'] as List?;
      if (flexColumns == null || flexColumns.isEmpty) return null;

      final col0TextObj =
          flexColumns[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
      final col0 = col0TextObj?['runs'] as List?;
      final title =
          (col0 != null && col0.isNotEmpty
                  ? col0
                        .whereType<Map>()
                        .map((r) => r['text']?.toString() ?? '')
                        .join()
                        .trim()
                  : col0TextObj?['simpleText']?.toString())
              ?.trim();

      String? videoId;
      if (col0 != null && col0.isNotEmpty && col0.first is Map) {
        final firstRun = col0.first as Map;
        final nav = firstRun['navigationEndpoint'];
        if (nav is Map) {
          videoId =
              (nav['watchEndpoint']?['videoId'] ??
                      nav['watchPlaylistEndpoint']?['videoId'])
                  ?.toString();
        }
      }
      videoId ??=
          renderer['playlistItemData']?['videoId']?.toString() ??
          renderer['navigationEndpoint']?['watchEndpoint']?['videoId']
              ?.toString() ??
          renderer['doubleClickCommand']?['watchEndpoint']?['videoId']
              ?.toString() ??
          renderer['overlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId']
              ?.toString();

      if ((videoId == null || videoId.isEmpty) && col0 != null) {
        for (final run in col0.whereType<Map>()) {
          final idCandidate =
              (run['navigationEndpoint']?['watchEndpoint']?['videoId'] ??
                      run['navigationEndpoint']?['watchPlaylistEndpoint']?['videoId'])
                  ?.toString();
          if (idCandidate != null && idCandidate.isNotEmpty) {
            videoId = idCandidate;
            break;
          }
        }
      }

      if ((videoId == null || videoId.isEmpty) &&
          renderer['menu']?['menuRenderer']?['items'] is List) {
        for (final item
            in (renderer['menu']['menuRenderer']['items'] as List)
                .whereType<Map>()) {
          final idCandidate =
              (item['menuNavigationItemRenderer']?['navigationEndpoint']?['watchEndpoint']?['videoId'] ??
                      item['menuServiceItemRenderer']?['serviceEndpoint']?['queueAddEndpoint']?['queueTarget']?['videoId'])
                  ?.toString();
          if (idCandidate != null && idCandidate.isNotEmpty) {
            videoId = idCandidate;
            break;
          }
        }
      }

      if (videoId == null ||
          videoId.isEmpty ||
          title == null ||
          title.isEmpty) {
        return null;
      }

      String artist = 'YouTube Music';
      String album = 'Single';
      Duration duration = const Duration(minutes: 3, seconds: 20);

      if (flexColumns.length > 1) {
        final col1 =
            flexColumns[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        if (col1 != null && col1.isNotEmpty) {
          final tokens = col1
              .whereType<Map>()
              .map((r) => (r['text']?.toString() ?? '').trim())
              .where(
                (t) =>
                    t.isNotEmpty &&
                    t != '•' &&
                    t != '·' &&
                    t.toLowerCase() != 'song' &&
                    t.toLowerCase() != 'video' &&
                    t.toLowerCase() != 'ep' &&
                    t.toLowerCase() != 'single' &&
                    t.toLowerCase() != 'album',
              )
              .toList();

          if (tokens.isNotEmpty) {
            final durPattern = RegExp(r'^\d+:\d{2}(:\d{2})?$');
            if (durPattern.hasMatch(tokens.last)) {
              duration = _parseDuration(tokens.last);
              tokens.removeLast();
            }
            if (tokens.isNotEmpty) {
              artist = tokens.first;
            }
            if (tokens.length > 1) {
              album = tokens[1];
            }
          }
        }
      }

      final fixedCols = renderer['fixedColumns'] as List?;
      if (fixedCols != null && fixedCols.isNotEmpty) {
        final durText =
            fixedCols[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text']
                as String?;
        if (durText != null) {
          duration = _parseDuration(durText);
        }
      }

      final thumb = _extractThumbnail(renderer['thumbnail']);

      return Track(
        id: videoId.toString(),
        title: title,
        artist: artist,
        album: album,
        duration: duration,
        artworkUrl: thumb,
        source: MusicSource.youtube,
        audioFormat: 'AAC 130kbps',
      );
    } catch (_) {
      return null;
    }
  }

  String? _extractThumbnail(dynamic thumbData) {
    if (thumbData is! Map) return null;
    final thumbs =
        thumbData['musicThumbnailRenderer']?['thumbnail']?['thumbnails']
            as List? ??
        thumbData['croppedSquareThumbnailRenderer']?['thumbnail']?['thumbnails']
            as List? ??
        thumbData['thumbnails'] as List?;
    if (thumbs != null && thumbs.isNotEmpty) {
      final last = thumbs.last;
      if (last is Map) {
        return last['url']?.toString();
      }
    }
    return null;
  }

  Duration _parseDuration(String? text) {
    if (text == null) return const Duration(minutes: 3, seconds: 30);
    final parts = text.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 3;
      final s = int.tryParse(parts[1]) ?? 30;
      return Duration(minutes: m, seconds: s);
    } else if (parts.length == 3) {
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      final s = int.tryParse(parts[2]) ?? 0;
      return Duration(hours: h, minutes: m, seconds: s);
    }
    return const Duration(minutes: 3, seconds: 30);
  }

  @override
  Future<String?> resolveAudioStreamUrl(
    Track track, {
    bool forceProgressive = false,
    bool forDownload = false,
  }) async {
    final isWindowsPlayback = !kIsWeb && Platform.isWindows && !forDownload;
    final useProgressive =
        forceProgressive || forDownload || isWindowsPlayback;
    if (!useProgressive &&
        track.streamUrl != null &&
        track.streamUrl!.isNotEmpty) {
      return track.streamUrl;
    }

    final videoId = track.id.startsWith('yt-')
        ? track.id.replaceFirst('yt-', '')
        : track.id;

    if (!useProgressive) {
      final cached = _streamUrlCache[videoId];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.url;
      }
    }

    String? cacheAndReturn(String? url) {
      if (!forDownload && url != null && url.isNotEmpty) {
        _streamUrlCache[videoId] = (
          url: url,
          expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );
      }
      return url;
    }

    final qualityPref = await _prefs.getAudioQuality();
    final isDataSaver = qualityPref.contains('Data Saver');
    final isStandard = qualityPref.contains('Standard');
    final targetMaxBitrate = isStandard && !forDownload ? 165000 : null;
    // Windows Media Foundation (just_audio_windows) handles progressive MP4 (ftypmp42)
    // reliably without DASH fypdash/container stalls, and full-GET downloads across all
    // OSes require progressive streams (adaptive streams frequently 403 without PoToken).
    final preferProgFirst =
        useProgressive || isDataSaver || (!kIsWeb && Platform.isWindows);
    final preferHighest = forDownload || !isDataSaver;

    // Strategy 1: ANDROID 20.10.38 unauthenticated (fastest & most reliable past 1MB)
    final androidUrl = await _resolveWithClient(
      videoId: videoId,
      clientName: 'ANDROID',
      clientVersion: '20.10.38',
      userAgent: _androidUserAgent,
      androidSdkVersion: 34,
      sendAuthHeaders: false,
      preferProgressiveFormats: preferProgFirst,
      highestBitrate: preferHighest,
      targetMaxBitrateBps: targetMaxBitrate,
      verifyFullGet: forDownload,
    );
    if (androidUrl != null) return cacheAndReturn(androidUrl);

    // Strategy 2: ANDROID 20.10.38 authenticated (for age/library-gated tracks)
    final androidAuthedUrl = await _resolveWithClient(
      videoId: videoId,
      clientName: 'ANDROID',
      clientVersion: '20.10.38',
      userAgent: _androidUserAgent,
      androidSdkVersion: 34,
      sendAuthHeaders: true,
      preferProgressiveFormats: preferProgFirst,
      highestBitrate: preferHighest,
      targetMaxBitrateBps: targetMaxBitrate,
      verifyFullGet: forDownload,
    );
    if (androidAuthedUrl != null) return cacheAndReturn(androidAuthedUrl);

    // Strategy 3: IOS 21.03.1 fallback
    final iosUrl = await _resolveWithClient(
      videoId: videoId,
      clientName: 'IOS',
      clientVersion: '21.03.1',
      userAgent: _iosUserAgent,
      sendAuthHeaders: false,
      preferProgressiveFormats: preferProgFirst,
      highestBitrate: preferHighest,
      targetMaxBitrateBps: targetMaxBitrate,
      verifyFullGet: forDownload,
    );
    if (iosUrl != null) return cacheAndReturn(iosUrl);

    // Strategy 4: ANDROID_VR fallback
    return cacheAndReturn(
      await _resolveWithClient(
        videoId: videoId,
        clientName: 'ANDROID_VR',
        clientVersion: '1.56.21',
        userAgent: _androidVrUserAgent,
        sendAuthHeaders: false,
        preferProgressiveFormats: preferProgFirst,
        highestBitrate: preferHighest,
        targetMaxBitrateBps: targetMaxBitrate,
        verifyFullGet: forDownload,
      ),
    );
  }

  Future<bool> _isUrlDirectlyPlayable(
    String url, {
    bool checkPast1Mb = false,
    bool verifyFullGet = false,
    String? userAgent,
  }) async {
    try {
      if (verifyFullGet) {
        final reqHeaders = <String, String>{};
        if (userAgent != null && userAgent.isNotEmpty) {
          reqHeaders['User-Agent'] = userAgent;
        }
        final res = await _dio.get<ResponseBody>(
          url,
          options: Options(
            responseType: ResponseType.stream,
            headers: reqHeaders,
            receiveTimeout: const Duration(seconds: 6),
            sendTimeout: const Duration(seconds: 4),
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        try {
          await res.data?.stream.listen((_) {}).cancel();
        } catch (_) {}
        if (res.statusCode != 200) return false;
        final ct =
            (res.headers.value('content-type') ?? '').toLowerCase().trim();
        if (ct.contains('mpegurl') ||
            ct.contains('text/') ||
            ct.contains('html') ||
            ct.contains('json')) {
          return false;
        }
        if (checkPast1Mb) {
          final rangeHeaders = <String, String>{
            'Range': 'bytes=2097152-2098175',
          };
          if (userAgent != null && userAgent.isNotEmpty) {
            rangeHeaders['User-Agent'] = userAgent;
          }
          final res2 = await _dio.get<List<int>>(
            url,
            options: Options(
              responseType: ResponseType.bytes,
              headers: rangeHeaders,
              receiveTimeout: const Duration(seconds: 4),
              sendTimeout: const Duration(seconds: 4),
              validateStatus: (s) => s != null && s < 500,
            ),
          );
          if (res2.statusCode != 206 &&
              res2.statusCode != 200 &&
              res2.statusCode != 416) {
            return false;
          }
        }
        return true;
      }

      final reqHeaders = <String, String>{'Range': 'bytes=0-1023'};
      if (userAgent != null && userAgent.isNotEmpty) {
        reqHeaders['User-Agent'] = userAgent;
      }
      final res = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: reqHeaders,
          receiveTimeout: const Duration(seconds: 4),
          sendTimeout: const Duration(seconds: 4),
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode != 200 && res.statusCode != 206) {
        return false;
      }
      if (checkPast1Mb) {
        final rangeHeaders = <String, String>{'Range': 'bytes=1048576-1049599'};
        if (userAgent != null && userAgent.isNotEmpty) {
          rangeHeaders['User-Agent'] = userAgent;
        }
        final res2 = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: rangeHeaders,
            receiveTimeout: const Duration(seconds: 4),
            sendTimeout: const Duration(seconds: 4),
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        if (res2.statusCode != 206 &&
            res2.statusCode != 200 &&
            res2.statusCode != 416) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _resolveWithClient({
    required String videoId,
    required String clientName,
    required String clientVersion,
    required String userAgent,
    int? androidSdkVersion,
    bool sendAuthHeaders = true,
    bool preferProgressiveFormats = false,
    bool highestBitrate = true,
    int? targetMaxBitrateBps,
    bool verifyFullGet = false,
  }) async {
    try {
      final headers = sendAuthHeaders
          ? await _buildHeaders(userAgent: userAgent)
          : <String, String>{
              'Content-Type': 'application/json',
              'User-Agent': userAgent,
            };
      final clientMap = <String, dynamic>{
        'clientName': clientName,
        'clientVersion': clientVersion,
        'hl': 'en',
        'gl': 'US',
        if (androidSdkVersion != null) ...{
          'androidSdkVersion': androidSdkVersion,
          'osName': 'Android',
          'osVersion': '14',
        },
      };
      final body = {
        'context': {'client': clientMap},
        'videoId': videoId,
      };

      final response = await _dio.post(
        _youtubePlayerUrl,
        data: body,
        options: Options(
          headers: headers,
          validateStatus: (s) => s != null && s < 500,
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = _decodeJsonMap(response.data);
        if (data == null) return null;
        final streamingData = data['streamingData'] as Map<String, dynamic>?;
        if (streamingData == null) return null;

        Future<String?> pickProgressiveMp4() async {
          final progressive = streamingData['formats'] as List?;
          if (progressive == null) return null;
          final mp4Candidates = <Map<String, dynamic>>[];
          for (final fmt in progressive) {
            if (fmt is Map<String, dynamic>) {
              final mime = (fmt['mimeType'] as String?) ?? '';
              final url = fmt['url'] as String?;
              if (url != null &&
                  url.isNotEmpty &&
                  (mime.contains('mp4') || fmt['itag'] == 18)) {
                mp4Candidates.add(fmt);
              }
            }
          }
          mp4Candidates.sort((a, b) {
            final brA = (a['bitrate'] as num?)?.toInt() ?? 0;
            final brB = (b['bitrate'] as num?)?.toInt() ?? 0;
            if (highestBitrate) {
              return brB.compareTo(brA);
            }
            final aIs18 = a['itag'] == 18;
            final bIs18 = b['itag'] == 18;
            if (aIs18 != bIs18) return aIs18 ? -1 : 1;
            return brA.compareTo(brB);
          });
          final useCustomUaForProbe =
              !( !kIsWeb && Platform.isWindows && !verifyFullGet );
          for (final candidate in mp4Candidates) {
            final url = candidate['url'] as String?;
            if (url != null &&
                await _isUrlDirectlyPlayable(
                  url,
                  verifyFullGet: verifyFullGet,
                  userAgent: useCustomUaForProbe ? userAgent : null,
                )) {
              return url;
            }
          }
          return null;
        }

        Future<String?> pickAdaptiveAudio() async {
          final adaptiveFormats = streamingData['adaptiveFormats'] as List?;
          if (adaptiveFormats == null) return null;
          final audioStreams = <Map<String, dynamic>>[];
          for (final fmt in adaptiveFormats) {
            if (fmt is Map<String, dynamic>) {
              final mime = (fmt['mimeType'] as String?) ?? '';
              final url = fmt['url'] as String?;
              if (mime.startsWith('audio/') && url != null && url.isNotEmpty) {
                audioStreams.add(fmt);
              }
            }
          }
          if (audioStreams.isEmpty) return null;

          // Prefer audio/mp4 (AAC M4A) over WebM across all platforms because
          // WebM (itag=251) frequently returns 403 Forbidden without PoToken and
          // audio/mp4 decodes reliably on Windows, macOS, iOS, Android & Linux.
          audioStreams.sort((a, b) {
            final aMp4 = ((a['mimeType'] as String?) ?? '').contains(
              'audio/mp4',
            );
            final bMp4 = ((b['mimeType'] as String?) ?? '').contains(
              'audio/mp4',
            );
            if (aMp4 != bMp4) return aMp4 ? -1 : 1;
            final brA = (a['bitrate'] as num?)?.toInt() ?? 0;
            final brB = (b['bitrate'] as num?)?.toInt() ?? 0;
            if (targetMaxBitrateBps != null) {
              final aUnder = brA <= targetMaxBitrateBps;
              final bUnder = brB <= targetMaxBitrateBps;
              if (aUnder != bUnder) return aUnder ? -1 : 1;
              return aUnder ? brB.compareTo(brA) : brA.compareTo(brB);
            }
            return highestBitrate ? brB.compareTo(brA) : brA.compareTo(brB);
          });

          // Windows Media Foundation (just_audio_windows) sends neither Android UA
          // nor custom Range headers on playback and stalls forever on `ftypdash`.
          // Probe without custom UA and require Full-GET so broken DASH fails fast.
          final isWinPlay = !kIsWeb && Platform.isWindows && !verifyFullGet;
          for (final candidate in audioStreams.take(2)) {
            final url = candidate['url'] as String?;
            if (url != null &&
                await _isUrlDirectlyPlayable(
                  url,
                  checkPast1Mb: true,
                  verifyFullGet: verifyFullGet || isWinPlay,
                  userAgent: isWinPlay ? null : userAgent,
                )) {
              return url;
            }
          }
          return null;
        }

        if (preferProgressiveFormats) {
          // Windows Media Foundation & Full-GET downloads require progressive MP4
          // (itag 22/18, `ftypmp42`) first to avoid DASH container/403 stalls.
          final progUrl = await pickProgressiveMp4();
          if (progUrl != null) return progUrl;
          final fallbackAdaptive = await pickAdaptiveAudio();
          if (fallbackAdaptive != null) return fallbackAdaptive;
          return null;
        } else {
          final hiResUrl = await pickAdaptiveAudio();
          if (hiResUrl != null) return hiResUrl;
          return await pickProgressiveMp4();
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<List<Track>> getFeaturedTracks() async {
    return fetchHomeRecommendations();
  }

  @override
  Future<List<Album>> getFeaturedAlbums() async {
    return const [];
  }

  @override
  Future<List<Playlist>> getCuratedPlaylists() async {
    for (final browseId in const ['FEmusic_charts', 'FEmusic_explore']) {
      try {
        final headers = await _buildHeaders(authenticated: false);
        final res = await _dio.post(
          '$_youtubeiBaseUrl/browse',
          data: {'context': _webRemixContext, 'browseId': browseId},
          options: Options(
            headers: headers,
            validateStatus: (s) => s != null && s < 500,
          ),
        );

        if (res.statusCode == 200 && res.data != null) {
          final decoded = _decodeJsonMap(res.data);
          if (decoded != null) {
            final playlists = _extractPlaylistsFromBrowse(decoded);
            if (playlists.isNotEmpty) return playlists.take(10).toList();
          }
        }
      } catch (_) {}
    }

    return const [];
  }

  @override
  Future<List<Track>> getRadioStation(String genreOrMood) async {
    final results = await search(genreOrMood, songsOnly: true);
    if (results.isNotEmpty) return results.take(20).toList();
    return search(genreOrMood);
  }
}
