// 外观：跟随系统 / 浅色 / 深色。全 App 共用一个控制器，入口在主页左上角的设置。
// 切换时 MaterialApp 用 [Appearance.transition] 把整套颜色平滑过渡过去，不闪。
import 'package:material_ui/material_ui.dart';

import '../contracts/repositories.dart';

const kThemeModeKey = 'app.themeMode';

class AppearanceController extends ValueNotifier<ThemeMode> {
  final SettingsStore _store;
  AppearanceController(this._store) : super(ThemeMode.system);

  /// 读不到或存的值不认识就用「跟随系统」；读库出错照实抛给调用方（启动流程会显示原始报错）。
  Future<void> load() async {
    final raw = await _store.get(kThemeModeKey);
    value = ThemeMode.values.firstWhere((m) => m.name == raw, orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode mode) async {
    if (mode == value) return;
    value = mode;
    await _store.set(kThemeModeKey, mode.name);
  }
}

/// 让任意页面拿到外观控制器：`Appearance.of(context)`。
class Appearance extends InheritedNotifier<AppearanceController> {
  const Appearance({super.key, required AppearanceController controller, required super.child})
      : super(notifier: controller);

  static const transition = Duration(milliseconds: 420);

  static AppearanceController of(BuildContext context) {
    final a = context.dependOnInheritedWidgetOfExactType<Appearance>();
    assert(a != null, '外面没有包 Appearance（main.dart 里组装）');
    return a!.notifier!;
  }

  static AppearanceController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Appearance>()?.notifier;
}

extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
        ThemeMode.system => '跟随系统',
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
      };
}
