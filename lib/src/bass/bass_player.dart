// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/src/bass/bass_wasapi.dart' as BASS;
import 'package:coriander_player/utils.dart';
import 'package:ffi/ffi.dart' as ffi;
import 'package:path/path.dart' as path;
import 'package:coriander_player/src/bass/bass.dart' as BASS;
import 'dart:ffi' as ffi;

enum PlayerState {
  /// stop() has been called or the end of an audio has been reached
  stopped,

  /// start() has been called
  playing,

  /// pause() has been called
  paused,

  /// BASS_Pause() has been called or stopping unexpectedly (eg. a USB soundcard being disconnected).
  /// In either case, playback will be resumed by BASS_Start.
  pausedDevice,

  ///Playback of the stream has been stalled due to a lack of sample data.
  ///Playback will automatically resume once there is sufficient data to do so.
  stalled,

  /// the end of an audio has been reached
  completed,

  unknown,
}

const BASS_PLUGINS = [
  "BASS\\bassape.dll",
  "BASS\\bassdsd.dll",
  "BASS\\bassflac.dll",
  "BASS\\bassmidi.dll",
  "BASS\\bassopus.dll",
  "BASS\\basswv.dll"
];

class BassPlayer {
  late final ffi.DynamicLibrary _bassLib;
  late final ffi.DynamicLibrary _bassWasapiLib;
  late final BASS.Bass _bass;
  late final BASS.BassWasapi _bassWasapi;

  String? _fPath;
  int? _fstream;

  /// 是否启用 wasapi 独占模式
  bool wasapiExclusive = false;

  /// 用户设定的目标音量（音量滑块读取/持久化用），不受淡入淡出中间值影响
  double _targetVolume = 1.0;

  /// 暂停淡出结束后用于真正暂停通道的定时器
  Timer? _pauseTimer;

  /// 独占模式下 VOLDSP 不支持 slide，用它做逐帧渐变
  Timer? _fadeTimer;

  /// 暂停淡出进行中。此期间对外仍报告 paused，保证 UI/热键/SMTC 状态一致
  bool _pausePending = false;

  /// 淡入淡出时长
  static const Duration fadeDuration = Duration(milliseconds: 400);
  static const Duration _fadeTick = Duration(milliseconds: 16);

  /// 播放音量所用的属性：
  /// 普通模式用 BASS_ATTRIB_VOL（BASS 官方推荐、支持原生 slide、无缓冲延迟）；
  /// WASAPI 独占模式下通道是 decoding channel，VOL 对其无效，只能用 VOLDSP。
  int get _playbackVolumeAttrib =>
      wasapiExclusive ? BASS.BASS_ATTRIB_VOLDSP : BASS.BASS_ATTRIB_VOL;

  Timer? _positionUpdater;
  final _positionStreamController = StreamController<double>.broadcast();
  final _playerStateStreamController =
      StreamController<PlayerState>.broadcast();

  /// 歌词随节拍跳动用的能量流（0~1，已做平滑），约 30fps。
  final _beatStreamController = StreamController<double>.broadcast();
  Stream<double> get beatStream => _beatStreamController.stream;

  /// FFT256 返回 128 个 float，复用一块缓冲区避免每帧分配。
  late final ffi.Pointer<ffi.Float> _fftBuffer = ffi.malloc.allocate<ffi.Float>(128);
  double _smoothBeat = 0.0;

  /// 从当前播放位置计算节拍能量。
  /// 普通模式读取真实 FFT 的低频段；独占模式解码通道不宜读数据，
  /// 用基于时间的伪节拍兜底，保证歌词仍有律动。
  double _computeBeat() {
    if (_fstream == null || playerState != PlayerState.playing) {
      // 暂停时平滑回落，避免歌词缩放突然跳变。
      _smoothBeat *= 0.7;
      return _smoothBeat;
    }

    double raw = 0.0;
    if (!wasapiExclusive) {
      final written = _bass.BASS_ChannelGetData(
        _fstream!,
        _fftBuffer.cast<ffi.Void>(),
        BASS.BASS_DATA_FFT256,
      );
      if (written > 0) {
        // 低频 bin（跳过直流 bin 0）更能反映鼓点节拍。
        double sum = 0.0;
        for (var i = 1; i <= 12; i++) {
          sum += _fftBuffer[i];
        }
        raw = (sum / 12 * 3.2).clamp(0.0, 1.0).toDouble();
      }
    }

    if (raw <= 0.0) {
      // 独占模式 / FFT 无数据：约 2Hz 的伪节拍，带二次谐波更有起伏。
      final t = position;
      final pulse = (sin(t * 2 * pi * 2.0) * 0.5 + 0.5);
      raw = (pulse * pulse * 0.75 + sin(t * 2 * pi * 4.0) * 0.05)
          .clamp(0.0, 1.0)
          .toDouble();
    }

    // 快起慢落：鼓点来时迅速跟上，过后缓慢回落，视觉更像律动而非抖动。
    final factor = raw > _smoothBeat ? 0.55 : 0.12;
    _smoothBeat += (raw - _smoothBeat) * factor;
    return _smoothBeat;
  }

  /// audio's length in seconds
  double get length => _fstream == null
      ? 1.0
      : _bass.BASS_ChannelBytes2Seconds(_fstream!,
          _bass.BASS_ChannelGetLength(_fstream!, BASS.BASS_POS_BYTE));

  /// current position in seconds
  double get position => _fstream == null
      ? 0.0
      : _bass.BASS_ChannelBytes2Seconds(_fstream!,
          _bass.BASS_ChannelGetPosition(_fstream!, BASS.BASS_POS_BYTE));

  PlayerState get playerState {
    if (_fstream == null) {
      return PlayerState.unknown;
    }

    /// 暂停淡出期间，通道仍在播放（音量递减到 0），
    /// 但对外应显示为已暂停，避免 UI 与热键状态错乱。
    if (_pausePending) {
      return PlayerState.paused;
    }

    switch (_bass.BASS_ChannelIsActive(_fstream!)) {
      case BASS.BASS_ACTIVE_STOPPED:
        return PlayerState.stopped;
      case BASS.BASS_ACTIVE_PLAYING:
        if (wasapiExclusive) {
          /// wasapi exclusive's channel is a decoding channel,
          /// will be BASS_ACTIVE_PLAYING as long as there is still data to decode.
          /// So here we check BASS_WASAPI_IsStarted to
          /// judge between BASS_ACTIVE_PLAYING and BASS_ACTIVE_PAUSED
          return _bassWasapi.BASS_WASAPI_IsStarted() == BASS.TRUE
              ? PlayerState.playing
              : PlayerState.paused;
        }
        return PlayerState.playing;
      case BASS.BASS_ACTIVE_PAUSED:
        return PlayerState.paused;
      case BASS.BASS_ACTIVE_PAUSED_DEVICE:
        return PlayerState.pausedDevice;
      case BASS.BASS_ACTIVE_STALLED:
        return PlayerState.stalled;
      default:
        return PlayerState.unknown;
    }
  }

  /// 对外（UI 滑块）暴露稳定的目标音量，淡入淡出过程中不随之跳动
  double get volumeDsp => _targetVolume;

  /// 立即把音量写到通道（不做渐变）。
  /// 写入前先取消正在进行的 slide / 逐帧渐变，避免残留渐变覆盖即时音量。
  void _applyVolume(double volume) {
    if (_fstream == null) return;
    _cancelFade();

    final attrib = _playbackVolumeAttrib;
    final clamped = volume.clamp(0.0, 1.0).toDouble();

    // 若之前对该属性启动了原生 slide，用 time=0 的 slide 立即收敛，
    // 否则随后 Set 的值会被仍在进行的 slide 覆盖。
    if (_nativeSliding) {
      _bass.BASS_ChannelSlideAttribute(
        _fstream!,
        attrib,
        clamped,
        0,
      );
    }
    if (_bass.BASS_ChannelSetAttribute(
          _fstream!,
          attrib,
          clamped,
        ) ==
        0) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_HANDLE:
          throw const FormatException("handle is not a valid channel.");
        case BASS.BASS_ERROR_ILLTYPE:
          throw const FormatException("attrib is not valid.");
        case BASS.BASS_ERROR_ILLPARAM:
          throw const FormatException("value is not valid.");
      }
    }
  }

  /// 当前是否有 BASS 原生 slide 在进行（仅普通模式的 VOL 支持）
  bool _nativeSliding = false;

  /// 读取当前播放音量（用于逐帧渐变起点）
  double get _currentVolume {
    if (_fstream == null) return 0;
    final ptr = ffi.malloc.allocate<ffi.Float>(ffi.sizeOf<ffi.Float>());
    _bass.BASS_ChannelGetAttribute(
      _fstream!,
      _playbackVolumeAttrib,
      ptr,
    );
    final v = ptr.value;
    ffi.malloc.free(ptr);
    return v;
  }

  /// 在 [duration] 内把音量平滑过渡到 [target]。
  /// 普通模式：BASS 原生 slide（VOL 支持，采样精度平滑）。
  /// 独占模式：VOLDSP 不受 slide 支持，改用 Dart 定时器逐帧写入。
  void _fadeTo(double target,
      {Duration duration = fadeDuration, void Function()? onComplete}) {
    if (_fstream == null) {
      onComplete?.call();
      return;
    }
    _cancelFade();
    final clamped = target.clamp(0.0, 1.0).toDouble();

    if (!wasapiExclusive) {
      /// BASS_ATTRIB_VOL 支持原生 slide，按采样精度平滑，无缓冲延迟
      final ok = _bass.BASS_ChannelSlideAttribute(
        _fstream!,
        BASS.BASS_ATTRIB_VOL,
        clamped,
        duration.inMilliseconds,
      );
      _nativeSliding = ok != 0;
      if (_nativeSliding) {
        /// 用一次性定时器在 slide 结束后回调（暂停需要此时机）
        _fadeTimer = Timer(duration + const Duration(milliseconds: 30), () {
          _fadeTimer = null;
          _nativeSliding = false;
          onComplete?.call();
        });
        return;
      }
      /// slide 调用失败则降级为逐帧渐变
    }

    /// 逐帧渐变（独占模式 VOLDSP，或 slide 调用失败时的降级）
    final from = _currentVolume;
    if ((from - clamped).abs() < 0.001) {
      onComplete?.call();
      return;
    }
    final steps = (duration.inMilliseconds / _fadeTick.inMilliseconds)
        .round()
        .clamp(1, 1000);
    var step = 0;
    _fadeTimer = Timer.periodic(_fadeTick, (timer) {
      step++;
      final t = (step / steps).clamp(0.0, 1.0).toDouble();
      final attrib = _playbackVolumeAttrib;
      _bass.BASS_ChannelSetAttribute(
        _fstream!,
        attrib,
        from + (clamped - from) * t,
      );
      if (step >= steps) {
        timer.cancel();
        _fadeTimer = null;
        _bass.BASS_ChannelSetAttribute(_fstream!, attrib, clamped);
        onComplete?.call();
      }
    });
  }

  void _cancelFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  void _cancelPauseTimer() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
  }

  /// update every 33ms
  Stream<double> get positionStream => _positionStreamController.stream;

  Stream<PlayerState> get playerStateStream =>
      _playerStateStreamController.stream;

  Timer _getPositionUpdater() {
    return Timer.periodic(
      const Duration(milliseconds: 33),
      (timer) {
        _positionStreamController.add(position);
        _beatStreamController.add(_computeBeat());

        /// check if the channel has completed
        if (playerState == PlayerState.stopped) {
          _playerStateStreamController.add(PlayerState.completed);
        }
      },
    );
  }

  void _bassInit() {
    if (_bass.BASS_Init(
            1, 48000, BASS.BASS_DEVICE_REINIT, ffi.nullptr, ffi.nullptr) ==
        0) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_DEVICE:
          throw const FormatException("device is invalid.");
        case BASS.BASS_ERROR_NOTAVAIL:
          throw const FormatException(
              "The BASS_DEVICE_REINIT flag cannot be used when device is -1. Use the real device number instead.");
        case BASS.BASS_ERROR_ALREADY:
          throw const FormatException(
              "The device has already been initialized. The BASS_DEVICE_REINIT flag can be used to request reinitialization.");
        case BASS.BASS_ERROR_ILLPARAM:
          throw const FormatException("win is not a valid window handle.");
        case BASS.BASS_ERROR_DRIVER:
          throw const FormatException("There is no available device driver.");
        case BASS.BASS_ERROR_BUSY:
          throw const FormatException(
              "Something else has exclusive use of the device.");
        case BASS.BASS_ERROR_FORMAT:
          throw const FormatException(
              "The specified format is not supported by the device. Try changing the freq parameter.");
        case BASS.BASS_ERROR_MEM:
          throw const FormatException("There is insufficient memory.");
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException(
              "Some other mystery problem! Maybe Something else has exclusive use of the device.");
      }
    }
  }

  void _startDevice() {
    if (_bass.BASS_Start() == BASS.FALSE) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_INIT:
          _bassInit();
          _startDevice();
          break;
        case BASS.BASS_ERROR_BUSY:
          throw const FormatException(
              "The app's audio has been interrupted and cannot be resumed yet. (iOS only)");
        case BASS.BASS_ERROR_REINIT:
          throw const FormatException(
              "The device is currently being reinitialized or needs to be.");
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException(
              "Some other mystery problem! Maybe Something else has exclusive use of the device.");
      }
    }
  }

  /// load bass.dll from the exe's path\\BASS
  /// ensure that there's bass.dll at path of .exe\\BASS
  /// leave the device's output freq as it is
  BassPlayer() {
    final bassLibPath = path.join(
      path.dirname(Platform.resolvedExecutable),
      "BASS",
      "bass.dll",
    );
    _bassLib = ffi.DynamicLibrary.open(bassLibPath);
    _bass = BASS.Bass(_bassLib);

    final bassWasapiLibPath = path.join(
      path.dirname(Platform.resolvedExecutable),
      "BASS",
      "basswasapi.dll",
    );
    _bassWasapiLib = ffi.DynamicLibrary.open(bassWasapiLibPath);
    _bassWasapi = BASS.BassWasapi(_bassWasapiLib);

    // load add-ons to avoid using os codec or support more format
    for (final plugin in BASS_PLUGINS) {
      final pluginPathP = plugin.toNativeUtf16() as ffi.Pointer<ffi.Char>;
      final hplugin = _bass.BASS_PluginLoad(pluginPathP, BASS.BASS_UNICODE);

      if (hplugin == 0) {
        switch (_bass.BASS_ErrorGetCode()) {
          case BASS.BASS_ERROR_FILEOPEN:
            throw const FormatException("The file could not be opened.");
          case BASS.BASS_ERROR_FILEFORM:
            throw const FormatException("The file is not a plugin.");
          case BASS.BASS_ERROR_VERSION:
            throw const FormatException(
                "The plugin requires a different BASS version.");
          case BASS.BASS_ERROR_ALREADY:
            throw const FormatException("The plugin is already loaded.");
        }
      }
    }

    try {
      _bassInit();
    } catch (err) {
      LOGGER.e("[bass init] $err");
    }
  }

  /// true: 操作成功；false: 操作失败
  bool useExclusiveMode(bool exclusive) {
    final prevState = wasapiExclusive;
    try {
      final lastPos = position;
      if (prevState) {
        _bassWasapi.BASS_WASAPI_Free();
        _bassInit();
      }
      wasapiExclusive = exclusive;
      if (_fstream != null && _fPath != null) {
        setSource(_fPath!);
        setVolumeDsp(AppPreference.instance.playbackPref.volumeDsp);
        seek(lastPos);
        start();
      }
      return true;
    } catch (err) {
      LOGGER.e("[use exclusive mode] $err");
      showTextOnSnackBar(err.toString());
    }
    wasapiExclusive = prevState;
    return false;
  }

  /// if setSource has been called once,
  /// it will pause current channel and free current stream.
  void setSource(String path) {
    _cancelPauseTimer();
    _cancelFade();
    _nativeSliding = false;
    _pausePending = false;
    if (_fstream != null) {
      _positionUpdater?.cancel();
      freeFStream();
    }
    final pathPointer = path.toNativeUtf16() as ffi.Pointer<ffi.Void>;

    /// 设置 flags 为 BASS_UNICODE 才可以找到文件。
    const flags =
        BASS.BASS_UNICODE | BASS.BASS_SAMPLE_FLOAT | BASS.BASS_ASYNCFILE;
    const exclusiveFlags = flags | BASS.BASS_STREAM_DECODE;
    final handle = _bass.BASS_StreamCreateFile(
      BASS.FALSE,
      pathPointer,
      0,
      0,
      wasapiExclusive ? exclusiveFlags : flags,
    );

    if (handle != 0) {
      _fstream = handle;
      _fPath = path;
    } else {
      _fstream = null;
      _fPath = null;
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_INIT:
          _bassInit();
          setSource(path);
          break;
        case BASS.BASS_ERROR_NOTAVAIL:
          throw const FormatException(
              "The BASS_STREAM_AUTOFREE flag cannot be combined with the BASS_STREAM_DECODE flag.");
        case BASS.BASS_ERROR_ILLPARAM:
          throw const FormatException(
              "The length must be specified when streaming from memory.");
        case BASS.BASS_ERROR_FILEOPEN:
          throw const FormatException("The file could not be opened.");
        case BASS.BASS_ERROR_FILEFORM:
          throw const FormatException(
              "The file's format is not recognised/supported.");
        case BASS.BASS_ERROR_NOTAUDIO:
          throw const FormatException(
              "The file does not contain audio, or it also contains video and videos are disabled.");
        case BASS.BASS_ERROR_CODEC:
          throw const FormatException(
              "The file uses a codec that is not available/supported. This can apply to WAV and AIFF files.");
        case BASS.BASS_ERROR_FORMAT:
          throw const FormatException("The sample format is not supported.");
        case BASS.BASS_ERROR_SPEAKER:
          throw const FormatException(
              "The specified SPEAKER flags are invalid.");
        case BASS.BASS_ERROR_MEM:
          throw const FormatException("There is insufficient memory.");
        case BASS.BASS_ERROR_NO3D:
          throw const FormatException("Could not initialize 3D support.");
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException("Some other mystery problem!");
      }
    }
  }

  /// [BASS_ATTRIB_VOLDSP] attribute does have direct effect on decoding/recording channels.
  ///
  /// 用户手动调整音量时立即生效（打断进行中的淡入淡出），不引入延迟。
  void setVolumeDsp(double volume) {
    _targetVolume = volume;
    final wasPausing = _pausePending;
    _cancelPauseTimer();

    /// 若发生在暂停淡出过程中：淡出已被打断，
    /// 需立即补上真正的暂停，避免“显示已暂停但仍在播放”。
    if (wasPausing) {
      _applyVolume(0);
      _pauseNow();
      return;
    }

    /// 用户手动调整音量时立即生效（打断进行中的淡入），不引入延迟。
    _applyVolume(volume);
  }

  void _bassWasapiInit() {
    if (_bassWasapi.BASS_WASAPI_Init(
          -1,
          0,
          0,
          BASS.BASS_WASAPI_EXCLUSIVE | BASS.BASS_WASAPI_EVENT,
          0.05,
          0,
          ffi.Pointer<BASS.WASAPIPROC>.fromAddress(-1),
          ffi.Pointer<ffi.Void>.fromAddress(_fstream!),
        ) ==
        BASS.FALSE) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_WASAPI:
          throw const FormatException("WASAPI is not available.");
        case BASS.BASS_ERROR_DEVICE:
          throw const FormatException("device is invalid.");
        case BASS.BASS_ERROR_ALREADY:
          _bassWasapi.BASS_WASAPI_Free();
          _bassWasapiInit();
          break;
        case BASS.BASS_ERROR_NOTAVAIL:
          throw const FormatException(
              "Exclusive mode and/or event-driven buffering is unavailable on the device, or WASAPIPROC_PUSH is unavailable on input devices and when using event-driven buffering.");
        case BASS.BASS_ERROR_DRIVER:
          throw const FormatException("The driver could not be initialized.");
        case BASS.BASS_ERROR_HANDLE:
          throw const FormatException(
              "The BASS channel handle in user is invalid, or not of the required type.");
        case BASS.BASS_ERROR_FORMAT:
          throw const FormatException(
              "The specified format (or that of the BASS channel) is not supported by the device. If the BASS_WASAPI_AUTOFORMAT flag was specified, no other format could be found either.");
        case BASS.BASS_ERROR_BUSY:
          throw const FormatException(
              "The device is already in use, eg. another process may have initialized it in exclusive mode.");
        case BASS.BASS_ERROR_INIT:
          _bassInit();
          _bassWasapiInit();
          break;
        case BASS.BASS_ERROR_WASAPI_BUFFER:
          throw const FormatException(
              "buffer is too large or small (exclusive mode only).");
        case BASS.BASS_ERROR_WASAPI_CATEGORY:
          throw const FormatException(
              "The category/raw mode could not be set.");
        case BASS.BASS_ERROR_WASAPI_DENIED:
          throw const FormatException(
              "Access to the device is denied. This could be due to privacy settings.");
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException("Some other mystery problem!");
      }
    }
  }

  void _start_wasapiExclusive() {
    _bassWasapiInit();

    if (_bassWasapi.BASS_WASAPI_Start() == BASS.FALSE) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_INIT:
          _bassWasapiInit();
          _start_wasapiExclusive();
          break;
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException("Some other mystery problem!");
      }
    }
    _playerStateStreamController.add(playerState);
    _positionUpdater = _getPositionUpdater();
  }

  /// start/resume channel
  ///
  /// do nothing if [setSource] hasn't been called
  void start() {
    if (_fstream == null) return;

    _pausePending = false;
    _cancelPauseTimer();

    /// 关键：必须在启动通道之前把音量压到 0。
    /// 若先启动再设 0，通道会先以原音量出声（"突然变大"），
    /// 再被压到 0 后淡入（"变小最后恢复"），造成音量冲高抖动。
    _applyVolume(0);

    if (wasapiExclusive) {
      _start_wasapiExclusive();
    } else {
      if (_bass.BASS_ChannelStart(_fstream!) == 0) {
        switch (_bass.BASS_ErrorGetCode()) {
          case BASS.BASS_ERROR_HANDLE:
            throw const FormatException("handle is not a valid channel.");
          case BASS.BASS_ERROR_DECODE:
            throw const FormatException(
                "handle is a decoding channel, so cannot be played.");
          case BASS.BASS_ERROR_START:
            _startDevice();
            start();
            break;
        }
      }

      _playerStateStreamController.add(playerState);
      _positionUpdater = _getPositionUpdater();
    }

    /// 通道已在静音状态下启动，再从 0 平滑淡入到目标音量
    _fadeTo(_targetVolume);
  }

  void _pause_wasapiExclusive() {
    if (_bassWasapi.BASS_WASAPI_Stop(BASS.FALSE) == BASS.TRUE) {
      _playerStateStreamController.add(playerState);
      _positionUpdater?.cancel();
    }
  }

  /// 真正执行暂停（音量已淡出到 0）
  void _pauseNow() {
    if (_fstream == null) return;

    if (wasapiExclusive) {
      if (_bassWasapi.BASS_WASAPI_Stop(BASS.FALSE) == BASS.TRUE) {
        _positionUpdater?.cancel();
      }
    } else {
      if (_bass.BASS_ChannelPause(_fstream!) == 0) {
        switch (_bass.BASS_ErrorGetCode()) {
          case BASS.BASS_ERROR_HANDLE:
            throw const FormatException("handle is not a valid channel.");
          case BASS.BASS_ERROR_DECODE:
            throw const FormatException(
                "handle is a decoding channel, so cannot be played or paused.");
          case BASS.BASS_ERROR_NOPLAY:
            throw const FormatException("The channel is not playing.");
        }
      }
      _positionUpdater?.cancel();
    }

    _pausePending = false;
    _playerStateStreamController.add(PlayerState.paused);
  }

  /// pause channel, call [start] to resume channel
  ///
  /// 平滑把音量降到 0，渐变结束后再真正暂停通道，
  /// 实现“暂停时声音缓慢变小”而非突然停止。
  /// do nothing if [setSource] hasn't been called
  void pause() {
    if (_fstream == null) return;
    if (_pausePending) return;

    _pausePending = true;
    /// 立即通知 UI 为暂停状态，不必等淡出结束
    _playerStateStreamController.add(PlayerState.paused);

    /// 淡出到 0 后再真正暂停（onComplete 由渐变的定时器触发）
    _fadeTo(0, onComplete: () {
      if (_pausePending) _pauseNow();
    });
  }

  /// set channel's position to given [position]
  /// don't check if the position is valid.
  ///
  /// do nothing if [setSource] hasn't been called
  void seek(double position) {
    if (_fstream == null) return;

    if (_bass.BASS_ChannelSetPosition(
          _fstream!,
          _bass.BASS_ChannelSeconds2Bytes(_fstream!, position),
          BASS.BASS_POS_BYTE,
        ) ==
        0) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_HANDLE:
          throw const FormatException("handle is not a valid channel.");
        case BASS.BASS_ERROR_NOTFILE:
          throw const FormatException("The stream is not a file stream.");
        case BASS.BASS_ERROR_POSITION:
          throw const FormatException(
              "The requested position is invalid, eg. it is beyond the end or the download has not yet reached it.");
        case BASS.BASS_ERROR_NOTAVAIL:
          throw const FormatException(
              "The requested mode is not available. Invalid flags are ignored and do not result in this error.");
        case BASS.BASS_ERROR_UNKNOWN:
          throw const FormatException("Some other mystery problem!");
      }
    }
  }

  /// It is not necessary to individually free the samples/streams/musics
  /// as these are all automatically freed after [setSource] or [free] is called.
  ///
  /// do nothing if [setSource] hasn't been called
  void freeFStream() {
    if (_fstream == null) return;

    if (_bass.BASS_StreamFree(_fstream!) == 0) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_HANDLE:
          LOGGER.w("StreamFree is called on a invalid handle.");
          break;
        case BASS.BASS_ERROR_NOTAVAIL:
          throw const FormatException(
              "Device streams (STREAMPROC_DEVICE) cannot be freed.");
      }
    }
  }

  /// Frees all resources used by the output device,
  /// including all its samples, streams and MOD musics.
  ///
  /// Also free the bass.dll.
  void free() {
    _cancelPauseTimer();
    _cancelFade();
    if (wasapiExclusive) {
      _bassWasapi.BASS_WASAPI_Free();
    }

    if (_bass.BASS_Free() == 0) {
      switch (_bass.BASS_ErrorGetCode()) {
        case BASS.BASS_ERROR_INIT:
          LOGGER.w("BASS_Free is called before BASS_Init complete normally.");
          break;
        case BASS.BASS_ERROR_BUSY:
          throw const FormatException(
              "The device is currently being reinitialized.");
      }
    }

    _bassWasapiLib.close();
    _bassLib.close();

    _positionUpdater?.cancel();
    _playerStateStreamController.close();
    _positionStreamController.close();
    _beatStreamController.close();
    ffi.malloc.free(_fftBuffer);
  }
}
