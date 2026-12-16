// 系统控件（文本框复制/粘贴菜单等）必须是中文：MaterialApp 要配本地化代理，否则 Flutter 默认英文。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/main.dart';

void main() {
  testWidgets('书笺的系统控件文字是简体中文（复制、粘贴、剪切、全选）', (tester) async {
    // 不带服务启动会进「没能启动」页，用的是同一个 MaterialApp 配置。
    await tester.pumpWidget(const ShujianApp(startError: 'test'));
    await tester.pumpAndSettle();
    final l = MaterialLocalizations.of(tester.element(find.byType(Scaffold).first));
    expect(l.copyButtonLabel, '复制');
    expect(l.pasteButtonLabel, '粘贴');
    expect(l.cutButtonLabel, '剪切');
    expect(l.selectAllButtonLabel, '全选');
  });
}
