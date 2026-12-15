import 'package:coriander_player/app_preference.dart';
import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/hotkeys_helper.dart';
import 'package:coriander_player/library/playlist.dart';
import 'package:coriander_player/lyric/lyric_source.dart';
import 'package:coriander_player/play_service/play_service.dart';
import 'package:coriander_player/utils.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// 统一的退出流程：保存数据、释放资源、移除托盘图标，最后关闭窗口。
Future<void> quitMyselfPlayer() async {
  try {
    PlayService.instance.close();

    await savePlaylists();
    await saveLyricSources();
    await AppSettings.instance.saveSettings();
    await AppPreference.instance.save();

    await HotkeysHelper.unregisterAll();
  } catch (err, trace) {
    LOGGER.e("[quit] $err", stackTrace: trace);
  }

  try {
    await trayManager.destroy();
  } catch (err, trace) {
    LOGGER.e("[quit tray] $err", stackTrace: trace);
  }

  await windowManager.close();
}
