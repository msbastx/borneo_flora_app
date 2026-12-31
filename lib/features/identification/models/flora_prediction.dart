import '../../../core/utils/format.dart';
import '../identification_config.dart';

/// Satu hasil prediksi untuk satu kelas flora.
class FloraPrediction {
  const FloraPrediction({
    required this.index,
    required this.label,
    required this.probability,
    required this.logit,
    this.outOfDistribution = false,
  });

  final int index;
  final String label;

  /// Probabilitas hasil softmax, rentang 0.0 sampai 1.0.
  final double probability;

  /// Skor mentah dari model sebelum softmax.
  final double logit;

  /// True bila logit terbesar pada inferensi ini melewati
  /// [IdentificationConfig.maxInDistributionLogit]. Citra seperti itu berada
  /// di luar sebaran data latih, sehingga probabilitas softmax (sering 100%)
  /// tidak bermakna dan hasil tidak boleh diterima.
  final bool outOfDistribution;

  /// Skor lolos ambang kandidat dan berasal dari citra dalam sebaran data.
  bool get passesThreshold =>
      !outOfDistribution &&
      probability >= IdentificationConfig.confidenceThreshold;

  double get percent => probability * 100;

  /// Angka saja dengan koma desimal, contoh "82,3".
  String get percentNumber => formatDecimal(percent);

  /// Contoh "82,3%".
  String get percentLabel => '$percentNumber%';
}
