import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/screens/shell/app_shell.dart';
import 'package:insync/widgets/edge_swipe_to_tab.dart';

/// Swiping past a tab's own first or last page moves the bottom bar on;
/// swiping between its pages, or inside a sideways list, doesn't.
void main() {
  Future<void> show(WidgetTester t, PageController c) =>
      t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EdgeSwipeToTab(
            before: 2,
            after: 4,
            child: PageView(controller: c, children: [
              Column(children: [
                const Text('one'),
                SizedBox(
                  height: 80,
                  child: ListView(
                    key: const Key('row'),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < 30; i++)
                        const SizedBox(width: 60, child: Text('x'))
                    ],
                  ),
                ),
              ]),
              const Center(child: Text('two')),
            ]),
          ),
        ),
      ));

  testWidgets('past the last page: the next bottom tab', (t) async {
    AppShell.tabRequest.value = null;
    final c = PageController();
    await show(t, c);
    await t.drag(find.byType(PageView), const Offset(-500, 0));
    await t.pumpAndSettle();
    expect(find.text('two'), findsOneWidget);
    expect(AppShell.tabRequest.value, isNull); // just changed page
    await t.drag(find.byType(PageView), const Offset(-400, 0));
    await t.pumpAndSettle();
    expect(AppShell.tabRequest.value, 4);
  });

  testWidgets('back past the first page: the bottom tab before', (t) async {
    AppShell.tabRequest.value = null;
    await show(t, PageController());
    await t.drag(find.text('one'), const Offset(400, 0));
    await t.pumpAndSettle();
    expect(AppShell.tabRequest.value, 2);
  });

  testWidgets('a sideways list inside a page never changes tab', (t) async {
    AppShell.tabRequest.value = null;
    await show(t, PageController());
    await t.drag(find.byKey(const Key('row')), const Offset(400, 0));
    await t.pumpAndSettle();
    expect(AppShell.tabRequest.value, isNull);
  });
}
