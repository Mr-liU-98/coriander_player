import 'dart:async';
import 'dart:math';

import 'package:coriander_player/lyric/lrc.dart';
import 'package:coriander_player/lyric/lyric.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 悬浮歌词（飘字模式）：隐藏封面后，播放区只显示逐句飘动的歌词。
///
/// 每当唱到一句新歌词，就在随机位置生成一条歌词：
/// - 逐渐淡入出现；
/// - 顺着该句自身的方向缓慢移动；
/// - 最后逐渐淡出消失。
/// 每行歌词出现位置、移动方向、字号（普通大小 ~ 1.5 倍）均随机，
/// 多句可同时在屏，形成透明音箱般的飘字效果。背景完全透明，适配全屏与窗口化。
class FloatingLyricView extends StatefulWidget {
  const FloatingLyricView({super.key});

  @override
  State<FloatingLyricView> createState() => _FloatingLyricViewState();
}

class _FloatingLyricViewState extends State<FloatingLyricView> {
  final lyricService = PlayService.instance.lyricService;

  /// 单句歌词从出现到消失的存活时长。
  static const _life = Duration(milliseconds: 7200);

  final _random = Random();
  final List<_FloatingLyric> _items = [];
  StreamSubscription<int>? _lineSubscription;
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Ticker(_onTick);
    _ticker.start();

    // 唱到新的一行时生成一条飘字。该流在首次监听时会补发当前行。
    _lineSubscription = lyricService.lyricLineStream.listen(_onLine);
    // 切歌 / 换歌词源时清掉上一首残留的飘字。
    lyricService.addListener(_onLyricChanged);
  }

  void _onLyricChanged() {
    if (!mounted) return;
    setState(() => _items.clear());
  }

  void _onLine(int index) {
    lyricService.currLyricFuture.then((lyric) {
      if (!mounted || lyric == null) return;
      if (index < 0 || index >= lyric.lines.length) return;
      final content = _lineContent(lyric.lines[index]);
      if (content.trim().isEmpty) return;

      // 随机移动方向（角度），以向上为主、左右皆可，形成自然飘散。
      final angle = -pi / 2 + (_random.nextDouble() - 0.5) * pi * 1.1;
      final now = DateTime.now();
      setState(() {
        // seek / 进入模式时可能补发当前行，500ms 内同一行不重复生成。
        if (_items.any((e) =>
            e.lineIndex == index &&
            now.difference(e.createdAt).inMilliseconds < 500)) {
          return;
        }
        _items.add(_FloatingLyric(
          lineIndex: index,
          text: content,
          createdAt: now,
          // 出现位置随机：水平 8%~58%、垂直 32%~72%。
          leftRatio: 0.08 + _random.nextDouble() * 0.50,
          topRatio: 0.32 + _random.nextDouble() * 0.40,
          // 顺着出现方向缓慢移动的距离（按屏幕宽高的比例）。
          driftX: cos(angle) * (0.06 + _random.nextDouble() * 0.14),
          driftY: sin(angle) * (0.16 + _random.nextDouble() * 0.16),
          // 字号随机：普通大小 ~ 1.5 倍普通大小。
          fontScale: 1.0 + _random.nextDouble() * 0.5,
        ));
      });
    });
  }

  String _lineContent(LyricLine line) {
    if (line is SyncLyricLine) return line.content;
    if (line is LrcLine) return line.content.split("┃").first;
    return "";
  }

  void _onTick(Duration elapsed) {
    if (!mounted || _items.isEmpty) return;
    final now = DateTime.now();
    _items.removeWhere((e) => now.difference(e.createdAt) >= _life);
    // 每帧刷新存活歌词的位置与透明度。
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lineSubscription?.cancel();
    lyricService.removeListener(_onLyricChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final w = size.width;
    final h = size.height;
    final wide = w > 928;

    // “普通字号”：随窗口尺寸伸缩，全屏更大、小窗口收敛。
    final baseFontSize = (min(w * (wide ? 0.05 : 0.095),
            h * (wide ? 0.12 : 0.10)))
        .clamp(22.0, 84.0)
        .toDouble();

    if (_items.isEmpty) return const SizedBox.shrink();

    final now = DateTime.now();
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.antiAlias,
      children: [
        for (final item in _items)
          _buildItem(item, scheme, w, h, baseFontSize, now),
      ],
    );
  }

  Widget _buildItem(_FloatingLyric item, ColorScheme scheme, double w, double h,
      double baseFontSize, DateTime now) {
    final p = (now.difference(item.createdAt).inMilliseconds /
            _life.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();

    // 逐渐出现（淡入 0~0.16）、顺着方向缓慢移动、逐渐消失（淡出 0.62~1）。
    final opacity = p < 0.16
        ? p / 0.16
        : (p > 0.62 ? (1 - p) / 0.38 : 1.0);

    // 位移用平滑曲线贯穿整个生命周期，移动缓慢自然。
    final move = Curves.easeInOutSine.transform(p);
    final left = w * item.leftRatio + w * item.driftX * move;
    final top = h * item.topRatio + h * item.driftY * move;
    final maxWidth = (w - left - 12).clamp(80.0, w);
    final fontSize = baseFontSize * item.fontScale;
    // 出现时轻微放大，增强“浮现”观感。
    final scale = 0.94 + 0.06 * min(p / 0.16, 1.0);

    return Positioned(
      left: left,
      top: top,
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Text(
              item.text,
              textAlign: TextAlign.left,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.primary,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                height: 1.25,
                shadows: [
                  Shadow(
                    color: scheme.primary.withOpacity(0.45),
                    blurRadius: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingLyric {
  _FloatingLyric({
    required this.lineIndex,
    required this.text,
    required this.createdAt,
    required this.leftRatio,
    required this.topRatio,
    required this.driftX,
    required this.driftY,
    required this.fontScale,
  });

  final int lineIndex;
  final String text;
  final DateTime createdAt;
  final double leftRatio;
  final double topRatio;
  final double driftX;
  final double driftY;
  final double fontScale;
}
