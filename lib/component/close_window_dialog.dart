import 'package:coriander_player/app_exit.dart';
import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/tray_service.dart';
import 'package:flutter/material.dart';

/// 根据设置直接执行关闭动作，或先弹出选择框。
Future<void> handleWindowClose(BuildContext context) async {
  final settings = AppSettings.instance;
  late final CloseBehavior choice;

  if (settings.closeBehavior == CloseBehavior.ask) {
    final picked = await showCloseWindowDialog(context);
    if (picked == null) return;
    choice = picked;
  } else {
    choice = settings.closeBehavior;
  }

  if (choice == CloseBehavior.minimizeToTray) {
    await TrayService.instance.minimizeToTray();
  } else {
    await quitMyselfPlayer();
  }
}

/// 点击右上角 X 时的选择弹窗。
/// 返回 null 表示取消；否则返回用户选择的具体行为。
Future<CloseBehavior?> showCloseWindowDialog(BuildContext context) {
  final settings = AppSettings.instance;
  final remembered = settings.closeBehavior != CloseBehavior.ask;

  return showDialog<CloseBehavior>(
    context: context,
    builder: (context) => _CloseWindowDialog(
      initialChoice: remembered ? settings.closeBehavior : CloseBehavior.minimizeToTray,
      initialRemember: remembered,
    ),
  );
}

class _CloseWindowDialog extends StatefulWidget {
  const _CloseWindowDialog({
    required this.initialChoice,
    required this.initialRemember,
  });

  final CloseBehavior initialChoice;
  final bool initialRemember;

  @override
  State<_CloseWindowDialog> createState() => _CloseWindowDialogState();
}

class _CloseWindowDialogState extends State<_CloseWindowDialog> {
  late CloseBehavior _choice = widget.initialChoice;
  late bool _remember = widget.initialRemember;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12.0),
      ),
      child: SizedBox(
        width: 360.0,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  "关闭窗口",
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 18.0,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                "你希望点击右上角 X 时执行什么操作？",
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8.0),
              RadioListTile<CloseBehavior>(
                title: const Text("最小化到系统托盘"),
                value: CloseBehavior.minimizeToTray,
                groupValue: _choice,
                onChanged: (value) => setState(() => _choice = value!),
              ),
              RadioListTile<CloseBehavior>(
                title: const Text("关闭播放器"),
                value: CloseBehavior.exit,
                groupValue: _choice,
                onChanged: (value) => setState(() => _choice = value!),
              ),
              CheckboxListTile(
                title: const Text("记住我的选择"),
                value: _remember,
                onChanged: (value) => setState(() => _remember = value ?? false),
              ),
              const SizedBox(height: 16.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("取消"),
                  ),
                  const SizedBox(width: 8.0),
                  TextButton(
                    onPressed: () async {
                      final settings = AppSettings.instance;
                      settings.closeBehavior =
                          _remember ? _choice : CloseBehavior.ask;
                      await settings.saveSettings();
                      if (context.mounted) {
                        Navigator.pop(context, _choice);
                      }
                    },
                    child: const Text("确定"),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
