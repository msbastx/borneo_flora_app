// Widget tests for the reporter profile form shown after the guide.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kalimantanbio_mobile/core/storage/app_prefs.dart';
import 'package:kalimantanbio_mobile/features/profile/reporter_profile.dart';
import 'package:kalimantanbio_mobile/features/profile/reporter_profile_dialog.dart';

Future<void> _openDialog(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showReporterProfileDialog(context, firstTime: true),
            child: const Text('buka'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('buka'));
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Simpan'));
  await tester.tap(find.text('Simpan'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('nama kosong dan email salah ditolak', (WidgetTester tester) async {
    await _openDialog(tester);
    expect(find.text('Kenalan dulu, yuk'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email (opsional)'),
      'bukan-email',
    );
    await _tapSave(tester);
    expect(find.text('Nama wajib diisi.'), findsOneWidget);
    expect(find.text('Format email tidak valid.'), findsOneWidget);
    expect(find.text('Kenalan dulu, yuk'), findsOneWidget);
  });

  testWidgets('profil valid tersimpan dan dialog tertutup', (
    WidgetTester tester,
  ) async {
    await _openDialog(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nama'),
      'Muhammad Shadam Bastian',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email (opsional)'),
      'shadam@contoh.id',
    );
    await _tapSave(tester);

    expect(find.text('Kenalan dulu, yuk'), findsNothing);
    final ReporterProfile saved = await AppPrefs.reporterProfile();
    expect(saved.name, 'Muhammad Shadam Bastian');
    expect(saved.email, 'shadam@contoh.id');
  });

  testWidgets('Lewati menutup dialog tanpa menyimpan profil', (
    WidgetTester tester,
  ) async {
    await _openDialog(tester);
    await tester.tap(find.text('Lewati'));
    await tester.pumpAndSettle();

    expect(find.text('Kenalan dulu, yuk'), findsNothing);
    expect((await AppPrefs.reporterProfile()).isEmpty, isTrue);
    expect(await AppPrefs.hasAskedProfile(), isTrue);
  });
}
