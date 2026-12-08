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

  /// Sama dengan `best_threshold` di portal (`identifier/services.py`).
  static const double portalBestMatchThreshold = 0.7;

  /// Versi model yang tampil pada kartu keyakinan. Sesuaikan dengan
  /// versi model yang benar-benar dibundel.
  static const String modelVersion = 'v3.0';
}
