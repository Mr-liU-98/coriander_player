import 'dart:async';
import 'dart:math';

import 'package:coriander_player/lyric/lrc.dart';
import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';

/// 悬浮歌词：隐藏封面后，播放区只显示随音乐节拍跳动的动态歌词图形。
///
/// 当前歌词行以大字号居中显示，每个字根据 [PlaybackService.beatStream]
/// 的节拍能量做缩放与上下弹跳；逐字歌词沿用原版的逐字渐变高亮逻辑。
/// 上一行 / 下一行以较弱的存在感显示在上下方，提供上下文。
/// 背景完全透明，适配全屏与窗口化两种布局。
class FloatingLyricView extends StatefulWidget {
  const FloatingLyricView({super.key});

  @override
  State<FloatingLyricView> createState() => _FloatingLyricViewState();
}

class _FloatingLyricViewState extends State<FloatingLyricView> {
  final playbackService = PlayService.instance.playbackService;
  final lyricService = PlayService.instance.lyricService;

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
  void dispose() {
    _lineSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final wide = width > 928;

    // 字号随可用空间伸缩：全屏更大，小窗口自动收敛，避免溢出。
    final baseFontSize = (min(width * (wide ? 0.055 : 0.10),
            height * (wide ? 0.13 : 0.11)))
        .clamp(26.0, 96.0)
        .toDouble();
    final contextFontSize = baseFontSize * 0.54;
    final translationFontSize = baseFontSize * 0.34;

    return ListenableBuilder(
      listenable: lyricService,
      builder: (context, _) => FutureBuilder<Lyric?>(
        future: lyricService.currLyricFuture,
        builder: (context, snapshot) {
          final lyric = snapshot.data;
          final hasLine = lyric != null && lyric.lines.isNotEmpty;
          if (!hasLine) {
            return Center(
              child: Text(
                "无歌词",
                style: TextStyle(
                  color: scheme.onSurface.withOpacity(0.5),
                  fontSize: baseFontSize * 0.5,
                ),
              ),
            );
          }

          final total = lyric!.lines.length;
          final index = min(max(_lineIndex, 0), total - 1);
          final prevLine = index > 0 ? lyric.lines[index - 1] : null;
          final currLine = lyric.lines[index];
          final nextLine = index + 1 < total ? lyric.lines[index + 1] : null;

          return LayoutBuilder(
            builder: (context, constraints) => Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.92),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // 上一句（弱化）
                    if (prevLine != null)
                      _BeatStaticLine(
                        line: prevLine,
                        fontSize: contextFontSize,
                        color: scheme.onSurface.withOpacity(0.26),
                        beatStream: playbackService.beatStream,
                        amplitude: 0.02,
                      ),
                    const SizedBox(height: 12.0),

                    // 当前句：大字 + 逐字节拍跳动
                    _BeatCurrentLine(
                      line: currLine,
                      fontSize: baseFontSize,
                      translationFontSize: translationFontSize,
                      scheme: scheme,
                      beatStream: playbackService.beatStream,
                      positionStream: playbackService.positionStream,
                      initialPosition: playbackService.position,
                      onTap: () => playbackService.seek(
                        currLine.start.inMilliseconds / 1000,
                      ),
                    ),
                    const SizedBox(height: 12.0),

                    // 下一句（弱化）
                    if (nextLine != null)
                      _BeatStaticLine(
                        line: nextLine,
                        fontSize: contextFontSize,
                        color: scheme.onSurface.withOpacity(0.26),
                        beatStream: playbackService.beatStream,
                        amplitude: 0.02,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 当前歌词行：每个字随节拍缩放弹跳，逐字歌词按播放进度渐变高亮。
class _BeatCurrentLine extends StatelessWidget {
  const _BeatCurrentLine({
    required this.line,
    required this.fontSize,
    required this.translationFontSize,
    required this.scheme,
    required this.beatStream,
    required this.positionStream,
    required this.initialPosition,
    required this.onTap,
  });

  final LyricLine line;
  final double fontSize;
  final double translationFontSize;
  final ColorScheme scheme;
  final Stream<double> beatStream;
  final Stream<double> positionStream;
  final double initialPosition;
  final VoidCallback onTap;

  String get _content {
    if (line is SyncLyricLine) return (line as SyncLyricLine).content;
    if (line is LrcLine) return (line as LrcLine).content.split("┃").first;
    return "";
  }

  String? get _translation {
    if (line is SyncLyricLine) return (line as SyncLyricLine).translation;
    if (line is LrcLine) {
      final parts = (line as LrcLine).content.split("┃");
      if (parts.length > 1) return parts.sublist(1).join("┃");
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: beatStream,
      initialData: 0.0,
      builder: (context, beatSnapshot) {
        final beat = beatSnapshot.data ?? 0.0;

        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            child: Column(
              children: [
                if (line is SyncLyricLine)
                  _pulsingSyncWords(beat)
                else
                  _pulsingPlainText(_content, beat),
                if (_translation != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10.0),
                    child: Text(
                      _translation!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onSurface.withOpacity(0.62),
                        fontSize: translationFontSize,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 逐字歌词：每个字按节拍弹跳，并按播放进度做渐变高亮。
  Widget _pulsingSyncWords(double beat) {
    final sync = line as SyncLyricLine;
    if (sync.words.isEmpty) {
      return _pulsingPlainText(sync.content, beat);
    }

    return StreamBuilder<double>(
      stream: positionStream,
      initialData: initialPosition,
      builder: (context, posSnapshot) {
        final posInMs = (posSnapshot.data ?? 0) * 1000;
        final spans = <Widget>[];

        for (var i = 0; i < sync.words.length; i++) {
          final word = sync.words[i];
          // 该字的演唱进度（0~1）
          final since = posInMs - word.start.inMilliseconds;
          final progress = since <= 0
              ? 0.0
              : min(since / max(word.length.inMilliseconds, 1), 1.0);

          // 每个字相位错开，形成波浪式跳动
          final phase = i * 0.55;
          final wordBeat = beat * (0.72 + 0.28 * sin(beat * 5 + phase));
          final scale = 1.0 + wordBeat * 0.34;
          final lift = wordBeat * fontSize * 0.10;

          final sung = progress >= 1.0;
          final partial = progress > 0.0 && progress < 1.0;

          spans.add(
            Transform.translate(
              offset: Offset(0, -lift),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.center,
                child: partial
                    ? ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (bounds) => LinearGradient(
                          colors: [
                            scheme.primary,
                            scheme.primary,
                            scheme.primary.withOpacity(0.35),
                            scheme.primary.withOpacity(0.35),
                          ],
                          stops: [0, progress, progress, 1],
                        ).createShader(bounds),
                        child: Text(
                          word.content,
                          style: TextStyle(
                            color: scheme.primary,
                            fontSize: fontSize,
                            fontWeight: FontWeight.bold,
                            height: 1.25,
                          ),
                        ),
                      )
                    : Text(
                        word.content,
                        style: TextStyle(
                          color: sung
                              ? scheme.primary
                              : scheme.onSurface.withOpacity(0.42),
                          fontSize: fontSize,
                          fontWeight: FontWeight.bold,
                          height: 1.25,
                          shadows: sung
                              ? [
                                  Shadow(
                                    color: scheme.primary
                                        .withOpacity(0.15 + wordBeat * 0.5),
                                    blurRadius: 8.0 + wordBeat * 20.0,
                                  ),
                                ]
                              : null,
                        ),
                      ),
              ),
            ),
          );
        }

        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 2.0,
          children: spans,
        );
      },
    );
  }

  /// 非逐字歌词：整行随节拍缩放，已唱部分保持高亮。
  Widget _pulsingPlainText(String content, double beat) {
    final scale = 1.0 + beat * 0.28;
    return Transform.scale(
      scale: scale,
      alignment: Alignment.center,
      child: Text(
        content.isEmpty ? "♪" : content,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: scheme.primary,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          height: 1.25,
          shadows: [
            Shadow(
              color: scheme.primary.withOpacity(0.15 + beat * 0.5),
              blurRadius: 8.0 + beat * 20.0,
            ),
          ],
        ),
      ),
    );
  }
}

/// 上下文歌词行（上一句 / 下一句）：整体轻微随节拍呼吸。
class _BeatStaticLine extends StatelessWidget {
  const _BeatStaticLine({
    required this.line,
    required this.fontSize,
    required this.color,
    required this.beatStream,
    required this.amplitude,
  });

  final LyricLine line;
  final double fontSize;
  final Color color;
  final Stream<double> beatStream;
  final double amplitude;

  String get _content {
    if (line is SyncLyricLine) return (line as SyncLyricLine).content;
    if (line is LrcLine) return (line as LrcLine).content.split("┃").first;
    return "";
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: beatStream,
      initialData: 0.0,
      builder: (context, snapshot) {
        final beat = snapshot.data ?? 0.0;
        final scale = 1.0 + beat * amplitude;
        return Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: Text(
            _content,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
            ),
          ),
        );
      },
    );
  }
}
