import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trideta_v2/widgets/lazy_indexed_stack.dart';

/// Counts how many times it was built and keeps a counter in its state, so a
/// test can see when a tab is first built and that it stays alive.
class _Tab extends StatefulWidget {
  final String name;
  final Map<String, int> starts;
  const _Tab(this.name, this.starts);
  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  @override
  void initState() {
    super.initState();
    widget.starts[widget.name] = (widget.starts[widget.name] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) =>
      Text(widget.name, textDirection: TextDirection.ltr);
}

void main() {
  Widget stack(int index, Map<String, int> starts) => Directionality(
        textDirection: TextDirection.ltr,
        child: LazyIndexedStack(
          index: index,
          children: [
            _Tab('home', starts),
            _Tab('wards', starts),
            _Tab('alerts', starts),
          ],
        ),
      );

  testWidgets('a tab is built only when first opened, then kept alive', (tester) async {
    final starts = <String, int>{};
    await tester.pumpWidget(stack(0, starts));
    expect(starts, {'home': 1});

    await tester.pumpWidget(stack(2, starts));
    expect(starts, {'home': 1, 'alerts': 1});
    expect(find.text('alerts'), findsOneWidget);

    // Back to the first tab and again to the third: nothing starts over.
    await tester.pumpWidget(stack(0, starts));
    await tester.pumpWidget(stack(2, starts));
    expect(starts, {'home': 1, 'alerts': 1});
  });
}
