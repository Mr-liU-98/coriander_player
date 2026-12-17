import 'dart:async';
import 'dart:math';

import 'package:coriander_player/lyric/lrc.dart';
import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
// flutter_lyric 也导出 LyricLine/LyricWord，与本项目 lyric.dart 同名，加前缀避免冲突。
import 'package:flutter_lyric/flutter_lyric.dart' as fl;
import 'package:flying_characters/flying_characters.dart';

/// 当前播放到的歌词行内容（去掉翻译分隔部分）。
String _lineContent(LyricLine line) {
  if (line is SyncLyricLine) return line.content;
  if (line is LrcLine) return line.content.split("┃").first;
  return "";
}

/// “普通字号”：随窗口尺寸伸缩，全屏更大、小窗口收敛。
double _floatingFontSize(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final w = size.width;
  final h = size.height;
  final wide = w > 928;
  return min(w * (wide ? 0.05 : 0.095), h * (wide ? 0.12 : 0.10))
      .clamp(22.0, 84.0)
      .toDouble();
}

/// 悬浮歌词模式基类：监听当前歌词行，隐藏封面后播放区只显示歌词。
abstract class _BaseFloatingLyricViewState<T extends StatefulWidget>
    extends State<T> {
  final lyricService = PlayService.instance.lyricService;
  StreamSubscription<int>? _lineSubscription;
  int _lineIndex = -1;
  String _text = "";

  @override
  void initState() {
    super.initState();
    _lineSubscription = lyricService.lyricLineStream.listen(_onLine);
    lyricService.addListener(_onLyricChanged);
  }

  void _onLyricChanged() {
    if (!mounted) return;
    setState(() {
      _lineIndex = -1;
      _text = "";
    });
  }

  void _onLine(int index) {
    lyricService.currLyricFuture.then((lyric) {
      if (!mounted || lyric == null) return;
      if (index < 0 || index >= lyric.lines.length) return;
      final content = _lineContent(lyric.lines[index]);
      setState(() {
        _lineIndex = index;
        _text = content;
      });
    });
  }

  /// 由子类决定如何呈现当前句。
  Widget buildLine(BuildContext context, String text, int index, double fontSize);

  @override
  void dispose() {
    _lineSubscription?.cancel();
    lyricService.removeListener(_onLyricChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = _floatingFontSize(context);
    if (_text.isEmpty) return const SizedBox.shrink();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: child,
          ),
          child: KeyedSubtree(
            key: ValueKey<int>(_lineIndex),
            child: buildLine(context, _text, _lineIndex, fontSize),
          ),
        ),
      ),
    );
  }
}

/// 悬浮歌词方案一：flying_characters —— 逐句歌词从随机方向飞入。
class FlyingCharactersLyricView extends StatefulWidget {
  const FlyingCharactersLyricView({super.key});

  @override
  State<FlyingCharactersLyricView> createState() =>
      _FlyingCharactersLyricViewState();
}

class _FlyingCharactersLyricViewState
    extends _BaseFloatingLyricViewState<FlyingCharactersLyricView> {
  final _random = Random();

  @override
  Widget buildLine(BuildContext context, String text, int index, double fontSize) {
    final scheme = Theme.of(context).colorScheme;
    return FlyingCharacters(
      text: text,
      mode: FlyingCharactersMode.word,
      animationType: FlyingAnimationType.fly,
      duration: const Duration(milliseconds: 900),
      perItemDelay: const Duration(milliseconds: 45),
      randomDirections: true,
      maxStartOffset: 90,
      randomSeed: _random.nextInt(1 << 30),
      textAlign: TextAlign.center,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: scheme.primary,
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        height: 1.25,
        shadows: [
          Shadow(color: scheme.primary.withOpacity(0.45), blurRadius: 18),
        ],
      ),
    );
  }
}

/// 悬浮歌词方案二：flutter_animate —— 歌词如烟上升、渐隐飘散。
/// 使用成熟动画库的 fade/blur/move/scale 效果组合，不手写逐帧动画。
class SmokeLyricView extends StatefulWidget {
  const SmokeLyricView({super.key});

  @override
  State<SmokeLyricView> createState() => _SmokeLyricViewState();
}

class _SmokeLyricViewState extends _BaseFloatingLyricViewState<SmokeLyricView> {
  @override
  Widget buildLine(BuildContext context, String text, int index, double fontSize) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      textAlign: TextAlign.center,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: scheme.primary,
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        height: 1.25,
        shadows: [
          Shadow(color: scheme.primary.withOpacity(0.4), blurRadius: 16),
        ],
      ),
    )
        .animate()
        .fadeIn(duration: 700.ms, curve: Curves.easeOut)
        .scale(
          begin: const Offset(0.92, 0.92),
          end: Offset.zero,
          duration: 900.ms,
        )
        .then()
        .fadeOut(duration: 1400.ms, curve: Curves.easeIn)
        .moveY(begin: 0.0, end: -80.0, duration: 1400.ms, curve: Curves.easeIn)
        .blurXY(end: 8.0, duration: 1400.ms);
  }
}

/// 悬浮歌词方案三：flutter_lyric 的 Apple Music 预设 —— 成熟稳定的滚动歌词视图。
class AppleMusicLyricView extends StatefulWidget {
  const AppleMusicLyricView({super.key});

  @override
  State<AppleMusicLyricView> createState() => _AppleMusicLyricViewState();
}

class _AppleMusicLyricViewState extends State<AppleMusicLyricView> {
  final lyricService = PlayService.instance.lyricService;
  final playbackService = PlayService.instance.playbackService;
  late final fl.LyricController _controller;
  StreamSubscription<double>? _positionSubscription;
  String _loadedSignature = "";

  @override
  void initState() {
    super.initState();
    _controller = fl.LyricController();
    _positionSubscription = playbackService.positionStream.listen((pos) {
      _controller.setPosition(Duration(milliseconds: (pos * 1000).toInt()));
    });
    lyricService.addListener(_onLyricChanged);
    _loadLyric();
  }

  /// 把本项目歌词结构转成 flutter_lyric 可解析的 LRC 文本。
  String _toLrc(Lyric lyric) {
    final buffer = StringBuffer();
    for (final line in lyric.lines) {
      final ms = line.start.inMilliseconds;
      final mm = (ms ~/ 60000).toString().padLeft(2, "0");
      final ss = ((ms ~/ 1000) % 60).toString().padLeft(2, "0");
      final cs = ((ms % 1000) ~/ 10).toString().padLeft(2, "0");
      final content = _lineContent(line).replaceAll("\n", " ");
      if (content.isEmpty) continue;
      buffer.writeln("[$mm:$ss.$cs]$content");
    }
    return buffer.toString();
  }

  void _onLyricChanged() => _loadLyric();

  void _loadLyric() {
    lyricService.currLyricFuture.then((lyric) {
      if (!mounted) return;
      final signature = lyric == null
          ? ""
          : lyric.lines.map((e) => e.start.inMilliseconds).join(",");
      if (signature == _loadedSignature) return;
      _loadedSignature = signature;
      if (lyric == null) {
        _controller.clear();
        return;
      }
      _controller.load(_toLrc(lyric));
      _controller.setPosition(
        Duration(milliseconds: (playbackService.position * 1000).toInt()),
      );
    });
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    lyricService.removeListener(_onLyricChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: fl.LyricView(controller: _controller, preset: fl.LyricPresets.appleMusic),
    );
  }
}
