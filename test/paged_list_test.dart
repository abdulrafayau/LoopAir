import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loopair/core/widgets.dart';

void main() {
  testWidgets('a long list is built one page at a time and can be read to the end', (t) async {
    Widget app(int n) => MaterialApp(
          home: Scaffold(
            body: ListView(children: [
              PagedGroupCard<int>(items: List.generate(n, (i) => i), row: (i) => SizedBox(height: 10, child: Text('row $i'))),
            ]),
          ),
        );
    await t.pumpWidget(app(90));
    expect(find.textContaining('row ', skipOffstage: false), findsNWidgets(40));
    for (final left in [50, 10]) {
      final more = find.text('Show more ($left left)', skipOffstage: false);
      await t.ensureVisible(more);
      await t.pumpAndSettle();
      await t.tap(more);
      await t.pumpAndSettle();
    }
    expect(find.textContaining('row ', skipOffstage: false), findsNWidgets(90));
    expect(find.textContaining('Show more', skipOffstage: false), findsNothing);

    await t.pumpWidget(app(5));
    expect(find.textContaining('row ', skipOffstage: false), findsNWidgets(5));
  });
}
