// Unit tests for SpeciesApiRepository, the client of GET species/lookup/.
// A fake Dio adapter returns prepared JSON, so no real server is needed.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/data/models/flora_item.dart';
import 'package:kalimantanbio_mobile/data/species_api_repository.dart';

/// Answers every request with [handler] and records the requests it saw.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Map<String, dynamic> _species({
  int aiKey = 12,
  bool verified = true,
  String kingdom = 'Plantae',
  String type = 'Endemic',
  String p106 = 'Bebas',
}) => {
  'id': 40,
  'ai_key': aiKey,
  'scientific_name': 'Durio dulcis Becc.',
  'common_name': 'Durian merah',
  'is_verified': verified,
  'taxonomy': {'kingdom': kingdom, 'family': 'Malvaceae'},
  'description': 'Paragraf satu.\n\nParagraf dua.',
  'type': type,
  'type_label': type == 'Endemic' ? 'Endemik' : 'Asli',
  'iucn': 'VU',
  'iucn_label': 'Rentan',
  // Server choices for P.106 status are Unknown, Bebas and Dilindungi.
  'p106': p106,
};

({SpeciesApiRepository repo, _FakeAdapter adapter}) _repo(
  ResponseBody Function(RequestOptions options) handler,
) {
  final _FakeAdapter adapter = _FakeAdapter(handler);
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://contoh.test/api/v1/'))
    ..httpClientAdapter = adapter;
  return (repo: SpeciesApiRepository(dio: dio), adapter: adapter);
}

void main() {
  group('SpeciesApiRepository.findByAiKey', () {
    test('memanggil endpoint species/lookup/ dengan parameter ai_key', () async {
      final r = _repo((_) => _json(_species()));
      await r.repo.findByAiKey(12);
      expect(r.adapter.requests.single.path, 'species/lookup/');
      expect(r.adapter.requests.single.queryParameters, {'ai_key': 12});
    });

    test('spesies Plantae terverifikasi dibaca lengkap', () async {
      final r = _repo((_) => _json(_species()));
      final FloraItem item = await r.repo.findByAiKey(12);
      expect(item.isVerified, isTrue);
      expect(item.commonName, 'Durian merah');
      expect(item.family, 'Malvaceae');
      expect(item.isEndemic, isTrue);
      expect(item.endemicStatusKnown, isTrue);
      expect(item.iucnCode, 'VU');
      expect(item.isProtected, isFalse);
      expect(item.description, ['Paragraf satu.', 'Paragraf dua.']);
    });

    test('status P.106 Dilindungi ditandai sebagai spesies dilindungi', () async {
      final r = _repo((_) => _json(_species(p106: 'Dilindungi')));
      final FloraItem item = await r.repo.findByAiKey(12);
      expect(item.isProtected, isTrue);
    });

    test('kingdom selain Plantae tidak pernah dianggap terverifikasi', () async {
      final r = _repo((_) => _json(_species(kingdom: 'Animalia')));
      final FloraItem item = await r.repo.findByAiKey(12);
      expect(item.isVerified, isFalse);
      expect(item.isEndemic, isFalse);
      expect(item.commonName, item.scientificName);
    });

    test('spesies yang belum diverifikasi tidak menampilkan status endemik', () async {
      final r = _repo((_) => _json(_species(verified: false)));
      final FloraItem item = await r.repo.findByAiKey(12);
      expect(item.isVerified, isFalse);
      expect(item.endemicStatusKnown, isFalse);
      expect(item.iucnCode, 'NE');
    });

    test('ai_key respons yang berbeda ditolak', () async {
      final r = _repo((_) => _json(_species(aiKey: 13)));
      expect(r.repo.findByAiKey(12), throwsA(isA<FormatException>()));
    });

    test('ai_key negatif ditolak sebelum memanggil server', () async {
      final r = _repo((_) => _json(_species()));
      expect(r.repo.findByAiKey(-1), throwsA(isA<ArgumentError>()));
      expect(r.adapter.requests, isEmpty);
    });

    test('respons 404 diteruskan sebagai galat agar aplikasi memakai data lokal', () async {
      final r = _repo((_) => _json({'detail': 'Tidak ditemukan.'}, status: 404));
      expect(r.repo.findByAiKey(12), throwsA(isA<DioException>()));
    });

    test('hasil disimpan di cache sehingga server hanya dipanggil sekali', () async {
      final r = _repo((_) => _json(_species()));
      final List<FloraItem> items = await Future.wait([
        r.repo.findByAiKey(12),
        r.repo.findByAiKey(12),
      ]);
      await r.repo.findByAiKey(12);
      expect(items[0].scientificName, items[1].scientificName);
      expect(r.adapter.requests.length, 1);
    });
  });
}
