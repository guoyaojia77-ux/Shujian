import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import '../../design/appearance.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/error_dialog.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/shujian_logo.dart';
import 'diagnostics_page.dart';
import 'update_ui.dart';
import '../../l10n/l10n.dart';

/// 主页左上角「设置」玻璃底部面板：
/// - 第一项为「外观」分段控件（跟随系统 / 浅色 / 深色），调用 [AppearanceController.set]；
/// - 第二项为「诊断」（后台检测），带未读 error 红点数量（已读位存 `diag.lastSeen`）；
/// - 底部展示品牌标志「书笺」（书 + 风铃）与「关于书笺」。
Future<void> showSettingsSheet(BuildContext context) async {
  final appearance = Appearance.maybeOf(context);
  final services = context.getInheritedWidgetOfExactType<AppScope>()?.services;
  final navigator = Navigator.of(context);

  final openDiagnostics = await showGlassBottomSheet<bool>(
    context: context,
    builder: (sheetContext) => _SettingsSheetBody(
      appearance: appearance,
      services: services,
    ),
  );

  if (openDiagnostics == true && navigator.mounted) {
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const DiagnosticsPage()),
    );
  }
}

class _SettingsSheetBody extends StatefulWidget {
  final AppearanceController? appearance;
  final AppServices? services;

  const _SettingsSheetBody({
    required this.appearance,
    required this.services,
  });

  @override
  State<_SettingsSheetBody> createState() => _SettingsSheetBodyState();
}

class _SettingsSheetBodyState extends State<_SettingsSheetBody> {
  int? _lastSeenMs;
  AppServices? _boundServices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services =
        widget.services ?? context.getInheritedWidgetOfExactType<AppScope>()?.services;
    if (!identical(_boundServices, services)) {
      _boundServices?.diagnostics.changes.removeListener(_onDiagChanged);
      _boundServices = services;
      services?.diagnostics.changes.addListener(_onDiagChanged);
      _loadLastSeen();
    }
  }

  @override
  void dispose() {
    _boundServices?.diagnostics.changes.removeListener(_onDiagChanged);
    super.dispose();
  }

  void _onDiagChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadLastSeen() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final raw = await services.settings.get(kDiagLastSeenKey);
      final parsed = int.tryParse(raw ?? '') ?? 0;
      if (mounted && identical(_boundServices, services)) {
        setState(() => _lastSeenMs = parsed);
      }
    } catch (_) {
      // 读取已读位失败时按 0 计，不隐藏未读错误
      if (mounted && identical(_boundServices, services)) {
        setState(() => _lastSeenMs = 0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final controller = widget.appearance ?? Appearance.maybeOf(context);
    final language = Language.maybeOf(context);
    final services = _boundServices;
    final unreadErrors = (services == null || _lastSeenMs == null)
        ? 0
        : countUnreadDiagErrors(services.diagnostics.entries, _lastSeenMs!);

    return Padding(
      key: const ValueKey('home_settings_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.l.settings, style: tok.groupTitleStyle.copyWith(fontSize: 19)),
          const SizedBox(height: 18),
          if (controller != null)
            ValueListenableBuilder<ThemeMode>(
              valueListenable: controller,
              builder: (context, currentMode, _) {
                return _AppearanceSection(
                  mode: currentMode,
                  onSelect: (next) async {
                    try {
                      await controller.set(next);
                    } catch (err, st) {
                      if (context.mounted) {
                        await showErrorSheet(
                          context,
                          source: context.l.errSwitchAppearance,
                          error: err,
                          stackTrace: st,
                        );
                      }
                    }
                  },
                );
              },
            )
          else
            _AppearanceSection(
              mode: ThemeMode.system,
              onSelect: (_) {},
            ),
          if (language != null) ...[
            const SizedBox(height: 16),
            ValueListenableBuilder<AppLanguage>(
              valueListenable: language,
              builder: (context, current, _) => _LanguageSection(
                value: current,
                onSelect: (next) async {
                  try {
                    await language.set(next);
                  } catch (err, st) {
                    if (context.mounted) {
                      await showErrorSheet(context, source: context.l.errSwitchLanguage, error: err, stackTrace: st);
                    }
                  }
                },
              ),
            ),
          ],
          if (services != null) ...[
            const SoftInsetDivider(indent: 0, verticalMargin: 16),
            _DiagnosticsRow(
              unreadErrors: unreadErrors,
              onTap: () => Navigator.of(context).pop(true),
            ),
            if (services.updater != null) ...[
              const SizedBox(height: 10),
              UpdateSettingsSection(updater: services.updater!),
            ],
          ],
          const SoftInsetDivider(indent: 0, verticalMargin: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const ShujianLogo(
                key: ValueKey('settings_brand_logo'),
                size: 24,
              ),
              const SizedBox(width: 8),
              Text(
                context.l.aboutShujian,
                key: const ValueKey('settings_about_label'),
                style: tok.microStyle.copyWith(color: tok.label3),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // 版权署名（作者 2026-12-16 定：每个软件都要署名并写明开源协议）
          Text(
            context.l.copyright,
            key: const ValueKey('settings_copyright'),
            textAlign: TextAlign.center,
            style: tok.microStyle.copyWith(color: tok.label3),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsRow extends StatelessWidget {
  final int unreadErrors;
  final VoidCallback onTap;

  const _DiagnosticsRow({
    required this.unreadErrors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      key: const ValueKey('settings_diagnostics_row'),
      onTap: onTap,
      pressedScale: 0.98,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: tok.fill2.withValues(alpha: tok.dark ? 0.65 : 0.78),
          shape: Fx.squircle(16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.monitor_heart_outlined, size: 19, color: tok.label2),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l.diagnostics, style: tok.cardTitleStyle.copyWith(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(
                      unreadErrors > 0 ? context.l.diagNewErrors(unreadErrors) : context.l.diagSubtitle,
                      style: tok.microStyle.copyWith(
                        color: unreadErrors > 0 ? tok.danger : tok.label3,
                      ),
                    ),
                  ],
                ),
              ),
              if (unreadErrors > 0) ...[
                Container(
                  key: const ValueKey('settings_diagnostics_badge'),
                  constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: ShapeDecoration(
                    color: tok.danger,
                    shape: Fx.squircle(11),
                  ),
                  child: Center(
                    child: Text(
                      unreadErrors > 99 ? '99+' : '$unreadErrors',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Tok.toastFg,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Icon(Icons.chevron_right_rounded, size: 19, color: tok.label3),
            ],
          ),
        ),
      ),
    );
  }
}

/// 外观：跟随系统 / 浅色 / 深色。
class _AppearanceSection extends StatelessWidget {
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onSelect;
  const _AppearanceSection({required this.mode, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return _SegmentedSection<ThemeMode>(
      icon: Icons.contrast_rounded,
      title: l.appearance,
      keyPrefix: 'settings_theme',
      options: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
      value: mode,
      labelOf: (m) => switch (m) {
        ThemeMode.system => l.followSystem,
        ThemeMode.light => l.themeLight,
        ThemeMode.dark => l.themeDark,
      },
      nameOf: (m) => m.name,
      onSelect: onSelect,
    );
  }
}

/// 语言：跟随系统 / 中文 / English / 日本語（语言名用它自己的文字写，换错了也认得回来）。
class _LanguageSection extends StatelessWidget {
  final AppLanguage value;
  final ValueChanged<AppLanguage> onSelect;
  const _LanguageSection({required this.value, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return _SegmentedSection<AppLanguage>(
      icon: Icons.translate_rounded,
      title: context.l.language,
      keyPrefix: 'settings_lang',
      options: AppLanguage.values,
      value: value,
      labelOf: (lang) => switch (lang) {
        AppLanguage.system => context.l.followSystem,
        AppLanguage.zh => '中文', // l10n-ok: 语言名用它自己的写法，哪种界面语言下都这样显示
        AppLanguage.en => 'English',
        AppLanguage.ja => '日本語', // l10n-ok: 同上
      },
      nameOf: (lang) => lang.name,
      onSelect: onSelect,
    );
  }
}

/// 设置里的分段选择：标题 + 一排选项，选中的那格有一块滑动的白底。
class _SegmentedSection<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final String keyPrefix;
  final List<T> options;
  final T value;
  final String Function(T) labelOf;
  final String Function(T) nameOf;
  final ValueChanged<T> onSelect;

  const _SegmentedSection({
    required this.icon,
    required this.title,
    required this.keyPrefix,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.nameOf,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final mode = value;
    final selectedIndex = options.indexOf(mode).clamp(0, options.length - 1);
    final alignX = -1.0 + (2.0 * selectedIndex / (options.length - 1));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: tok.label2),
            const SizedBox(width: 8),
            Text(title, style: tok.cardTitleStyle),
          ],
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: tok.fill2.withValues(alpha: tok.dark ? 0.85 : 0.90),
            shape: Fx.squircle(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: SizedBox(
              height: 40,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedAlign(
                      duration: still ? Duration.zero : Fx.medium,
                      curve: Fx.spring,
                      alignment: Alignment(alignX, 0),
                      child: FractionallySizedBox(
                        widthFactor: 1 / options.length,
                        heightFactor: 1,
                        child: DecoratedBox(
                          key: ValueKey('${keyPrefix}_sliding_pill'),
                          decoration: ShapeDecoration(
                            color: tok.card,
                            shape: Fx.squircle(14),
                            shadows: [
                              BoxShadow(
                                color: tok.shadow.withValues(alpha: tok.dark ? 0.35 : 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final item in options)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: item == mode,
                            label: labelOf(item),
                            child: Pressable(
                              key: ValueKey('${keyPrefix}_${nameOf(item)}'),
                              onTap: () => onSelect(item),
                              pressedScale: 0.95,
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  duration: still ? Duration.zero : Fx.quick,
                                  curve: Fx.fluid,
                                  style: tok.actionStyle.copyWith(
                                    fontSize: 14,
                                    fontWeight: item == mode ? FontWeight.w600 : FontWeight.w400,
                                    color: item == mode ? tok.label : tok.label2,
                                  ),
                                  child: Text(labelOf(item), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
