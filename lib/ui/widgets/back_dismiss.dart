import 'package:material_ui/material_ui.dart';

/// 把页面里的临时状态（多选等）登记到系统返回键：开着时按返回先收起它，不退出页面、不把软件切到后台。
///
/// 根因：多选这类状态只活在页面自己的 State 里，系统返回键只认路由——首页那一层的路由一被弹出，整个软件就退到后台。
/// 用法：`BackDismissScope(active: _selectionMode, onDismiss: () => _setSelectionMode(false), child: ...)`。
/// 页面在主界面的页切换容器里看不见时（TickerMode 关着）不拦，免得在别的页按返回被看不见的多选吞掉。
class BackDismissScope extends StatelessWidget {
  final bool active;
  final VoidCallback onDismiss;
  final Widget child;

  const BackDismissScope({super.key, required this.active, required this.onDismiss, required this.child});

  @override
  Widget build(BuildContext context) {
    final blocking = active && TickerMode.valuesOf(context).enabled;
    return PopScope(
      canPop: !blocking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && blocking) onDismiss();
      },
      child: child,
    );
  }
}
