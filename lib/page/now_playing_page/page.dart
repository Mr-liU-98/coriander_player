// ignore_for_file: camel_case_types

import 'dart:async';

import 'package:ambient_backdrop_glow/ambient_backdrop_glow.dart';
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/component/title_bar.dart';
import 'package:coriander_player/utils.dart';
import 'package:coriander_player/library/audio_library.dart';
import 'package:coriander_player/component/responsive_builder.dart';
import 'package:coriander_player/page/now_playing_page/component/current_playlist_view.dart';
import 'package:coriander_player/page/now_playing_page/component/filled_icon_button_style.dart';
import 'package:coriander_player/page/now_playing_page/component/floating_lyric_view.dart';
import 'package:coriander_player/page/now_playing_page/component/vertical_lyric_view.dart';
import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/play_service/playback_service.dart';
import 'package:coriander_player/src/bass/bass_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

part 'small_page.dart';
part 'large_page.dart';

enum NowPlayingViewMode {
  onlyMain,
  withLyric,
  withPlaylist;

  static NowPlayingViewMode? fromString(String nowPlayingViewMode) {
    for (var value in NowPlayingViewMode.values) {
      if (value.name == nowPlayingViewMode) return value;
    }
    return null;
  }
}

final NOW_PLAYING_VIEW_MODE = ValueNotifier(
  AppPreference.instance.nowPlayingPagePref.nowPlayingViewMode,
);

/// 歌词展示样式：经典（原版歌词列表） / 随机飞字 / 立体歌词。
enum LyricDisplayMode {
  classic,
  flying,
  flip3d;

  static LyricDisplayMode? fromString(String value) {
    // 兼容旧版本持久化的 floating / smoke / appleMusic：统一回落到随机飞字。
    if (value == "floating" || value == "smoke" || value == "appleMusic") {
      return LyricDisplayMode.flying;
    }
    for (final mode in LyricDisplayMode.values) {
      if (mode.name == value) return mode;
    }
    return null;
  }

  String get label => switch (this) {
        LyricDisplayMode.classic => "经典",
        LyricDisplayMode.flying => "随机飞字",
        LyricDisplayMode.flip3d => "立体歌词",
      };
}

/// 按样式返回对应的播放区视图（经典模式返回空，由调用方渲染正常布局）。
Widget floatingLyricViewFor(LyricDisplayMode mode) => switch (mode) {
      LyricDisplayMode.classic => const SizedBox.shrink(),
      LyricDisplayMode.flying => const FlyingCharactersLyricView(),
      LyricDisplayMode.flip3d => const Flip3DLyricView(),
    };

final LYRIC_DISPLAY_MODE = ValueNotifier(
  AppPreference.instance.nowPlayingPagePref.lyricDisplayMode,
);

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final playbackService = PlayService.instance.playbackService;
  ImageProvider<Object>? nowPlayingCover;

  void updateCover() {
    playbackService.nowPlaying?.cover.then((cover) {
      if (mounted) {
        setState(() {
          nowPlayingCover = cover;
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    playbackService.addListener(updateCover);
    updateCover();
  }

  @override
  void dispose() {
    playbackService.removeListener(updateCover);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final scheme = theme.colorScheme;

    return ValueListenableBuilder<LyricDisplayMode>(
      valueListenable: LYRIC_DISPLAY_MODE,
      builder: (context, displayMode, _) {
        return Scaffold(
          // 不透明底色：光晕边缘半透明处不透出窗口后面的内容，同时保持整窗一体。
          backgroundColor: scheme.secondaryContainer,
          body: Stack(
            fit: StackFit.expand,
            alignment: AlignmentDirectional.center,
            children: [
              // 动态光晕背景：从当前封面提取颜色，经典/悬浮模式共用。
              // 使用 ambient_backdrop_glow 现成实现，无需自写逐帧动画。
              AmbientBackdropGlow(
                image: nowPlayingCover,
                colors: nowPlayingCover == null
                    ? [scheme.primary, scheme.secondary, scheme.tertiary]
                    : null,
                mode: AmbientGlowMode.mesh,
                style: AmbientGlowStyle(
                  blurSigma: 60.0,
                  intensity: brightness == Brightness.dark ? 0.85 : 0.45,
                  spread: 1.15,
                  speed: 1.0,
                  enablePulse: true,
                ),
                crossFadeDuration: const Duration(milliseconds: 900),
                overlay: ColoredBox(
                  color: brightness == Brightness.dark
                      ? Colors.black26
                      : Colors.white.withOpacity(0.35),
                ),
              ),
              Column(
                children: [
                  // 标题栏透明浮在光晕之上，与播放区连成一体，消除分层色块。
                  const SizedBox(
                    height: 56.0,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8.0),
                      child: Row(
                        children: [
                          NavBackBtn(),
                          Expanded(
                            child: DragToMoveArea(child: SizedBox.expand()),
                          ),
                          WindowControlls(),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ChangeNotifierProvider.value(
                      value: PlayService.instance.playbackService,
                      builder: (context, _) {
                        return ResponsiveBuilder2(builder: (context, screenType) {
                          switch (screenType) {
                            case ScreenType.small:
                              return const _NowPlayingPage_Small();
                            case ScreenType.medium:
                            case ScreenType.large:
                              return const _NowPlayingPage_Large();
                          }
                        });
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ExclusiveModeSwitch extends StatelessWidget {
  const _ExclusiveModeSwitch();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: PlayService.instance.playbackService.wasapiExclusive,
      builder: (context, exclusive, _) => IconButton(
        tooltip: "独占模式；现在：${exclusive ? "启用" : "禁用"}",
        onPressed: () {
          PlayService.instance.playbackService.useExclusiveMode(!exclusive);
        },
        icon: Center(
          child: Text(
            exclusive ? "Excl" : "Shrd",
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingMoreAction extends StatelessWidget {
  const _NowPlayingMoreAction();

  @override
  Widget build(BuildContext context) {
    final playbackService = context.watch<PlaybackService>();
    final nowPlaying = playbackService.nowPlaying;
    final scheme = Theme.of(context).colorScheme;

    if (nowPlaying == null) {
      return IconButton(
        tooltip: "更多",
        onPressed: null,
        icon: const Icon(Symbols.more_vert),
        color: scheme.onSecondaryContainer,
      );
    }

    return MenuAnchor(
      menuChildren: [
        SubmenuButton(
          menuChildren: List.generate(
            nowPlaying.splitedArtists.length,
            (i) => MenuItemButton(
              onPressed: () {
                final Artist artist = AudioLibrary
                    .instance.artistCollection[nowPlaying.splitedArtists[i]]!;
                context.pushReplacement(
                  app_paths.ARTIST_DETAIL_PAGE,
                  extra: artist,
                );
              },
              leadingIcon: const Icon(Symbols.people),
              child: Text(nowPlaying.splitedArtists[i]),
            ),
          ),
          child: const Text("艺术家"),
        ),
        MenuItemButton(
          onPressed: () {
            final Album album =
                AudioLibrary.instance.albumCollection[nowPlaying.album]!;
            context.pushReplacement(app_paths.ALBUM_DETAIL_PAGE, extra: album);
          },
          leadingIcon: const Icon(Symbols.album),
          child: Text(nowPlaying.album),
        ),
        MenuItemButton(
          onPressed: () {
            context.pushReplacement(app_paths.AUDIO_DETAIL_PAGE,
                extra: nowPlaying);
          },
          leadingIcon: const Icon(Symbols.info),
          child: const Text("详细信息"),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: "更多",
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
        icon: const Icon(Symbols.more_vert),
        color: scheme.onSecondaryContainer,
      ),
    );
  }
}

class _DesktopLyricSwitch extends StatelessWidget {
  const _DesktopLyricSwitch();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: PlayService.instance.desktopLyricService,
      builder: (context, _) {
        final desktopLyricService = PlayService.instance.desktopLyricService;
        return FutureBuilder(
          future: desktopLyricService.desktopLyric,
          builder: (context, snapshot) => IconButton(
            tooltip: "桌面歌词；现在：${snapshot.data == null ? "禁用" : "启用"}",
            onPressed: snapshot.data == null
                ? desktopLyricService.startDesktopLyric
                : desktopLyricService.isLocked
                    ? desktopLyricService.sendUnlockMessage
                    : desktopLyricService.killDesktopLyric,
            icon: snapshot.connectionState == ConnectionState.done
                ? Icon(
                    desktopLyricService.isLocked ? Symbols.lock : Symbols.toast,
                    fill: snapshot.data == null ? 0 : 1,
                  )
                : const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(),
                  ),
            color: scheme.onSecondaryContainer,
          ),
        );
      },
    );
  }
}

/// 歌词样式切换：经典歌词列表 / 悬浮歌词卡片。
class _LyricStyleSwitch extends StatelessWidget {
  const _LyricStyleSwitch();

  Future<void> _pickStyle(BuildContext context) async {
    final current = LYRIC_DISPLAY_MODE.value;
    final picked = await showDialog<LyricDisplayMode>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
        child: SizedBox(
          width: 320.0,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "歌词样式",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18.0,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8.0),
                for (final mode in LyricDisplayMode.values)
                  RadioListTile<LyricDisplayMode>(
                    title: Text(mode.label),
                    value: mode,
                    groupValue: current,
                    onChanged: (value) {
                      if (value != null) Navigator.pop(context, value);
                    },
                  ),
                const SizedBox(height: 8.0),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("取消"),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (picked == null || picked == current) return;
    LYRIC_DISPLAY_MODE.value = picked;
    AppPreference.instance.nowPlayingPagePref.lyricDisplayMode = picked;
    await AppPreference.instance.save();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<LyricDisplayMode>(
      valueListenable: LYRIC_DISPLAY_MODE,
      builder: (context, mode, _) => IconButton(
        tooltip: "歌词样式；现在：${mode.label}",
        onPressed: () => _pickStyle(context),
        icon: SvgPicture.asset(
          "assets/lyric_style.svg",
          width: 16.0,
          height: 16.0,
          colorFilter: ColorFilter.mode(
            scheme.onSecondaryContainer,
            BlendMode.srcIn,
          ),
        ),
      ),
    );
  }
}

class _NowPlayingVolDspSlider extends StatefulWidget {
  const _NowPlayingVolDspSlider();

  @override
  State<_NowPlayingVolDspSlider> createState() =>
      _NowPlayingVolDspSliderState();
}

class _NowPlayingVolDspSliderState extends State<_NowPlayingVolDspSlider> {
  final playbackService = PlayService.instance.playbackService;
  final dragVolDsp = ValueNotifier(
    AppPreference.instance.playbackPref.volumeDsp,
  );
  bool isDragging = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return MenuAnchor(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
      menuChildren: [
        SliderTheme(
          data: const SliderThemeData(
            showValueIndicator: ShowValueIndicator.always,
          ),
          child: ValueListenableBuilder(
            valueListenable: dragVolDsp,
            builder: (context, dragVolDspValue, _) => Slider(
              thumbColor: scheme.primary,
              activeColor: scheme.primary,
              inactiveColor: scheme.outline,
              min: 0.0,
              max: 1.0,
              value: isDragging ? dragVolDspValue : playbackService.volumeDsp,
              label: "${(dragVolDspValue * 100).toInt()}",
              onChangeStart: (value) {
                isDragging = true;
                dragVolDsp.value = value;
                playbackService.setVolumeDsp(value);
              },
              onChanged: (value) {
                dragVolDsp.value = value;
                playbackService.setVolumeDsp(value);
              },
              onChangeEnd: (value) {
                isDragging = false;
                dragVolDsp.value = value;
                playbackService.setVolumeDsp(value);
              },
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: "音量",
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
        icon: const Icon(Symbols.volume_up),
        color: scheme.onSecondaryContainer,
      ),
    );
  }
}

class _NowPlayingPlayModeSwitch extends StatelessWidget {
  const _NowPlayingPlayModeSwitch();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ValueListenableBuilder(
      valueListenable: playbackService.playMode,
      builder: (context, playMode, _) {
        late IconData result;
        if (playMode == PlayMode.forward) {
          result = Symbols.repeat;
        } else if (playMode == PlayMode.loop) {
          result = Symbols.repeat_on;
        } else {
          result = Symbols.repeat_one_on;
        }

        return IconButton(
          tooltip: "播放模式；现在：${switch (playMode) {
            PlayMode.forward => "顺序播放",
            PlayMode.loop => "列表循环",
            PlayMode.singleLoop => "单曲循环",
          }}",
          onPressed: () {
            if (playMode == PlayMode.forward) {
              playbackService.setPlayMode(PlayMode.loop);
            } else if (playMode == PlayMode.loop) {
              playbackService.setPlayMode(PlayMode.singleLoop);
            } else {
              playbackService.setPlayMode(PlayMode.forward);
            }
          },
          icon: Icon(result),
          color: scheme.onSecondaryContainer,
        );
      },
    );
  }
}

class _NowPlayingShuffleSwitch extends StatelessWidget {
  const _NowPlayingShuffleSwitch();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return ValueListenableBuilder(
      valueListenable: playbackService.shuffle,
      builder: (context, shuffle, _) => IconButton(
        tooltip: "随机；现在：${shuffle ? "启用" : "禁用"}",
        onPressed: () {
          playbackService.useShuffle(!shuffle);
        },
        icon: Icon(shuffle ? Symbols.shuffle_on : Symbols.shuffle),
        color: scheme.onSecondaryContainer,
      ),
    );
  }
}

/// previous audio, pause/resume, next audio
class _NowPlayingMainControls extends StatelessWidget {
  const _NowPlayingMainControls();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = PlayService.instance.playbackService;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: "上一曲",
          onPressed: playbackService.lastAudio,
          icon: const Icon(Symbols.skip_previous),
          style: LargeFilledIconButtonStyle(primary: false, scheme: scheme),
        ),
        const SizedBox(width: 16),
        StreamBuilder(
          stream: playbackService.playerStateStream,
          initialData: playbackService.playerState,
          builder: (context, snapshot) {
            final playerState = snapshot.data!;
            late void Function() onTap;
            if (playerState == PlayerState.playing) {
              onTap = playbackService.pause;
            } else if (playerState == PlayerState.completed) {
              onTap = playbackService.playAgain;
            } else {
              onTap = playbackService.start;
            }

            return IconButton(
              tooltip: playerState == PlayerState.playing ? "暂停" : "播放",
              onPressed: onTap,
              icon: Icon(
                playerState == PlayerState.playing
                    ? Symbols.pause
                    : Symbols.play_arrow,
              ),
              style: LargeFilledIconButtonStyle(primary: true, scheme: scheme),
            );
          },
        ),
        const SizedBox(width: 16),
        IconButton(
          tooltip: "下一曲",
          onPressed: playbackService.nextAudio,
          icon: const Icon(Symbols.skip_next),
          style: LargeFilledIconButtonStyle(primary: false, scheme: scheme),
        ),
      ],
    );
  }
}

/// suiggly slider, position and length
class _NowPlayingSlider extends StatefulWidget {
  const _NowPlayingSlider();

  @override
  State<_NowPlayingSlider> createState() => _NowPlayingSliderState();
}

class _NowPlayingSliderState extends State<_NowPlayingSlider> {
  final dragPosition = ValueNotifier(0.0);
  bool isDragging = false;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playbackService = context.watch<PlaybackService>();
    final nowPlayingLength = playbackService.length;

    return Column(
      children: [
        SliderTheme(
          data: const SliderThemeData(
            showValueIndicator: ShowValueIndicator.always,
          ),
          child: StreamBuilder(
            stream: playbackService.playerStateStream,
            initialData: playbackService.playerState,
            builder: (context, playerStateSnapshot) => ListenableBuilder(
              listenable: dragPosition,
              builder: (context, _) => StreamBuilder(
                stream: playbackService.positionStream,
                initialData: playbackService.position,
                builder: (context, positionSnapshot) => Slider(
                  thumbColor: scheme.primary,
                  activeColor: scheme.primary,
                  inactiveColor: scheme.outline,
                  min: 0.0,
                  max: nowPlayingLength,
                  value: isDragging
                      ? dragPosition.value
                      : positionSnapshot.data! > nowPlayingLength
                          ? nowPlayingLength
                          : positionSnapshot.data!,
                  label: Duration(
                    milliseconds: (dragPosition.value * 1000).toInt(),
                  ).toStringHMMSS(),
                  onChangeStart: (value) {
                    isDragging = true;
                    dragPosition.value = value;
                  },
                  onChanged: (value) {
                    dragPosition.value = value;
                  },
                  onChangeEnd: (value) {
                    isDragging = false;
                    playbackService.seek(value);
                  },
                ),
                // builder: (context, positionSnapshot) => SquigglySlider(
                //   thumbColor: scheme.primary,
                //   activeColor: scheme.primary,
                //   inactiveColor: scheme.outline,
                //   useLineThumb: true,
                //   squiggleAmplitude:
                //       playerStateSnapshot.data == PlayerState.playing ? 6.0 : 0,
                //   squiggleWavelength: 10.0,
                //   squiggleSpeed: 0.08,
                //   min: 0.0,
                //   max: nowPlayingLength,
                //   value: isDragging
                //       ? dragPosition.value
                //       : positionSnapshot.data! > nowPlayingLength
                //           ? nowPlayingLength
                //           : positionSnapshot.data!,
                //   label: Duration(
                //     milliseconds: (dragPosition.value * 1000).toInt(),
                //   ).toStringHMMSS(),
                //   onChangeStart: (value) {
                //     isDragging = true;
                //     dragPosition.value = value;
                //   },
                //   onChanged: (value) {
                //     dragPosition.value = value;
                //   },
                //   onChangeEnd: (value) {
                //     isDragging = false;
                //     playbackService.seek(value);
                //   },
                // ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              StreamBuilder(
                stream: playbackService.positionStream,
                initialData: playbackService.position,
                builder: (context, snapshot) {
                  final pos = snapshot.data!;
                  return Text(
                    Duration(
                      milliseconds: (pos * 1000).toInt(),
                    ).toStringHMMSS(),
                    style: TextStyle(color: scheme.onSecondaryContainer),
                  );
                },
              ),
              Text(
                Duration(
                  milliseconds: (nowPlayingLength * 1000).toInt(),
                ).toStringHMMSS(),
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ],
          ),
        )
      ],
    );
  }
}

/// title, artist, album, cover
class _NowPlayingInfo extends StatefulWidget {
  const _NowPlayingInfo();

  @override
  State<_NowPlayingInfo> createState() => __NowPlayingInfoState();
}

class __NowPlayingInfoState extends State<_NowPlayingInfo>
    with TickerProviderStateMixin {
  final playbackService = PlayService.instance.playbackService;
  Future<ImageProvider<Object>?>? nowPlayingCover;

  /// 黑胶旋转：用 ticker 逐帧累加角度，转速做指数阻尼实现平滑加减速。
  static const double _normalTurnsPerSecond = 1 / 16; // 16 秒一圈
  final ValueNotifier<double> _spinTurns = ValueNotifier(0.0);
  double _spinVelocity = 0;
  double _targetVelocity = 0;
  Duration? _lastTick;
  late final Ticker _spinTicker;

  /// 播放状态订阅。
  StreamSubscription<PlayerState>? _playerStateSub;

  void updateCover() {
    setState(() {
      nowPlayingCover = playbackService.nowPlaying?.largeCover;
    });
  }

  /// 每帧按阻尼系数逼近目标转速，再累加角度。
  void _onSpinFrame(Duration elapsed) {
    final dt = _lastTick == null
        ? 1 / 60
        : (elapsed - _lastTick!).inMicroseconds / 1e6;
    _lastTick = elapsed;
    // 约 0.25s 时间常数，1 秒左右基本达到/归零目标转速，避免骤转骤停。
    _spinVelocity +=
        (_targetVelocity - _spinVelocity) * (dt / 0.25).clamp(0.0, 1.0).toDouble();
    _spinTurns.value += _spinVelocity * dt;
  }

  /// 播放渐渐转起来，暂停渐渐停下。
  void syncCoverRotation(PlayerState state) {
    _targetVelocity = state == PlayerState.playing ? _normalTurnsPerSecond : 0;
  }

  @override
  void initState() {
    super.initState();
    playbackService.addListener(updateCover);
    nowPlayingCover = playbackService.nowPlaying?.largeCover;
    _spinTicker = createTicker(_onSpinFrame);
    _targetVelocity = playbackService.playerState == PlayerState.playing
        ? _normalTurnsPerSecond
        : 0;
    _spinVelocity = _targetVelocity; // 初始直接到位，不开场加速
    _spinTicker.start();
    _playerStateSub = playbackService.playerStateStream.listen(syncCoverRotation);
  }

  static const loadingWidget = Center(
    child: SizedBox(
      width: 24,
      height: 24,
      child: CircularProgressIndicator(),
    ),
  );

  /// 方形封面 / 黑胶唱片封面共用同一张图，切换只交给 AnimatedSwitcher 淡入淡出。
  Widget _buildCover({
    required bool vinyl,
    required Widget placeholder,
    required ColorScheme scheme,
  }) {
    Widget imageFor(ImageProvider<Object> provider, {double size = 400.0}) =>
        Image(
      image: provider,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => placeholder,
    );

    if (nowPlayingCover == null) return placeholder;

    Widget vinylRecord(ImageProvider<Object> provider) {
      /// 黑胶唱片尺寸，中心封面占唱片直径的 80%。
      const double recordSize = 400.0;
      const double coverRatio = 0.8;
      final double coverSize = recordSize * coverRatio;
      return ValueListenableBuilder<double>(
        valueListenable: _spinTurns,
        builder: (context, turns, _) => RotationTransition(
        turns: AlwaysStoppedAnimation(turns),
        child: Container(
          width: recordSize,
          height: recordSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0B0B0D),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.38),
                blurRadius: 24.0,
                spreadRadius: 2.0,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              /// 黑胶外圈的纹路（只画在封面外的可见环带上）
              for (final inset in [
                (recordSize - coverSize) / 10,
                (recordSize - coverSize) / 5,
                (recordSize - coverSize) * 3 / 10,
                (recordSize - coverSize) * 2 / 5,
              ])
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.all(inset),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withOpacity(0.07),
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),

              /// 轻微反光，让黑胶有转动时的光泽
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Colors.white.withOpacity(0.0),
                        Colors.white.withOpacity(0.09),
                        Colors.white.withOpacity(0.0),
                        Colors.white.withOpacity(0.05),
                        Colors.white.withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),

              /// 圆心是歌曲封面（占唱片直径 80%）
              ClipOval(
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: imageFor(provider, size: coverSize),
                ),
              ),

              /// 唱片中心轴孔
              Container(
                width: 18.0,
                height: 18.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surface,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.65),
                    width: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
      );
    }

    return FutureBuilder<ImageProvider<Object>?>(
      future: nowPlayingCover,
      builder: (context, snapshot) => switch (snapshot.connectionState) {
        ConnectionState.done => snapshot.data == null
            ? placeholder
            : vinyl
                ? vinylRecord(snapshot.data!)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(8.0),
                    child: imageFor(snapshot.data!),
                  ),
        _ => loadingWidget,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nowPlaying = playbackService.nowPlaying;

    final placeholder = FittedBox(
      child: Icon(
        Symbols.broken_image,
        size: 400.0,
        color: scheme.onSecondaryContainer,
      ),
    );

    return Center(
      child: SizedBox(
        width: 400.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              nowPlaying == null ? "Coriander Music" : nowPlaying.title,
              maxLines: 1,
              style: TextStyle(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
            Text(
              nowPlaying == null
                  ? "Enjoy Music"
                  : "${nowPlaying.artist} - ${nowPlaying.album}",
              maxLines: 1,
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Center(
                child: RepaintBoundary(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: AppSettings.vinylCoverModeNotifier,
                      builder: (context, vinyl, _) => AnimatedSwitcher(
                        duration: const Duration(milliseconds: 800),
                        transitionBuilder: (child, animation) {
                          final curved = CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeInOutCubic,
                          );
                          return FadeTransition(
                            opacity: curved,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.94, end: 1.0)
                                  .animate(curved),
                              child: child,
                            ),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey<bool>(vinyl),
                          child: _buildCover(
                            vinyl: vinyl,
                            placeholder: placeholder,
                            scheme: scheme,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    playbackService.removeListener(updateCover);
    _playerStateSub?.cancel();
    _spinTicker.stop();
    _spinTurns.dispose();
    super.dispose();
  }
}
