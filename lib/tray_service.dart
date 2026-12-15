import 'package:coriander_player/app_exit.dart';
import 'package:flutter/material.dart' hide MenuItem;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// 系统托盘：最小化到托盘后从这里恢复窗口或退出播放器。
class TrayService with TrayListener {
  TrayService._();
  static final TrayService instance = TrayService._();

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    try {
      await trayManager.setIcon("app_icon.ico");
      await trayManager.setToolTip("Myself Player");
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: "show_window", label: "显示窗口"),
            MenuItem.separator(),
            MenuItem(key: "exit_app", label: "退出播放器"),
          ],
        ),
      );
      trayManager.addListener(this);
      _initialized = true;
    } catch (_) {
      // 托盘初始化失败不应影响播放器正常使用。
    }
  }

  Future<void> minimizeToTray() async {
    await windowManager.hide();
  }

  Future<void> showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconMouseDown() {
    showWindow();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case "show_window":
        showWindow();
        break;
      case "exit_app":
        quitMyselfPlayer();
        break;
    }
  }
}
