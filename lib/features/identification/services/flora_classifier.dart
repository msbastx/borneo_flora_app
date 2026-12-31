import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pytorch_lite/pytorch_lite.dart';

import '../../../core/constants/app_assets.dart';
import '../identification_config.dart';
import '../models/flora_prediction.dart';
import 'portal_preprocessor.dart';

class ClassificationException implements Exception {
  const ClassificationException(this.message);
  final String message;

  @override
  String toString() => 'ClassificationException: $message';
}

class FloraClassifier {
  ClassificationModel? _model;
  List<String> _labels = const [];

  bool get isLoaded => _model != null;

  Future<void> load() async {
    if (isLoaded) return;
    _labels = await _loadLabels();
    _model = await PytorchLite.loadClassificationModel(
      AppAssets.floraModel,
      IdentificationConfig.inputSize,
      IdentificationConfig.inputSize,
      IdentificationConfig.classCount,
      labelPath: AppAssets.classNames,
    );
    debugPrint('Model berhasil dimuat');
  }

  Future<List<FloraPrediction>> classify(
      File image, {
        int topK = IdentificationConfig.topK,
      }) async {
    final ClassificationModel? model = _model;
    if (model == null) {
      throw const ClassificationException('Model belum dimuat');
    }

    final Uint8List original = await image.readAsBytes();
    // Same preprocessing as the portal (Pillow decode without EXIF rotation,
    // then BILINEAR resize to 224x224). pytorch_lite then applies ToTensor
    // and the ImageNet mean/std, which match the portal as well.
    final int size = IdentificationConfig.inputSize;
    final Uint8List modelInput;
    try {
      modelInput = await Isolate.run(
        () => PortalPreprocessor.preparePng(original, size: size),
      );
    } on FormatException {
      throw const ClassificationException('Gambar tidak dapat dibaca');
    }
    final List<dynamic>? raw = await model.getImagePredictionList(modelInput);
    if (raw == null || raw.isEmpty) {
      throw const ClassificationException('Model gagal memproses output');
    }

    final List<double> logits =
    raw.map((e) => double.parse(e.toString())).toList();

    final double rawMin = logits.reduce(min);
    final double rawMax = logits.reduce(max);
    final double rawSum = logits.fold(0.0, (sum, value) => sum + value);
    debugPrint(
      '[FloraClassifier] outputCount=${logits.length}, '
          'labelCount=${_labels.length}, rawMin=${rawMin.toStringAsFixed(5)}, '
          'rawMax=${rawMax.toStringAsFixed(5)}, '
          'rawSum=${rawSum.toStringAsFixed(5)}',
    );

    if (logits.length != _labels.length) {
      throw ClassificationException(
        'Jumlah output model (${logits.length}) tidak sama dengan '
            'jumlah label (${_labels.length}). Periksa model dan class_names.txt.',
      );
    }

    // The logit scale must match the portal. The `.ptl` asset already holds
    // the multiplier from the checkpoint config (0.2 for model v3.0) in its
    // graph, so `logitScale` stays 1.0 here. It is only a safeguard for an
    // asset exported without the scale wrapper.
    final List<double> scaledLogits = logits
        .map((value) => value * IdentificationConfig.logitScale)
        .toList();

    final List<double> probabilities = softmax(scaledLogits);
    final bool outOfDistribution = isOutOfDistribution(scaledLogits);
    if (outOfDistribution) {
      debugPrint(
        '[FloraClassifier] logit maksimum melewati batas '
        '${IdentificationConfig.maxInDistributionLogit}: citra di luar sebaran.',
      );
    }

    final List<FloraPrediction> predictions = List.generate(
      probabilities.length,
          (i) => FloraPrediction(
        index: i,
        label: _labels[i],
        probability: probabilities[i],
        logit: scaledLogits[i],
        outOfDistribution: outOfDistribution,
      ),
    );
    predictions.sort((a, b) => b.probability.compareTo(a.probability));

    debugPrint('[FloraClassifier] top-5: ' + predictions.take(5).map((p) =>
        '${p.index}:${p.label} p=${p.probability.toStringAsFixed(6)} logit=${p.logit.toStringAsFixed(6)}').join(' | '));
    return predictions.take(topK).toList();
  }

  /// Citra di luar sebaran data latih (misalnya warna polos atau pola
  /// sintetis) membuat aktivasi MobileNetV4 membesar sampai logit ribuan kali
  /// lipat dari foto nyata. Logit yang tidak terhingga juga dianggap di luar
  /// sebaran.
  @visibleForTesting
  static bool isOutOfDistribution(List<double> logits) {
    for (final double value in logits) {
      if (!value.isFinite ||
          value.abs() > IdentificationConfig.maxInDistributionLogit) {
        return true;
      }
    }
    return false;
  }

  @visibleForTesting
  static List<double> softmax(List<double> logits) {
    final double maxLogit = logits.reduce(max);
    final List<double> exps = logits.map((l) => exp(l - maxLogit)).toList();
    final double sum = exps.fold(0.0, (a, b) => a + b);
    return exps.map((e) => e / sum).toList();
  }

  Future<List<String>> _loadLabels() async {
    final String raw = await rootBundle.loadString(AppAssets.classNames);
    return raw
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
}
