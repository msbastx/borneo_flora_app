// Driver untuk `flutter drive`: menyimpan tabel hasil pengujian blackbox
// aplikasi ke folder blackbox_results/ di komputer.
//
//   flutter drive --driver=test_driver/integration_test.dart \
//       --target=integration_test/blackbox_test.dart

import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (Map<String, dynamic>? data) async {
    final List<dynamic> rows =
        (data?['blackbox'] as List<dynamic>?) ?? const [];
    if (rows.isEmpty) return;
    final Map<String, dynamic> summary =
        (data?['summary'] as Map<String, dynamic>?) ?? const {};

    final DateTime now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final String stamp =
        '${now.year}${two(now.month)}${two(now.day)}${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final Directory dir = Directory('blackbox_results')
      ..createSync(recursive: true);

    const List<String> header = [
      'Kode',
      'Use case',
      'Skenario',
      'Data uji',
      'Hasil yang diharapkan',
      'Hasil pengujian',
      'Status',
    ];
    List<String> cells(Map<dynamic, dynamic> r) => [
      '${r['code']}',
      '${r['use_case']}',
      '${r['scenario']}',
      '${r['test_data']}',
      '${r['expected']}',
      '${r['actual']}',
      '${r['status']}',
    ];

    final StringBuffer md = StringBuffer()
      ..writeln('# Hasil Pengujian Blackbox Aplikasi FlorNeo')
      ..writeln()
      ..writeln(
        '- Waktu: ${two(now.day)}/${two(now.month)}/${now.year} '
        '${two(now.hour)}:${two(now.minute)}',
      )
      ..writeln(
        '- Ringkasan: ${summary['passed']} berhasil, ${summary['failed']} gagal, '
        '${summary['skipped']} dilewati',
      )
      ..writeln()
      ..writeln('| ${header.join(' | ')} |')
      ..writeln('|${List<String>.filled(header.length, '---').join('|')}|');
    for (final dynamic row in rows) {
      final List<String> values = cells(row as Map<dynamic, dynamic>)
          .map((c) => c.replaceAll('|', r'\|'))
          .toList();
      md.writeln('| ${values.join(' | ')} |');
    }
    md
      ..writeln()
      ..writeln(
        'Laporan uji dihapus di server dengan '
        '`python manage.py hapus_laporan_uji --apply`.',
      );

    String csvCell(String value) => '"${value.replaceAll('"', '""')}"';
    final StringBuffer csv = StringBuffer('\uFEFF')
      ..writeln(header.map(csvCell).join(','));
    for (final dynamic row in rows) {
      csv.writeln(cells(row as Map<dynamic, dynamic>).map(csvCell).join(','));
    }

    final File mdFile = File('${dir.path}/blackbox_app_$stamp.md')
      ..writeAsStringSync(md.toString());
    final File csvFile = File('${dir.path}/blackbox_app_$stamp.csv')
      ..writeAsStringSync(csv.toString());
    stdout.writeln('Hasil blackbox aplikasi: ${mdFile.path}');
    stdout.writeln('                         ${csvFile.path}');
  },
);
