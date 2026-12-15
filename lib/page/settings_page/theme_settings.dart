import 'dart:io';
import 'package:coriander_player/src/rust/api/installed_font.dart';
import 'package:coriander_player/utils.dart';
import 'package:flutter/services.dart';
import 'package:coriander_player/app_settings.dart';
import 'package:coriander_player/component/settings_tile.dart';
import 'package:coriander_player/page/settings_page/theme_picker_dialog.dart';
import 'package:coriander_player/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

class ThemeSelector extends StatelessWidget {
  const ThemeSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "修改主题",
      action: FilledButton.icon(
        onPressed: () async {
          final seedColor = await showDialog<Color>(
            context: context,
            builder: (context) => const ThemePickerDialog(),
          );
          if (seedColor == null) return;

          ThemeProvider.instance.applyTheme(seedColor: seedColor);
          AppSettings.instance.defaultTheme = seedColor.value;
          await AppSettings.instance.saveSettings();
        },
        label: const Text("主题选择器"),
        icon: const Icon(Symbols.palette),
      ),
    );
  }
}

class ThemeModeControl extends StatefulWidget {
  const ThemeModeControl({super.key});

  @override
  State<ThemeModeControl> createState() => _ThemeModeControlState();
}

class _ThemeModeControlState extends State<ThemeModeControl> {
  final settings = AppSettings.instance;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "主题模式",
      action: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment<ThemeMode>(
            value: ThemeMode.light,
            icon: Icon(Symbols.light_mode),
          ),
          ButtonSegment<ThemeMode>(
            value: ThemeMode.dark,
            icon: Icon(Symbols.dark_mode),
          ),
        ],
        selected: {settings.themeMode},
        onSelectionChanged: (newSelection) async {
          if (newSelection.first == settings.themeMode) return;

          setState(() {
            settings.themeMode = newSelection.first;
          });
          ThemeProvider.instance.applyThemeMode(settings.themeMode);
          await settings.saveSettings();
        },
      ),
    );
  }
}

class DynamicThemeSwitch extends StatefulWidget {
  const DynamicThemeSwitch({super.key});

  @override
  State<DynamicThemeSwitch> createState() => _DynamicThemeSwitchState();
}

class _DynamicThemeSwitchState extends State<DynamicThemeSwitch> {
  final settings = AppSettings.instance;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "动态主题",
      action: Switch(
        value: settings.dynamicTheme,
        onChanged: (_) async {
          setState(() {
            settings.dynamicTheme = !settings.dynamicTheme;
          });
          await settings.saveSettings();
        },
      ),
    );
  }
}

class UseSystemThemeSwitch extends StatefulWidget {
  const UseSystemThemeSwitch({super.key});

  @override
  State<UseSystemThemeSwitch> createState() => _UseSystemThemeSwitchState();
}

class _UseSystemThemeSwitchState extends State<UseSystemThemeSwitch> {
  final settings = AppSettings.instance;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "启动时使用系统主题",
      action: Switch(
        value: settings.useSystemTheme,
        onChanged: (_) async {
          setState(() {
            settings.useSystemTheme = !settings.useSystemTheme;
          });
          await settings.saveSettings();
        },
      ),
    );
  }
}

class UseSystemThemeModeSwitch extends StatefulWidget {
  const UseSystemThemeModeSwitch({super.key});

  @override
  State<UseSystemThemeModeSwitch> createState() =>
      _UseSystemThemeModeSwitchState();
}

class _UseSystemThemeModeSwitchState extends State<UseSystemThemeModeSwitch> {
  final settings = AppSettings.instance;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "启动时使用系统主题模式",
      action: Switch(
        value: settings.useSystemThemeMode,
        onChanged: (_) async {
          setState(() {
            settings.useSystemThemeMode = !settings.useSystemThemeMode;
          });
          await settings.saveSettings();
        },
      ),
    );
  }
}

class SelectFontCombobox extends StatelessWidget {
  const SelectFontCombobox({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      description: "自定义字体",
      action: FilledButton.icon(
        onPressed: () async {
          final installedFont = await getInstalledFonts();
          if (installedFont == null || installedFont.isEmpty) {
            showTextOnSnackBar("无法获取字体");
            return;
          }

          if (context.mounted) {
            final selectedFont = await showDialog<InstalledFont>(
              context: context,
              builder: (context) => _FontSelector(installedFont: installedFont),
            );
            if (selectedFont == null) return;

            try {
              final fontLoader = FontLoader(selectedFont.fullName);
              fontLoader.addFont(
                File(selectedFont.path).readAsBytes().then((value) {
                  return ByteData.sublistView(value);
                }),
              );
              await fontLoader.load();
              ThemeProvider.instance.changeFontFamily(selectedFont.fullName);

              final settings = AppSettings.instance;
              settings.fontFamily = selectedFont.fullName;
              settings.fontPath = selectedFont.path;
              await settings.saveSettings();
            } catch (err) {
              ThemeProvider.instance.changeFontFamily(null);
              LOGGER.e("[select font] $err");
              if (context.mounted) {
                showTextOnSnackBar(err.toString());
              }
            }
          }
        },
        label: const Text("选择字体"),
        icon: const Icon(Symbols.text_fields),
      ),
    );
  }
}

/// 把常见英文字体名显示为中文，未收录的字体保留字体文件内的名称。
/// Rust 侧会优先读取字体里的简体中文字体名，这里再补一层常用字体映射。
String localizedFontName(String fontName) {
  final name = fontName.trim().replaceAll(RegExp(r"\s+"), " ");
  final lower = name.toLowerCase();

  const exactNames = <String, String>{
    "microsoft yahei": "微软雅黑",
    "microsoft jhenghei": "微软正黑体",
    "microsoft sans serif": "微软无衬线体",
    "simsun": "宋体",
    "nsimsun": "新宋体",
    "simhei": "黑体",
    "kaiti": "楷体",
    "kaiti sc": "楷体",
    "stkaiti": "华文楷体",
    "fangsong": "仿宋",
    "fangsong sc": "仿宋",
    "dengxian": "等线",
    "deng": "等线",
    "noto sans cjk sc": "思源黑体",
    "noto serif cjk sc": "思源宋体",
    "source han sans sc": "思源黑体",
    "source han sans cn": "思源黑体",
    "source han serif sc": "思源宋体",
    "source han serif cn": "思源宋体",
    "sarasa gothic sc": "更纱黑体",
    "harmonyos sans sc": "鸿蒙黑体",
    "alibaba puhuiti": "阿里巴巴普惠体",
    "smiley sans": "得意黑",
    "lxgw wenkai": "霞鹜文楷",
    "times new roman": "新罗马体",
    "courier new": "新信使体",
    "comic sans ms": "漫画体",
    "georgia": "乔治亚体",
    "verdana": "维达纳体",
    "tahoma": "塔霍马体",
    "calibri": "卡利布里体",
    "cambria": "坎布里亚体",
    "consolas": "康索拉斯等宽体",
    "candara": "坎达拉体",
    "segoe ui": "西格玛界面体",
    "arial": "阿利亚无衬线体",
    "arial narrow": "阿利亚窄体",
    "symbol": "符号字体",
    "wingdings": "装饰符号字体",
  };
  final exact = exactNames[lower];
  if (exact != null) return exact;

  const fontPrefixes = <String, String>{
    "microsoft yahei ui": "微软雅黑界面",
    "microsoft jhenghei ui": "微软正黑体界面",
    "microsoft yahei": "微软雅黑",
    "microsoft jhenghei": "微软正黑体",
    "simsun-extb": "宋体扩展B",
    "dengxian": "等线",
    "noto sans cjk sc": "思源黑体",
    "noto serif cjk sc": "思源宋体",
    "source han sans sc": "思源黑体",
    "source han serif sc": "思源宋体",
    "sarasa gothic sc": "更纱黑体",
    "smiley sans": "得意黑",
    "lxgw wenkai": "霞鹜文楷",
    "times new roman": "新罗马体",
    "courier new": "新信使体",
    "comic sans ms": "漫画体",
    "segoe ui": "西格玛界面体",
    "arial": "阿利亚无衬线体",
  };

  final prefixes = fontPrefixes.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final prefix in prefixes) {
    if (!lower.startsWith(prefix)) continue;
    final suffix = name.substring(prefix.length).trim();
    if (suffix.isEmpty) return fontPrefixes[prefix]!;

    const styles = <String, String>{
      "thin": "纤细",
      "extra light": "特细",
      "light": "细体",
      "regular": "常规",
      "normal": "常规",
      "medium": "中等",
      "semibold": "半粗",
      "semi bold": "半粗",
      "bold": "粗体",
      "extra bold": "特粗",
      "black": "特黑",
      "italic": "斜体",
      "oblique": "倾斜",
    };
    final translatedStyles = suffix
        .split(" ")
        .map((part) => styles[part.toLowerCase()] ?? part)
        .join(" ");
    return "${fontPrefixes[prefix]} $translatedStyles";
  }

  return name;
}

/// 字体粗细选择：点击按钮后在屏幕中央弹出选项框，
/// 弹窗样式与主题选择器 / 字体选择器保持一致。
class FontWeightControl extends StatelessWidget {
  const FontWeightControl({super.key});

  static const weights = <FontWeight>[
    FontWeight.w100,
    FontWeight.w300,
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w700,
    FontWeight.w900,
  ];

  static String label(FontWeight w) {
    return switch (w.value) {
      100 => "极细",
      300 => "细",
      400 => "常规",
      500 => "中等",
      700 => "粗",
      900 => "特粗",
      _ => "${w.value}",
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final selected = weights.contains(theme.fontWeight)
        ? theme.fontWeight
        : FontWeight.w400;
    return SettingsTile(
      description: "字体粗细",
      action: FilledButton.icon(
        onPressed: () async {
          final result = await showDialog<FontWeight>(
            context: context,
            builder: (context) => _FontWeightSelector(current: selected),
          );
          if (result == null) return;
          theme.changeFontWeight(result);
          await AppSettings.instance.saveSettings();
        },
        label: const Text("选择粗细"),
        icon: const Icon(Symbols.format_bold),
      ),
    );
  }
}

class _FontWeightSelector extends StatelessWidget {
  const _FontWeightSelector({required this.current});
  final FontWeight current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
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
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  "字体粗细",
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 18.0,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              for (final weight in FontWeightControl.weights)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  selected: weight.value == current.value,
                  selectedTileColor: scheme.secondaryContainer,
                  leading: Radio<FontWeight>(
                    value: weight,
                    groupValue: current,
                    onChanged: (_) => Navigator.pop(context, weight),
                  ),
                  title: Text(
                    FontWeightControl.label(weight),
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontWeight: weight,
                    ),
                  ),
                  onTap: () => Navigator.pop(context, weight),
                ),
              const SizedBox(height: 16.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("取消"),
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

class _FontSelector extends StatelessWidget {
  const _FontSelector({required this.installedFont});
  final List<InstalledFont> installedFont;

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12.0),
      ),
      child: SizedBox(
        width: 350.0,
        height: 400,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  "选择字体",
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 18.0,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                "当前字体：${theme.fontFamily == null ? "默认" : localizedFontName(theme.fontFamily!)}",
              ),
              const SizedBox(height: 8.0),
              Expanded(
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView.builder(
                    itemCount: installedFont.length,
                    itemExtent: 64,
                    itemBuilder: (context, i) => ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      title: Text(localizedFontName(installedFont[i].fullName)),
                      subtitle: installedFont[i].fullName !=
                              localizedFontName(installedFont[i].fullName)
                          ? Text(
                              installedFont[i].fullName,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12.0,
                              ),
                            )
                          : null,
                      onTap: () => Navigator.pop(context, installedFont[i]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("取消"),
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
