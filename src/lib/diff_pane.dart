import 'package:flutter/material.dart';
import 'workspace.dart';

typedef _Line = ({int index, String text, int? before, int? after});

class DiffPane extends StatelessWidget {
  const DiffPane(
      {super.key,
      required this.text,
      required this.split,
      required this.patch,
      required this.action,
      required this.lineAction,
      required this.onApply});
  final String text, action, lineAction;
  final bool split;
  final Patch? patch;
  final ValueChanged<int> onApply;
  static final range = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)');
  @override
  Widget build(BuildContext context) {
    final rows = <(_Line?, _Line?)>[];
    final lines = text.split('\n');
    int? old, next;
    final allowLines = patch != null && !text.contains(r'\ No newline');
    int pair = -1;
    for (int i = 0; i < lines.length; i++) {
      final s = lines[i];
      final match = range.firstMatch(s);
      if (s.startsWith('diff --git ')) {
        old = null;
        next = null;
      }
      if (match != null) {
        old = int.parse(match[1]!);
        next = int.parse(match[2]!);
        rows.add(((index: i, text: s, before: null, after: null), null));
        continue;
      }
      final minus = old != null && s.startsWith('-'),
          plus = next != null && s.startsWith('+');
      final contextLine = s.startsWith(' ') && old != null;
      final line = (
        index: i,
        text: s,
        before: minus || contextLine ? old : null,
        after: plus || contextLine ? next : null
      );
      if (line.before != null) old = old! + 1;
      if (line.after != null) next = next! + 1;
      if (split && minus && pair < 0) pair = rows.length;
      if (!minus && !plus) pair = -1;
      if (split && plus) {
        if (pair >= 0 && pair < rows.length) {
          rows[pair] = (rows[pair].$1, line);
          pair++;
          if (pair >= rows.length) pair = -1;
        } else {
          rows.add((null, line));
        }
      } else {
        rows.add((line, split && contextLine ? line : null));
      }
    }
    Widget cell(_Line? line, {bool right = false}) {
      if (line == null) return const SizedBox.shrink();
      final s = line.text;
      final light = Theme.of(context).brightness == Brightness.light;
      final color = s.startsWith('+')
          ? light
              ? const Color(0xff006635)
              : const Color(0xff87e5af)
          : s.startsWith('-')
              ? light
                  ? const Color(0xff9f2020)
                  : const Color(0xffff9a99)
              : s.startsWith('@@')
                  ? light
                      ? Colors.blue.shade800
                      : Colors.lightBlueAccent
                  : null;
      Widget number(int? n) {
        final clickable = allowLines &&
            n != null &&
            (line.before == null || line.after == null);
        final value = SizedBox(
            width: 42,
            child: Text(n?.toString() ?? '',
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 11,
                    color: clickable
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).hintColor)));
        return clickable
            ? Tooltip(
                message: lineAction,
                child: InkWell(onTap: () => onApply(line.index), child: value))
            : value;
      }

      return Container(
          color: color?.withAlpha(22),
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!split || !right) number(line.before),
            if (!split || right) number(line.after),
            const SizedBox(width: 10),
            Expanded(
                child: Text(s,
                    style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 13,
                        height: 1.55,
                        color:
                            color ?? Theme.of(context).colorScheme.onSurface))),
            if (patch?.hunks.containsKey(line.index) == true)
              TextButton(
                  onPressed: () => onApply(line.index), child: Text(action))
          ]));
    }

    return SelectionArea(
        child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final (left, right) = rows[i];
              if (!split || (right == null && left?.before == null))
                return cell(left);
              return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cell(left)),
                    Expanded(child: cell(right, right: true))
                  ]);
            }));
  }
}
