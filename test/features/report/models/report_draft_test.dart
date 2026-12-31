// Unit tests for ReportDraft and the approximate coordinate grid.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:kalimantanbio_mobile/features/report/models/report_decision.dart';
import 'package:kalimantanbio_mobile/features/report/models/report_draft.dart';
import 'package:kalimantanbio_mobile/features/report/report_config.dart';
import 'package:kalimantanbio_mobile/features/report/services/coordinate_approximator.dart';

void main() {
  group('CoordinateApproximator', () {
    test('membulatkan ke grid 0,01 derajat', () {
      final r = CoordinateApproximator.approximate(-1.1063, 116.8412);
      expect(r.latitude, -1.11);
      expect(r.longitude, 116.84);
    });

    test('pergeseran tetap di dalam radius yang dijanjikan', () {
      const double lat = -1.104999, lon = 116.835001;
      final r = CoordinateApproximator.approximate(lat, lon);
      // 1 derajat sekitar 111,32 km di khatulistiwa.
      final double dKm = 111.32 *
          math.sqrt(math.pow(r.latitude - lat, 2) + math.pow(r.longitude - lon, 2));
      expect(dKm, lessThan(ReportConfig.approximationRadiusKm));
    });
  });

  group('ReportDraft.create', () {
    final captured = DateTime.utc(2026, 10, 18, 1, 41);

    test('temuan endemik membulatkan koordinat bila diminta', () {
      final d = ReportDraft.create(
        type: ReportType.endemicFinding,
        imagePath: 'a.jpg',
        capturedAt: captured,
        decision: const ReportDecision(send: true, approximateLocation: true),
        speciesId: 1,
        latitude: -1.1023,
        longitude: 116.8412,
      );
      expect(d.coordinateMode, CoordinateMode.approximate);
      expect(d.latitude, -1.1);
      expect(d.longitude, 116.84);
      expect(d.toRow()['coordinate_mode'], 'approximate');
      expect(d.toRow()['report_type'], 'endemic_finding');
    });

    test('temuan endemik tanpa spesies ditolak', () {
      expect(
        () => ReportDraft.create(
          type: ReportType.endemicFinding,
          imagePath: 'a.jpg',
          capturedAt: captured,
          decision: const ReportDecision(send: true),
          latitude: -1.1,
          longitude: 116.8,
        ),
        throwsArgumentError,
      );
    });

    test('izin pelatihan hanya berlaku untuk citra tidak dikenali', () {
      final endemic = ReportDraft.create(
        type: ReportType.endemicFinding,
        imagePath: 'a.jpg',
        capturedAt: captured,
        decision: const ReportDecision(send: true, allowTraining: true),
        speciesId: 1,
        latitude: -1.1,
        longitude: 116.8,
      );
      final unknown = ReportDraft.create(
        type: ReportType.unrecognized,
        imagePath: 'b.jpg',
        capturedAt: captured,
        decision: const ReportDecision(send: true, allowTraining: true),
      );
      expect(endemic.toRow()['allow_training'], 0);
      expect(unknown.toRow()['allow_training'], 1);
    });
  });
}
