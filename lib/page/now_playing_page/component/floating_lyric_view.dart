import 'dart:async';
import 'dart:math';

import 'package:animated_text_kit2/animated_text_kit2.dart';
import 'package:coriander_player/lyric/lrc.dart';
import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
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

/// 随机飞字：flying_characters —— 逐句歌词从随机方向飞入。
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

/// 立体歌词：animated_text_kit2 的 FlipAnimatedText —— 歌词沿 X 轴做 3D 透视翻转。
class Flip3DLyricView extends StatefulWidget {
  const Flip3DLyricView({super.key});

  @override
  State<Flip3DLyricView> createState() => _Flip3DLyricViewState();
}

class _Flip3DLyricViewState extends _BaseFloatingLyricViewState<Flip3DLyricView> {
  @override
  Widget buildLine(BuildContext context, String text, int index, double fontSize) {
    final scheme = Theme.of(context).colorScheme;
    return FlipAnimatedText(
      text: text,
      duration: const Duration(milliseconds: 2600),
      flipAxis: Axis.horizontal,
      repeat: true,
      textAlign: TextAlign.center,
      textStyle: TextStyle(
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
