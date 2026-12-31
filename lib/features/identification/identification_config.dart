/// Konfigurasi model klasifikasi flora.
abstract final class IdentificationConfig {
  /// Ukuran input model (piksel, lebar dan tinggi).
  static const int inputSize = 224;

  /// Jumlah kelas yang dikenali model.
  static const int classCount = 75;

  /// Jumlah kandidat teratas yang ditampilkan.
  static const int topK = 4;

  /// Ambang kandidat. Sejak revisi pembimbing, aplikasi memakai SATU ambang
  /// yang sama dengan portal: nilainya selalu mengikuti [acceptanceThreshold].
  /// Di bawah ambang ini layar "Tidak dapat diidentifikasi" tampil, dan
  /// laporan berbasis spesies (temuan endemik, foto dataset) tidak tersedia.
  static final double confidenceThreshold = acceptanceThreshold;

  /// Probabilitas minimum untuk label "Keyakinan tinggi" di kartu UI.
  static const double highConfidenceThreshold = 0.75;

  /// Pengali logit yang sama dengan `FixedLogitScaleModel` pada portal Django
  /// (`apps/identifier/services.py`). Model MobileNetV4 memakai skala 0.2.
  ///
  /// Aset `.ptl` hasil ekspor sudah memuat pengali ini di dalam graph, jadi
  /// nilainya 1.0. Nilai ini hanya jadi pengaman bila aset dimuat tanpa
  /// wrapper: logit mentah membuat softmax terlalu tajam sehingga gambar
  /// non-flora ikut lolos ambang penerimaan.
  static const double logitScale = 1.0;

  /// Ambang penerimaan hasil, sama dengan `best_threshold` di portal
  /// (`identifier/services.py`, model MobileNetV4). Di bawah ambang ini hasil
  /// dianggap "tidak dapat diidentifikasi". Ambang ini hanya berlaku untuk
  /// model MobileNetV4 di `assets/model_flora.ptl`.
  static const String _acceptanceThresholdText = String.fromEnvironment(
    'FLORA_ACCEPTANCE_THRESHOLD',
    defaultValue: '0.7',
  );
  static final double acceptanceThreshold =
      double.tryParse(_acceptanceThresholdText) ?? 0.7;

  /// Batas logit terbesar (setelah skala 0.2 di dalam graph) untuk citra yang
  /// masih berada dalam sebaran data latih. Pada eksperimen 29 Desember 2026,
  /// 19 foto nyata menghasilkan logit maksimum paling besar 8,82, sedangkan
  /// lima citra sintetis (warna polos, gradasi, lingkaran, papan catur, garis)
  /// menghasilkan 1,35e4 sampai 2,74e7 dan skor softmax 100%. Nilai 50 berada
  /// jauh di antara kedua kelompok. Di atas batas ini hasil diperlakukan
  /// sebagai "tidak dapat diidentifikasi", berapa pun skornya.
  static const String _maxLogitText = String.fromEnvironment(
    'FLORA_MAX_LOGIT',
    defaultValue: '50',
  );
  static final double maxInDistributionLogit =
      double.tryParse(_maxLogitText) ?? 50;

  /// Sama dengan `best_threshold` di portal (`identifier/services.py`).
  static const double portalBestMatchThreshold = 0.7;

  /// Versi model yang tampil pada kartu keyakinan. Sesuaikan dengan
  /// versi model yang benar-benar dibundel.
  static const String modelVersion = 'v3.0';
}
