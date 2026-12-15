import 'package:dollarium/legal.dart';
import 'package:dollarium/ui.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('bundled legal documents open offline in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const titles = [
      'Политика конфиденциальности Dollarium',
      'Пользовательское соглашение и условия использования Dollarium',
      'Возрастная маркировка',
    ];
    for (final brightness in Brightness.values) {
      for (final doc in LegalDocument.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: app.style(brightness),
            home: LegalReader(doc, key: ValueKey((brightness, doc))),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 30));
          if (find.text(titles[doc.index]).evaluate().isNotEmpty) break;
        }
        expect(find.text(titles[doc.index]), findsOneWidget);
        expect(find.textContaining('Редакция 0.6.0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
