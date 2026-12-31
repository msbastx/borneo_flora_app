// Widget tests for the capture guide shown on first launch.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/features/guide/capture_guide_screen.dart';
import 'package:kalimantanbio_mobile/main.dart';

const List<String> _titles = [
  'Kenali flora Kalimantan dari satu foto',
  'Isi bingkai dengan satu bagian tumbuhan',
  'Persentase itu keyakinan model, bukan kepastian',
  'Kirim temuan, lengkapi peta sebaran',
];

void main() {
  testWidgets('layar panduan awal dapat dibangun', (WidgetTester tester) async {
    await tester.pumpWidget(const FloraApp(seenGuide: false));
    await tester.pump();

    expect(find.text(_titles.first), findsOneWidget);
  });

  testWidgets('tombol Lanjut membuka empat langkah panduan berurutan', (
    WidgetTester tester,
  ) async {
    int finished = 0;
    await tester.pumpWidget(
      MaterialApp(home: CaptureGuideScreen(onFinish: () => finished++)),
    );
    await tester.pumpAndSettle();

    for (int i = 1; i < _titles.length; i++) {
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      expect(find.text(_titles[i]), findsOneWidget);
    }
    expect(find.text('Mulai identifikasi'), findsOneWidget);
    await tester.tap(find.text('Mulai identifikasi'));
    await tester.pump();
    expect(finished, 1);
  });

  testWidgets('pilihan jangan tampilkan lagi dan tombol LEWATI bekerja', (
    WidgetTester tester,
  ) async {
    final List<bool> changes = [];
    int skipped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CaptureGuideScreen(
          onDontShowAgainChanged: changes.add,
          onSkip: () => skipped++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(changes, [true]);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

    await tester.tap(find.text('LEWATI'));
    await tester.pump();
    expect(skipped, 1);
  });
}
