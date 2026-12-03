import 'dart:ui';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/auth/streaming_accounts_controller.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../providers/innertube_music_provider.dart';
import '../../shared/models/featured_section.dart';
import '../../shared/models/playlist.dart';
import '../../shared/models/track.dart';
import '../../shared/widgets/muxis_button.dart';
import '../../shared/widgets/muxis_card.dart';
import '../../shared/widgets/muxis_glass_card.dart';
import '../../shared/widgets/muxis_scroll_view.dart';
import '../../shared/widgets/muxis_track_row.dart';
import '../auth/auth_dialog.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onNavigate;

  const HomeScreen({super.key, required this.onNavigate});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final InnerTubeMusicProvider _ytProvider = InnerTubeMusicProvider();
  List<Track> _trendingTracks = [];
  bool _loadingTrending = true;

  @override
  void initState() {
    super.initState();
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    try {
      final tracks = await _ytProvider.fetchHomeRecommendations();
      if (mounted) {
        setState(() {
          _trendingTracks = tracks;
          _loadingTrending = false;
        });
        if (tracks.isNotEmpty) {
          ref.read(playbackServiceProvider.notifier).seedIdleQueueIfEmpty(tracks);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loadingTrending = false);
    }
  }

  Future<void> _connectPlatform(String platform) async {
    final notifier = ref.read(streamingAccountsProvider.notifier);
    final res = platform == 'spotify'
        ? await notifier.connectSpotifyWithBrowser(context)
        : (platform == 'soundcloud'
              ? await notifier.connectSoundCloudWithBrowser(context)
              : await notifier.connectYouTubeWithBrowser(context));

    if (!mounted) return;
    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Connected to ${res.platform} as ${res.displayName}! Synced ${res.playlistsImported} playlists & ${res.tracksImported} tracks.',
          ),
          backgroundColor: MuxisColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (res.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.errorMessage!),
          backgroundColor: MuxisColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(playbackServiceProvider.select((s) => s.queue));
    final playingTrackId = ref.watch(
      playbackServiceProvider.select((s) => s.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackServiceProvider.select((s) => s.isPlaying),
    );
    final audioService = ref.read(playbackServiceProvider.notifier);
    final accounts = ref.watch(streamingAccountsProvider);
    final authState = ref.watch(authServiceProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return MuxisScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // --- 1. HERO FEATURED PRISMATIC BANNER ---
          LayoutBuilder(
            builder: (context, heroConstraints) {
              final compactHero = heroConstraints.maxWidth < 560;
              final accent = MuxisColors.accent(isDark);
              final secondary = MuxisColors.teal(isDark);
              final useBlur =
                  kIsWeb ||
                  (defaultTargetPlatform != TargetPlatform.android &&
                      defaultTargetPlatform != TargetPlatform.iOS);
              final heroBody = Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xF0090E1A), Color(0xEC111829)]
                              : const [Color(0xF5FFFFFF), Color(0xEDF1F6FB)],
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            top: -70,
                            right: -40,
                            child: IgnorePointer(
                              child: Container(
                                width: 220,
                                height: 220,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      accent.withValues(
                                        alpha: isDark ? 0.24 : 0.15,
                                      ),
                                      secondary.withValues(
                                        alpha: isDark ? 0.10 : 0.06,
                                      ),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.all(compactHero ? 18 : 26),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Row(
                                        children: [
                                          if (compactHero) ...[
                                            SizedBox(
                                              width: 44,
                                              height: 44,
                                              child: Image.asset(
                                                'assets/brand/app_icon_1024.png',
                                                fit: BoxFit.contain,
                                                filterQuality:
                                                    FilterQuality.high,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                          ],
                                          Expanded(
                                            child: Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                _heroBadge(
                                                  accounts.hasAnyConnected
                                                      ? '${accounts.connectedCount} STREAM PLATFORM${accounts.connectedCount > 1 ? 'S' : ''} LINKED'
                                                      : 'MULTI-PLATFORM AD-FREE AUDIO',
                                                  isDark: isDark,
                                                  dotColor: accent,
                                                ),
                                                if (accounts
                                                    .youtube.isConnected)
                                                  _heroBadge(
                                                    'YT MUSIC LIVE',
                                                    isDark: isDark,
                                                    dotColor:
                                                        MuxisColors.youtubeRed,
                                                  ),
                                                if (accounts
                                                    .spotify.isConnected)
                                                  _heroBadge(
                                                    'SPOTIFY BRIDGE LIVE',
                                                    isDark: isDark,
                                                    dotColor:
                                                        MuxisColors
                                                            .spotifyGreen,
                                                  ),
                                                if (accounts
                                                    .soundcloud.isConnected)
                                                  _heroBadge(
                                                    'SOUNDCLOUD LIVE',
                                                    isDark: isDark,
                                                    dotColor: MuxisColors
                                                        .soundcloudOrange,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: compactHero ? 10 : 12),
                                      Text(
                                        'Prismatic Horizons',
                                        style: TextStyle(
                                          fontSize: compactHero ? 22 : 29,
                                          fontWeight: FontWeight.w900,
                                          color: MuxisColors.textPrimary(
                                            isDark,
                                          ),
                                          letterSpacing: -0.5,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        accounts.hasAnyConnected
                                            ? 'Your connected streaming libraries are synced below and ready for instant ad-free playback & offline downloads.'
                                            : 'Sign in through the web browser to link YouTube Music, Spotify, and SoundCloud and stream seamlessly without ads.',
                                        maxLines: compactHero ? 3 : 2,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: MuxisColors.textSecondary(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: compactHero ? 14 : 18),
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 8,
                                        children: [
                                          MuxisButton(
                                            label: 'Play Spotlight',
                                            icon: Icon(
                                              Icons.play_arrow_rounded,
                                              color: isDark
                                                  ? Colors.black
                                                  : Colors.white,
                                            ),
                                            variant: MuxisButtonVariant.primary,
                                            height: compactHero ? 34 : 38,
                                            onPressed: () {
                                              if (queue.isNotEmpty) {
                                                audioService.playTrack(
                                                  queue[0],
                                                );
                                              } else if (accounts
                                                  .youtube
                                                  .recommendedTracks
                                                  .isNotEmpty) {
                                                audioService.playTrack(
                                                  accounts
                                                      .youtube
                                                      .recommendedTracks[0],
                                                  newQueue: accounts
                                                      .youtube
                                                      .recommendedTracks,
                                                );
                                              } else if (accounts
                                                  .spotify
                                                  .recommendedTracks
                                                  .isNotEmpty) {
                                                audioService.playTrack(
                                                  accounts
                                                      .spotify
                                                      .recommendedTracks[0],
                                                  newQueue: accounts
                                                      .spotify
                                                      .recommendedTracks,
                                                );
                                              } else if (accounts
                                                  .soundcloud
                                                  .recommendedTracks
                                                  .isNotEmpty) {
                                                audioService.playTrack(
                                                  accounts
                                                      .soundcloud
                                                      .recommendedTracks[0],
                                                  newQueue: accounts
                                                      .soundcloud
                                                      .recommendedTracks,
                                                );
                                              } else if (_trendingTracks
                                                  .isNotEmpty) {
                                                audioService.playTrack(
                                                  _trendingTracks[0],
                                                  newQueue: _trendingTracks,
                                                );
                                              } else {
                                                audioService.play();
                                              }
                                            },
                                          ),
                                          MuxisButton(
                                            label: 'Search Catalog',
                                            variant:
                                                MuxisButtonVariant.secondary,
                                            height: compactHero ? 34 : 38,
                                            onPressed: () =>
                                                widget.onNavigate(2),
                                          ),
                                          if (!authState.isAuthenticated)
                                            MuxisButton(
                                              label: 'Cloud Sign In',
                                              icon: Icon(
                                                Icons.cloud_outlined,
                                                size: 16,
                                                color: MuxisColors.textPrimary(
                                                  isDark,
                                                ),
                                              ),
                                              variant: MuxisButtonVariant
                                                  .liquidGlass,
                                              height: compactHero ? 34 : 38,
                                              onPressed: () => showDialog(
                                                context: context,
                                                builder: (_) =>
                                                    const AuthDialog(),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (!compactHero) ...[
                                  const SizedBox(width: 24),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 108,
                                        height: 90,
                                        child: Image.asset(
                                          'assets/brand/app_icon_1024.png',
                                          fit: BoxFit.contain,
                                          filterQuality: FilterQuality.high,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'by A Leaf',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.0,
                                          color: MuxisColors.textSecondary(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );

              return Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(compactHero ? 20 : 24),
                  gradient: MuxisGradients.activeHero(isDark),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: isDark ? 0.24 : 0.16),
                      blurRadius: 34,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    compactHero ? 18.5 : 22.5,
                  ),
                  child: useBlur
                      ? BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                          child: heroBody,
                        )
                      : heroBody,
                ),
              );
            },
          ),

          const SizedBox(height: 28),

          // --- 2. QUICK CONNECT PLATFORM BANNER (Shown when < 3 platforms linked) ---
          if (!accounts.youtube.isConnected ||
              !accounts.spotify.isConnected ||
              !accounts.soundcloud.isConnected)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  accounts.hasAnyConnected
                      ? 'Link Another Platform'
                      : 'Connect Streaming Platforms',
                  style: MuxisTypography.sectionHeading(isDark: isDark),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final unlinkedCount =
                        (!accounts.youtube.isConnected ? 1 : 0) +
                        (!accounts.spotify.isConnected ? 1 : 0) +
                        (!accounts.soundcloud.isConnected ? 1 : 0);
                    final cols =
                        unlinkedCount == 3 && constraints.maxWidth >= 900
                        ? 3
                        : (unlinkedCount >= 2 && constraints.maxWidth >= 640
                              ? 2
                              : 1);
                    final cardWidth = cols == 1
                        ? constraints.maxWidth
                        : (constraints.maxWidth - 16 * (cols - 1)) / cols;
                    return Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      children: [
                        if (!accounts.youtube.isConnected)
                          SizedBox(
                            width: cardWidth,
                            child: _buildConnectPlatformCard(
                              title: 'YouTube Music',
                              subtitle: 'Browser sign-in • Sync playlists, likes & ad-free 256kbps',
                              icon: Icons.smart_display_rounded,
                              gradient: MuxisGradients.youtubePlatformGradient,
                              isLoading: accounts.youtube.isSyncing,
                              isDark: isDark,
                              onConnect: () => _connectPlatform('youtube'),
                            ),
                          ),
                        if (!accounts.spotify.isConnected)
                          SizedBox(
                            width: cardWidth,
                            child: _buildConnectPlatformCard(
                              title: 'Spotify',
                              subtitle: 'Browser sign-in • Import your playlists & stream via audio bridge',
                              icon: Icons.graphic_eq_rounded,
                              gradient: MuxisGradients.spotifyPlatformGradient,
                              isLoading: accounts.spotify.isSyncing,
                              isDark: isDark,
                              onConnect: () => _connectPlatform('spotify'),
                            ),
                          ),
                        if (!accounts.soundcloud.isConnected)
                          SizedBox(
                            width: cardWidth,
                            child: _buildConnectPlatformCard(
                              title: 'SoundCloud',
                              subtitle: 'Browser sign-in • Stream mixes, likes, charts & curated picks',
                              icon: Icons.cloud_queue_rounded,
                              gradient:
                                  MuxisGradients.soundcloudPlatformGradient,
                              isLoading: accounts.soundcloud.isSyncing,
                              isDark: isDark,
                              onConnect: () => _connectPlatform('soundcloud'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 30),
              ],
            ),

          // --- 3. DYNAMIC LINKED STREAMING SECTION(S) ---
          if (accounts.youtube.isConnected) ...[
            _buildLinkedPlatformSection(
              title: 'YouTube Music — Your Stream Hub',
              subtitle:
                  '${accounts.youtube.displayName ?? 'Connected'} • ${accounts.youtube.playlists.length} Playlists',
              brandColor: MuxisColors.youtubeRed,
              tracks: accounts.youtube.recommendedTracks.isNotEmpty
                  ? accounts.youtube.recommendedTracks
                  : accounts.youtube.likedTracks,
              playlists: accounts.youtube.playlists,
              featuredSections: accounts.youtube.featuredSections,
              navDestination: 11,
              isDark: isDark,
              audioService: audioService,
            ),
            const SizedBox(height: 32),
          ],

          if (accounts.spotify.isConnected) ...[
            _buildLinkedPlatformSection(
              title: 'Spotify — Your Stream Hub',
              subtitle:
                  '${accounts.spotify.displayName ?? 'Connected'} • ${accounts.spotify.playlists.length} Playlists',
              brandColor: MuxisColors.spotifyGreen,
              tracks: accounts.spotify.recommendedTracks.isNotEmpty
                  ? accounts.spotify.recommendedTracks
                  : accounts.spotify.likedTracks,
              playlists: accounts.spotify.playlists,
              featuredSections: accounts.spotify.featuredSections,
              navDestination: 12,
              isDark: isDark,
              audioService: audioService,
            ),
            const SizedBox(height: 32),
          ],

          if (accounts.soundcloud.isConnected) ...[
            _buildLinkedPlatformSection(
              title: 'SoundCloud — Your Stream Hub',
              subtitle:
                  '${accounts.soundcloud.displayName ?? 'Connected'} • ${accounts.soundcloud.playlists.length} Sets',
              brandColor: MuxisColors.soundcloudOrange,
              tracks: accounts.soundcloud.recommendedTracks.isNotEmpty
                  ? accounts.soundcloud.recommendedTracks
                  : accounts.soundcloud.likedTracks,
              playlists: accounts.soundcloud.playlists,
              featuredSections: accounts.soundcloud.featuredSections,
              navDestination: 13,
              isDark: isDark,
              audioService: audioService,
            ),
            const SizedBox(height: 32),
          ],

          // --- 4. TRENDING WORLDWIDE SPOTLIGHT ---
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Trending Worldwide (Ad-Free Streaming)',
                style: MuxisTypography.sectionHeading(isDark: isDark),
              ),
              TextButton(
                onPressed: () => widget.onNavigate(1),
                child: Text(
                  'Explore All Stations',
                  style: TextStyle(
                    color: MuxisColors.accent(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (_loadingTrending)
            const Center(child: CircularProgressIndicator())
          else if (_trendingTracks.isEmpty)
            MuxisGlassCard(
              padding: const EdgeInsets.all(20),
              borderRadius: 16,
              child: Text(
                'Unable to load live trending tracks right now. Try Search or sync a streaming account above.',
                style: TextStyle(
                  fontSize: 13,
                  color: MuxisColors.textSecondary(isDark),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final visible = _trendingTracks.take(12).toList();
                final spacing = constraints.maxWidth < 520 ? 12.0 : 16.0;
                final cardWidth = _responsiveCardWidth(constraints.maxWidth);
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: visible.map((track) {
                    return MuxisCard(
                      width: cardWidth,
                      title: track.title,
                      subtitle: track.artist,
                      artworkUrl: track.artworkUrl,
                      onTap: () => audioService.playTrack(
                        track,
                        newQueue: _trendingTracks,
                      ),
                      onPlayTap: () => audioService.playTrack(
                        track,
                        newQueue: _trendingTracks,
                      ),
                    );
                  }).toList(),
                );
              },
            ),

          const SizedBox(height: 30),

          // --- 5. QUEUED TRACKS LIST ---
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Active Audio Queue',
                style: MuxisTypography.sectionHeading(isDark: isDark),
              ),
              TextButton(
                onPressed: () => widget.onNavigate(4),
                child: Text(
                  'View Local Library',
                  style: TextStyle(
                    color: MuxisColors.accent(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (queue.isEmpty)
            MuxisGlassCard(
              padding: EdgeInsets.all(isMobile ? 16 : 22),
              borderRadius: 16,
              child: Wrap(
                spacing: 14,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.playlist_play_rounded,
                        size: 32,
                        color: MuxisColors.accent(isDark),
                      ),
                      const SizedBox(width: 14),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Queue is Ready',
                              style: MuxisTypography.cardTitle(isDark: isDark),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap any track above or open a linked streaming platform to listen immediately.',
                              style: TextStyle(
                                fontSize: 12,
                                color: MuxisColors.textSecondary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  MuxisButton(
                    label: 'Play Trending',
                    variant: MuxisButtonVariant.primary,
                    height: 36,
                    onPressed: () {
                      if (_trendingTracks.isNotEmpty) {
                        audioService.playTrack(
                          _trendingTracks[0],
                          newQueue: _trendingTracks,
                        );
                      }
                    },
                  ),
                ],
              ),
            )
          else
            ...List.generate(queue.take(10).length, (i) {
              final track = queue[i];
              return MuxisTrackRow(
                track: track,
                index: i,
                isPlaying: playingTrackId == track.id && isPlaying,
                onTap: () => audioService.playTrack(track),
                onFavoriteTap: () => audioService.toggleFavoriteTrack(track),
              );
            }),
        ],
      ),
    );
  }

  static double _responsiveCardWidth(double availableWidth) {
    final bool isCompact = availableWidth < 520;
    final double spacing = isCompact ? 12.0 : 16.0;
    final double target = isCompact ? 152.0 : 172.0;
    final cols = ((availableWidth + spacing) / (target + spacing))
        .floor()
        .clamp(2, 7);
    return ((availableWidth - spacing * (cols - 1)) / cols).clamp(132.0, 210.0);
  }

  Widget _heroBadge(
    String text, {
    required bool isDark,
    Color? dotColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: (dotColor ?? Colors.white).withValues(
            alpha: isDark ? 0.34 : 0.28,
          ),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                boxShadow: [
                  BoxShadow(
                    color: dotColor.withValues(alpha: 0.65),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.65,
              color: MuxisColors.textPrimary(isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectPlatformCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Gradient gradient,
    required bool isLoading,
    required bool isDark,
    required VoidCallback onConnect,
  }) {
    return MuxisGlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 16,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackCompact = constraints.maxWidth < 340;
          if (stackCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: gradient,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: MuxisColors.textPrimary(isDark),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: MuxisColors.textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: MuxisButton(
                    label: isLoading ? 'Connecting...' : 'Sign In',
                    icon: const Icon(Icons.open_in_browser_rounded, size: 15),
                    variant: MuxisButtonVariant.primary,
                    height: 34,
                    isLoading: isLoading,
                    onPressed: onConnect,
                  ),
                ),
              ],
            );
          }

          return Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: MuxisColors.textPrimary(isDark),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: MuxisColors.textSecondary(isDark),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              MuxisButton(
                label: isLoading ? 'Connecting...' : 'Sign In',
                icon: const Icon(Icons.open_in_browser_rounded, size: 15),
                variant: MuxisButtonVariant.primary,
                height: 36,
                isLoading: isLoading,
                onPressed: onConnect,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLinkedPlatformSection({
    required String title,
    required String subtitle,
    required Color brandColor,
    required List<Track> tracks,
    required List<Playlist> playlists,
    required List<FeaturedSection> featuredSections,
    required int navDestination,
    required bool isDark,
    required AudioPlaybackService audioService,
  }) {
    final hasPlaylists = playlists.isNotEmpty;
    final hasTracks = tracks.isNotEmpty;
    final hasFeatured = featuredSections.isNotEmpty;

    return MuxisGlassCard(
      padding: const EdgeInsets.all(18),
      borderRadius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: brandColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: brandColor.withOpacity(0.6),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: MuxisTypography.sectionHeading(isDark: isDark),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: MuxisColors.textSecondary(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              MuxisButton(
                label: 'Open Hub',
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                variant: MuxisButtonVariant.liquidGlass,
                height: 34,
                onPressed: () => widget.onNavigate(navDestination),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (!hasPlaylists && !hasTracks && !hasFeatured)
            Text(
              'Account linked! Open Hub or tap Sync Library to fetch your playlists and songs.',
              style: TextStyle(
                fontSize: 13,
                color: MuxisColors.textSecondary(isDark),
              ),
            )
          else ...[
            for (final sec in featuredSections.take(2)) ...[
              Text(
                sec.title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MuxisColors.textPrimary(isDark),
                ),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final spacing = constraints.maxWidth < 520 ? 12.0 : 14.0;
                  final cardWidth = _responsiveCardWidth(constraints.maxWidth);
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      ...sec.playlists.take(4).map((pl) {
                        return MuxisCard(
                          width: cardWidth,
                          title: pl.title,
                          subtitle: pl.description ?? 'Featured Playlist',
                          artworkUrl: pl.artworkUrl,
                          onTap: () => widget.onNavigate(navDestination),
                          onPlayTap: pl.tracks.isNotEmpty
                              ? () => audioService.playTrack(
                                  pl.tracks.first,
                                  newQueue: pl.tracks,
                                )
                              : () => widget.onNavigate(navDestination),
                        );
                      }),
                      ...sec.tracks.take(6).map((t) {
                        return MuxisCard(
                          width: cardWidth,
                          title: t.title,
                          subtitle: t.artist,
                          artworkUrl: t.artworkUrl,
                          onTap: () =>
                              audioService.playTrack(t, newQueue: sec.tracks),
                          onPlayTap: () =>
                              audioService.playTrack(t, newQueue: sec.tracks),
                        );
                      }),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
            ],
            if (!hasFeatured || hasPlaylists)
              LayoutBuilder(
                builder: (context, constraints) {
                  final spacing = constraints.maxWidth < 520 ? 12.0 : 14.0;
                  final cardWidth = _responsiveCardWidth(constraints.maxWidth);
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      ...playlists.take(6).map((pl) {
                        return MuxisCard(
                          width: cardWidth,
                          title: pl.title,
                          subtitle:
                              'Playlist • ${pl.tracks.isNotEmpty ? pl.tracks.length : pl.trackCount} tracks',
                          artworkUrl: pl.artworkUrl,
                          onTap: () => widget.onNavigate(navDestination),
                          onPlayTap: pl.tracks.isNotEmpty
                              ? () => audioService.playTrack(
                                  pl.tracks.first,
                                  newQueue: pl.tracks,
                                )
                              : () => widget.onNavigate(navDestination),
                        );
                      }),
                      if (!hasFeatured)
                        ...tracks.take(8).map((t) {
                          return MuxisCard(
                            width: cardWidth,
                            title: t.title,
                            subtitle: t.artist,
                            artworkUrl: t.artworkUrl,
                            onTap: () =>
                                audioService.playTrack(t, newQueue: tracks),
                            onPlayTap: () =>
                                audioService.playTrack(t, newQueue: tracks),
                          );
                        }),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}
