// 表格编辑：格子直接点进去写；底部加行、加列；长按行号/列号删掉那一行/列。返回时交回新表格（没改动返回 null）。
import 'package:material_ui/material_ui.dart';

import '../../../contracts/attachments.dart';
import '../../../design/fx.dart';
import '../../../l10n/l10n.dart';
import '../../theme/tokens.dart';

class TableEditorPage extends StatefulWidget {
  final TableData initial;
  const TableEditorPage({super.key, required this.initial});

  @override
  State<TableEditorPage> createState() => _TableEditorPageState();
}

class _TableEditorPageState extends State<TableEditorPage> {
  late final List<List<TextEditingController>> _cells = [
    for (final r in widget.initial.squared().rows) [for (final c in r) TextEditingController(text: c)],
  ];

  int get _cols => _cells.isEmpty ? 0 : _cells.first.length;

  TableData get _data => TableData([for (final r in _cells) [for (final c in r) c.text]]);

  @override
  void dispose() {
    for (final r in _cells) {
      for (final c in r) {
        c.dispose();
      }
    }
    super.dispose();
  }

  void _addRow() => setState(() => _cells.add([for (var i = 0; i < _cols; i++) TextEditingController()]));

  void _addCol() => setState(() {
        for (final r in _cells) {
          r.add(TextEditingController());
        }
      });

  void _removeRow(int i) {
    if (_cells.length <= 1) return;
    setState(() {
      for (final c in _cells.removeAt(i)) {
        c.dispose();
      }
    });
  }

  void _removeCol(int j) {
    if (_cols <= 1) return;
    setState(() {
      for (final r in _cells) {
        r.removeAt(j).dispose();
      }
    });
  }

  void _done() {
    final now = _data;
    final changed = now.toJson().toString() != widget.initial.squared().toJson().toString();
    Navigator.of(context).pop(changed ? now : null);
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final l = context.l;
    const cellW = 132.0;
    final line = BorderSide(color: tok.label3.withValues(alpha: 0.35), width: 0.8);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        backgroundColor: tok.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
                child: Row(
                  children: [
                    IconButton(tooltip: l.back, icon: const Icon(Icons.arrow_back_rounded), onPressed: _done),
                    Expanded(child: Text(l.attachTable, style: tok.groupTitleStyle)),
                    TextButton(key: const ValueKey('table_done'), onPressed: _done, child: Text(l.done)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(l.tableEditHint, style: tok.microStyle.copyWith(color: tok.label3)),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 列号：长按删列
                        Row(children: [
                          const SizedBox(width: 30),
                          for (var j = 0; j < _cols; j++)
                            Pressable(
                              onLongPress: () => _removeCol(j),
                              child: SizedBox(
                                width: cellW,
                                height: 24,
                                child: Center(
                                  child: Text(String.fromCharCode(65 + j % 26),
                                      style: tok.microStyle.copyWith(color: tok.label3)),
                                ),
                              ),
                            ),
                        ]),
                        for (var i = 0; i < _cells.length; i++)
                          Row(children: [
                            Pressable(
                              onLongPress: () => _removeRow(i),
                              child: SizedBox(
                                width: 30,
                                child: Text('${i + 1}',
                                    textAlign: TextAlign.center, style: tok.microStyle.copyWith(color: tok.label3)),
                              ),
                            ),
                            for (var j = 0; j < _cols; j++)
                              Container(
                                width: cellW,
                                decoration: BoxDecoration(
                                  color: i == 0 ? tok.fill2.withValues(alpha: 0.6) : tok.cardTranslucent,
                                  border: Border(
                                    top: i == 0 ? line : BorderSide.none,
                                    left: j == 0 ? line : BorderSide.none,
                                    right: line,
                                    bottom: line,
                                  ),
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                child: TextField(
                                  key: ValueKey('table_cell_${i}_$j'),
                                  controller: _cells[i][j],
                                  maxLines: null,
                                  style: tok.bodyStyle.copyWith(
                                    fontSize: 14.5,
                                    fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                  decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
                                ),
                              ),
                          ]),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('table_add_row'),
                        onPressed: _addRow,
                        icon: const Icon(Icons.table_rows_outlined, size: 18),
                        label: Text(l.tableAddRow),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('table_add_col'),
                        onPressed: _addCol,
                        icon: const Icon(Icons.view_column_outlined, size: 18),
                        label: Text(l.tableAddCol),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
