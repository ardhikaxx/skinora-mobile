import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'skin_svm_classifier.dart';

/// Deskripsi rentang suhu atau kelembapan untuk fitur kategori RBF-SVM.
class SkinEnvironmentRange {
  /// Label kategori bahasa Indonesia (`Dingin`/`Normal`/`Panas` atau `Rendah`/`Normal`/`Tinggi`).
  final String label;

  /// Tag level sesuai standar dataset (`Low`, `Medium`, `High`).
  final String levelTag;

  /// Teks rentang tampilan UI, misalnya `10–17°C` atau `0–39%`.
  final String rangeText;

  /// Keterangan singkat kondisi udara.
  final String description;

  /// Nilai numerik ternormalisasi untuk fitur SVM: `0.0` (Low), `0.5` (Medium), `1.0` (High).
  final double encodedLevel;

  /// Nilai numerik representatif ketika pengguna memilih rentang tanpa angka pasti.
  final double representativeValue;

  /// Teks isian standar ketika pengguna memilih kartu rentang di kuesioner.
  final String sampleInput;

  const SkinEnvironmentRange({
    required this.label,
    required this.levelTag,
    required this.rangeText,
    required this.description,
    required this.encodedLevel,
    required this.representativeValue,
    required this.sampleInput,
  });

  String get displayLabel => '$label ($levelTag)';
}

/// Hasil lengkap analisis Skin Check berbasis model RBF Kernel SVM.
class SkinCheckSvmPrediction {
  /// Label tipe kulit dalam bahasa Indonesia:
  /// `'Kering'`, `'Normal'`, `'Berminyak'`, atau `'Kombinasi'`.
  final String skinType;

  /// Label asli kelas dataset: `'Dry'`, `'Normal'`, `'Oily'`, `'Combination'`.
  final String rawDatasetLabel;

  /// Tingkat sensitivitas dalam bahasa Indonesia:
  /// `'Non-Sensitif'`, `'Sensitif'`, atau `'Sangat Sensitif'`.
  final String sensitivity;

  /// Risiko jerawat: `'Rentan'` atau `'Tidak Rentan'`.
  final String acneRisk;

  /// Estimasi probabilitas kelas terpilih (0.0 .. 1.0).
  final double confidence;

  /// Distribusi probabilitas untuk seluruh kelas (key bahasa Indonesia).
  final Map<String, double> probabilities;

  /// Skor margin mentah dari hyperplane RBF SVM per kelas (key kelas dataset).
  final Map<String, double> decisionScores;

  /// Kategori rentang kelembapan udara yang terdeteksi untuk SVM.
  final SkinEnvironmentRange humidityRange;

  /// Kategori rentang suhu cuaca yang terdeteksi untuk SVM.
  final SkinEnvironmentRange temperatureRange;

  const SkinCheckSvmPrediction({
    required this.skinType,
    required this.rawDatasetLabel,
    required this.sensitivity,
    required this.acneRisk,
    required this.confidence,
    required this.probabilities,
    required this.decisionScores,
    required this.humidityRange,
    required this.temperatureRange,
  });
}

/// Layanan klasifikasi jenis kulit berbasis Support Vector Machine (RBF Kernel)
/// yang dilatih langsung dari dataset `assets/dataset/skin-type.csv`.
class SkinSvmService {
  SkinSvmService._();

  static const String datasetAssetPath = 'assets/dataset/skin-type.csv';

  /// Rentang suhu udara untuk SVM:
  /// - 10–17°C: Dingin (Low)
  /// - 18–26°C: Normal (Medium)
  /// - 27–40°C: Panas (High)
  static const List<SkinEnvironmentRange> temperatureRanges = [
    SkinEnvironmentRange(
      label: 'Dingin',
      levelTag: 'Low',
      rangeText: '10–17°C',
      description: 'Suhu udara relatif rendah',
      encodedLevel: 0.0,
      representativeValue: 14.0,
      sampleInput: '14°C',
    ),
    SkinEnvironmentRange(
      label: 'Normal',
      levelTag: 'Medium',
      rangeText: '18–26°C',
      description: 'Suhu udara sedang',
      encodedLevel: 0.5,
      representativeValue: 22.0,
      sampleInput: '22°C',
    ),
    SkinEnvironmentRange(
      label: 'Panas',
      levelTag: 'High',
      rangeText: '27–40°C',
      description: 'Suhu udara relatif tinggi',
      encodedLevel: 1.0,
      representativeValue: 28.0,
      sampleInput: '28°C',
    ),
  ];

  /// Rentang kelembapan udara untuk SVM:
  /// - 0–39%: Rendah (Low)
  /// - 40–60%: Normal (Medium)
  /// - 61–100%: Tinggi (High)
  static const List<SkinEnvironmentRange> humidityRanges = [
    SkinEnvironmentRange(
      label: 'Rendah',
      levelTag: 'Low',
      rangeText: '0–39%',
      description: 'Udara cenderung kering',
      encodedLevel: 0.0,
      representativeValue: 30.0,
      sampleInput: '30%',
    ),
    SkinEnvironmentRange(
      label: 'Normal',
      levelTag: 'Medium',
      rangeText: '40–60%',
      description: 'Kelembapan sedang',
      encodedLevel: 0.5,
      representativeValue: 50.0,
      sampleInput: '50%',
    ),
    SkinEnvironmentRange(
      label: 'Tinggi',
      levelTag: 'High',
      rangeText: '61–100%',
      description: 'Udara cenderung lembap',
      encodedLevel: 1.0,
      representativeValue: 72.0,
      sampleInput: '72%',
    ),
  ];

  /// Batas domain pengamatan dataset untuk mencegah degradasi jarak RBF
  /// pada suhu atau kelembapan ekstrem di luar rentang training.
  static const double _datasetMinHumidity = 20.0;
  static const double _datasetMaxHumidity = 80.0;
  static const double _datasetMinTemperature = 10.0;
  static const double _datasetMaxTemperature = 34.9;

  /// Bobot fitur 9D:
  /// - Age & Gender: 0.1
  /// - 5 fitur utama (Hydration, Oil, Sensitivity, Humidity, Temperature): 1.0
  /// - 2 fitur rentang kategori (Humidity_Range, Temperature_Range): 0.5
  static const List<double> featureWeights = [
    0.1, // Age
    0.1, // Gender
    1.0, // Hydration_Level
    1.0, // Oil_Level
    1.0, // Sensitivity
    1.0, // Humidity
    1.0, // Temperature
    0.5, // Humidity_Range (0.0=Rendah, 0.5=Normal, 1.0=Tinggi)
    0.5, // Temperature_Range (0.0=Dingin, 0.5=Normal, 1.0=Panas)
  ];

  static Future<MultiClassRbfSvm>? _modelFuture;
  static MultiClassRbfSvm? _cachedModel;

  /// Memastikan model SVM sudah terlatih dan tersimpan di cache memori.
  static Future<MultiClassRbfSvm> ensureModel() {
    if (_cachedModel != null && _cachedModel!.isFitted) {
      return Future.value(_cachedModel!);
    }
    return _modelFuture ??= _loadAndTrain();
  }

  /// Reset cache model (untuk pengujian unit).
  @visibleForTesting
  static void resetCache() {
    _cachedModel = null;
    _modelFuture = null;
  }

  /// Melatih model dari string CSV (berguna juga untuk unit test tanpa rootBundle).
  @visibleForTesting
  static MultiClassRbfSvm trainFromCsvString(String csvContent) {
    final parsed = parseDatasetCsv(csvContent);
    final model = MultiClassRbfSvm(
      c: 300.0,
      gamma: 6.0,
      featureWeights: featureWeights,
      seed: 42,
    );
    model.fit(parsed.features, parsed.labels);
    return model;
  }

  static Future<MultiClassRbfSvm> _loadAndTrain() async {
    try {
      final csvContent = await _loadCsvContent();
      final model = trainFromCsvString(csvContent);
      _cachedModel = model;
      return model;
    } catch (e) {
      _modelFuture = null;
      rethrow;
    }
  }

  static Future<String> _loadCsvContent() async {
    if (!kIsWeb) {
      final file = File(datasetAssetPath);
      if (file.existsSync()) {
        return file.readAsStringSync();
      }
    }
    return rootBundle.loadString(datasetAssetPath);
  }

  /// Mem-parsing dataset `skin-type.csv` menjadi vektor fitur 7D dan label kelas.
  static ({List<Float64List> features, List<String> labels}) parseDatasetCsv(
    String csvContent,
  ) {
    final lines = csvContent.split(RegExp(r'\r?\n'));
    final features = <Float64List>[];
    final labels = <String>[];

    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final cols = line.split(',');
      if (cols.length < 8) continue;

      final age = double.tryParse(cols[0].trim());
      final gender = encodeGender(cols[1]);
      final hydration = encodeHydrationLevel(cols[2]);
      final oil = encodeOilLevel(cols[3]);
      final sensitivity = encodeSensitivityLevel(cols[4]);
      final humidity = double.tryParse(cols[5].trim());
      final temperature = double.tryParse(cols[6].trim());
      final label = cols[7].trim();

      if (age == null || humidity == null || temperature == null || label.isEmpty) {
        continue;
      }

      features.add(
        Float64List.fromList([
          age,
          gender,
          hydration,
          oil,
          sensitivity,
          humidity,
          temperature,
          classifyHumidityByValue(humidity).encodedLevel,
          classifyTemperatureByValue(temperature).encodedLevel,
        ]),
      );
      labels.add(label);
    }

    if (features.isEmpty) {
      throw StateError('Dataset CSV kosong atau format tidak valid.');
    }

    return (features: features, labels: labels);
  }

  /// Prediksi tipe kulit, sensitivitas, dan risiko jerawat dari input kuesioner.
  static Future<SkinCheckSvmPrediction> predict({
    required String age,
    required String gender,
    required String conditionAfterWash,
    required String oilCondition,
    required String sensitivity,
    required String humidity,
    required String temperature,
  }) async {
    final model = await ensureModel();
    return predictWithModel(
      model: model,
      age: age,
      gender: gender,
      conditionAfterWash: conditionAfterWash,
      oilCondition: oilCondition,
      sensitivity: sensitivity,
      humidity: humidity,
      temperature: temperature,
    );
  }

  /// Prediksi sinkron menggunakan instance model yang sudah dilatih.
  static SkinCheckSvmPrediction predictWithModel({
    required MultiClassRbfSvm model,
    required String age,
    required String gender,
    required String conditionAfterWash,
    required String oilCondition,
    required String sensitivity,
    required String humidity,
    required String temperature,
  }) {
    final ageVal = parseNumericInput(age, fallback: 25.0, minVal: 1.0, maxVal: 100.0);
    final genderVal = encodeGender(gender);
    final hydrationVal = encodeHydrationLevel(conditionAfterWash);
    final oilVal = encodeOilLevel(oilCondition);
    final sensitivityVal = encodeSensitivityLevel(sensitivity);

    final resolvedHum = resolveHumidity(humidity);
    final resolvedTemp = resolveTemperature(temperature);
    final humidityVal = resolvedHum.numericValue
        .clamp(_datasetMinHumidity, _datasetMaxHumidity)
        .toDouble();
    final tempVal = resolvedTemp.numericValue
        .clamp(_datasetMinTemperature, _datasetMaxTemperature)
        .toDouble();

    final vector = Float64List.fromList([
      ageVal,
      genderVal,
      hydrationVal,
      oilVal,
      sensitivityVal,
      humidityVal,
      tempVal,
      resolvedHum.range.encodedLevel,
      resolvedTemp.range.encodedLevel,
    ]);

    final result = model.predict(vector);
    final skinTypeId = mapDatasetLabelToIndonesian(result.label);
    final sensitivityLabel = deriveSensitivityLabel(sensitivityVal);
    final acneRiskLabel = deriveAcneRisk(
      skinType: skinTypeId,
      oilLevel: oilVal,
      hydrationLevel: hydrationVal,
      sensitivityLevel: sensitivityVal,
    );

    final localizedProbs = <String, double>{
      for (final e in result.probabilities.entries)
        mapDatasetLabelToIndonesian(e.key): e.value,
    };

    return SkinCheckSvmPrediction(
      skinType: skinTypeId,
      rawDatasetLabel: result.label,
      sensitivity: sensitivityLabel,
      acneRisk: acneRiskLabel,
      confidence: result.confidence,
      probabilities: localizedProbs,
      decisionScores: result.decisionScores,
      humidityRange: resolvedHum.range,
      temperatureRange: resolvedTemp.range,
    );
  }

  /// Klasifikasi suhu numerik ke rentang Dingin (10–17°C), Normal (18–26°C), Panas (27–40°C).
  static SkinEnvironmentRange classifyTemperatureByValue(double temperature) {
    if (temperature < 18.0) return temperatureRanges[0];
    if (temperature < 27.0) return temperatureRanges[1];
    return temperatureRanges[2];
  }

  /// Klasifikasi kelembapan numerik ke rentang Rendah (0–39%), Normal (40–60%), Tinggi (61–100%).
  static SkinEnvironmentRange classifyHumidityByValue(double humidity) {
    if (humidity < 40.0) return humidityRanges[0];
    if (humidity < 61.0) return humidityRanges[1];
    return humidityRanges[2];
  }

  static const _tempKeywords = [
    ['dingin', 'low', '10-17', '10–17'],
    ['normal', 'sedang', 'medium', '18-26', '18–26'],
    ['panas', 'high', 'tinggi', '27-40', '27–40'],
  ];

  static const _humKeywords = [
    ['rendah', 'kering', 'low', '0-39', '0–39'],
    ['normal', 'sedang', 'medium', '40-60', '40–60'],
    ['tinggi', 'lembap', 'high', '61-100', '61–100'],
  ];

  /// Menguraikan input suhu (angka maupun label/rentang) menjadi kategori & nilai numerik.
  static ({SkinEnvironmentRange range, double numericValue}) resolveTemperature(
    String raw,
  ) =>
      _resolveEnvironmentInput(
        raw,
        ranges: temperatureRanges,
        byValue: classifyTemperatureByValue,
        minVal: -10.0,
        maxVal: 60.0,
        rangeKeywords: _tempKeywords,
      );

  /// Menguraikan input kelembapan (angka maupun label/rentang) menjadi kategori & nilai numerik.
  static ({SkinEnvironmentRange range, double numericValue}) resolveHumidity(
    String raw,
  ) =>
      _resolveEnvironmentInput(
        raw,
        ranges: humidityRanges,
        byValue: classifyHumidityByValue,
        minVal: 0.0,
        maxVal: 100.0,
        rangeKeywords: _humKeywords,
      );

  /// Mendeteksi kategori rentang dari teks input UI jika valid; null bila kosong atau tidak dikenali.
  static SkinEnvironmentRange? detectTemperatureRange(String raw) =>
      _tryResolveEnvironmentInput(
        raw,
        ranges: temperatureRanges,
        byValue: classifyTemperatureByValue,
        minVal: -10.0,
        maxVal: 60.0,
        rangeKeywords: _tempKeywords,
      )?.range;

  static SkinEnvironmentRange? detectHumidityRange(String raw) =>
      _tryResolveEnvironmentInput(
        raw,
        ranges: humidityRanges,
        byValue: classifyHumidityByValue,
        minVal: 0.0,
        maxVal: 100.0,
        rangeKeywords: _humKeywords,
      )?.range;

  static ({SkinEnvironmentRange range, double numericValue})
      _resolveEnvironmentInput(
    String raw, {
    required List<SkinEnvironmentRange> ranges,
    required SkinEnvironmentRange Function(double) byValue,
    required double minVal,
    required double maxVal,
    required List<List<String>> rangeKeywords,
  }) =>
      _tryResolveEnvironmentInput(
        raw,
        ranges: ranges,
        byValue: byValue,
        minVal: minVal,
        maxVal: maxVal,
        rangeKeywords: rangeKeywords,
      ) ??
      (range: ranges[1], numericValue: ranges[1].representativeValue);

  static ({SkinEnvironmentRange range, double numericValue})?
      _tryResolveEnvironmentInput(
    String raw, {
    required List<SkinEnvironmentRange> ranges,
    required SkinEnvironmentRange Function(double) byValue,
    required double minVal,
    required double maxVal,
    required List<List<String>> rangeKeywords,
  }) {
    final normalized = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (normalized.isEmpty) return null;
    for (int i = 0; i < ranges.length; i++) {
      for (final kw in rangeKeywords[i]) {
        if (normalized.contains(kw)) {
          return (range: ranges[i], numericValue: ranges[i].representativeValue);
        }
      }
    }

    final parsed = _tryParseNumber(raw, minVal: minVal, maxVal: maxVal);
    if (parsed != null) {
      return (range: byValue(parsed), numericValue: parsed);
    }

    return null;
  }

  static double? _tryParseNumber(
    String raw, {
    required double minVal,
    required double maxVal,
  }) {
    final normalized = raw.replaceAll(',', '.');
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(normalized);
    if (match == null) return null;
    final parsed = double.tryParse(match.group(0)!);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
    if (parsed < minVal) return minVal;
    if (parsed > maxVal) return maxVal;
    return parsed;
  }

  /// Encode gender dari input UI Indonesia maupun dataset (`Female` = 1.0, `Male` = 0.0).
  static double encodeGender(String raw) {
    final g = raw.trim().toLowerCase();
    if (g == 'female' ||
        g == 'perempuan' ||
        g == 'wanita' ||
        g == 'p' ||
        g == 'f') {
      return 1.0;
    }
    return 0.0;
  }

  /// Encode Q1 (`Hydration_Level`): Low = 0.0, Medium = 0.5, High = 1.0.
  static double encodeHydrationLevel(String raw) {
    final v = raw.trim().toLowerCase();
    if (v == 'low' ||
        v.contains('sangat kering') ||
        v.contains('kencang') ||
        (v.contains('kering') && !v.contains('lembap'))) {
      return 0.0;
    }
    if (v == 'high' || v.contains('sangat lembap') || v.contains('kenyal')) {
      return 1.0;
    }
    return 0.5;
  }

  /// Encode Q2 (`Oil_Level`): Low = 0.0, Medium = 0.5, High = 1.0.
  static double encodeOilLevel(String raw) {
    final v = raw.trim().toLowerCase();
    if (v == 'low' ||
        v.contains('kering') ||
        v.contains('tidak berminyak')) {
      return 0.0;
    }
    if (v == 'high' ||
        v.contains('mengkilap') ||
        v.contains('banyak minyak')) {
      return 1.0;
    }
    return 0.5;
  }

  /// Encode Q3 (`Sensitivity`): Low = 0.0, Medium = 0.5, High = 1.0.
  static double encodeSensitivityLevel(String raw) {
    final v = raw.trim().toLowerCase();
    if (v == 'low' || v.contains('jarang')) {
      return 0.0;
    }
    if (v == 'high' || v.contains('sering')) {
      return 1.0;
    }
    return 0.5;
  }

  static double parseNumericInput(
    String raw, {
    required double fallback,
    required double minVal,
    required double maxVal,
  }) =>
      _tryParseNumber(raw, minVal: minVal, maxVal: maxVal) ?? fallback;

  static String mapDatasetLabelToIndonesian(String label) {
    switch (label.trim().toLowerCase()) {
      case 'dry':
        return 'Kering';
      case 'normal':
        return 'Normal';
      case 'oily':
        return 'Berminyak';
      case 'combination':
        return 'Kombinasi';
      default:
        return label;
    }
  }

  static String deriveSensitivityLabel(double sensitivityLevel) {
    if (sensitivityLevel >= 0.9) return 'Sangat Sensitif';
    if (sensitivityLevel >= 0.4) return 'Sensitif';
    return 'Non-Sensitif';
  }

  static String deriveAcneRisk({
    required String skinType,
    required double oilLevel,
    required double hydrationLevel,
    required double sensitivityLevel,
  }) {
    var riskScore = 0;
    if (skinType == 'Berminyak') riskScore += 2;
    if (skinType == 'Kombinasi') riskScore += 1;
    if (oilLevel >= 0.9) riskScore += 2;
    if (oilLevel >= 0.4 && oilLevel < 0.9) riskScore += 1;
    if (hydrationLevel <= 0.1 && oilLevel >= 0.4) riskScore += 1;
    if (sensitivityLevel >= 0.9) riskScore += 1;
    return riskScore >= 3 ? 'Rentan' : 'Tidak Rentan';
  }
}
