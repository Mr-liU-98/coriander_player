import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/page/now_playing_page/component/lyric_view_controls.dart';
import 'package:coriander_player/page/now_playing_page/component/lyric_view_tile.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// 悬浮歌词：隐藏封面后，只在播放区中央显示一块半透明歌词卡片。
/// 复用原版 LyricViewTile，因此对齐方式、字体大小、翻译和逐字高亮都保持一致。
class FloatingLyricView extends StatefulWidget {
  const FloatingLyricView({super.key});

  @override
  State<FloatingLyricView> createState() => _FloatingLyricViewState();
}

class _FloatingLyricViewState extends State<FloatingLyricView> {
  final playbackService = PlayService.instance.playbackService;
  final lyricService = PlayService.instance.lyricService;
  final lyricViewController = LyricViewController();

  StreamSubscription<int>? _lineSubscription;
  int _lineIndex = 0;

  @override
  void initState() {
    super.initState();

    _lineSubscription = lyricService.lyricLineStream.listen((index) {
      if (!mounted) return;
      setState(() => _lineIndex = index);
    });

    // 首次进入或切歌时，按当前播放位置定位歌词行。
    lyricService.currLyricFuture.then((lyric) {
      if (!mounted || lyric == null || lyric.lines.isEmpty) return;
      final next = lyric.lines.indexWhere(
        (element) =>
            element.start.inMilliseconds / 1000 > playbackService.position,
      );
      setState(() {
        _lineIndex = next == -1 ? lyric.lines.length - 1 : max(next - 1, 0);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final wide = screenWidth > 928;
    final maxCardWidth = wide ? 760.0 : 360.0;
    final nowPlaying = playbackService.nowPlaying;

    return ChangeNotifierProvider.value(
      value: lyricViewController,
      child: ListenableBuilder(
        listenable: lyricService,
        builder: (context, _) => FutureBuilder<Lyric?>(
          future: lyricService.currLyricFuture,
          builder: (context, snapshot) {
            final lyric = snapshot.data;
            final hasLine = lyric != null && lyric.lines.isNotEmpty;
            final index = hasLine
                ? min(max(_lineIndex, 0), lyric!.lines.length - 1)
                : 0;
            final line = hasLine ? lyric!.lines[index] : null;

            return Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                constraints: BoxConstraints(maxWidth: maxCardWidth),
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 28.0 : 18.0,
                  vertical: wide ? 24.0 : 18.0,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface.withOpacity(0.42),
                  borderRadius: BorderRadius.circular(24.0),
                  border: Border.all(
                    color: scheme.outlineVariant.withOpacity(0.32),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.14),
                      blurRadius: 28.0,
                      spreadRadius: 1.0,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24.0),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18.0, sigmaY: 18.0),
                    child: SizedBox(
                      width: double.maxFinite,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (nowPlaying != null) ...[
                            Text(
                              nowPlaying.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontSize: wide ? 16.0 : 14.0,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4.0),
                            Text(
                              "${nowPlaying.artist} - ${nowPlaying.album}",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: wide ? 13.0 : 12.0,
                              ),
                            ),
                            const SizedBox(height: 14.0),
                          ],
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 420),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position:
                                    Tween<Offset>(
                                      begin: const Offset(0.0, 0.08),
                                      end: Offset.zero,
                                    ).animate(animation),
                                child: child,
                              ),
                            ),
                            child: KeyedSubtree(
                              key: ValueKey<int>(index),
                              child: line == null
                                  ? Text(
                                      "无歌词",
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontSize: wide ? 22.0 : 18.0,
                                      ),
                                    )
                                  : LyricViewTile(
                                      line: line,
                                      opacity: 1.0,
                                      onTap: () => playbackService.seek(
                                        line.start.inMilliseconds / 1000,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _lineSubscription?.cancel();
    lyricViewController.dispose();
    super.dispose();
  }
}
