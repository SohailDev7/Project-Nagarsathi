import 'civic_report.dart';

/// A category and severity the photo classifier suggested (US-24).
///
/// The suggestion is only a starting point: the citizen can change the
/// category with one tap, and the wizard files whatever they finally chose.
/// The filed report keeps this record so the ward can see what the AI proposed
/// and whether the citizen agreed.
class AiSuggestion {
  const AiSuggestion({
    required this.categoryKey,
    required this.confidence,
    required this.severity,
    this.provider,
    this.description,
  });

  /// Catalog key the model picked (`pothole`, `waste`, …).
  final String categoryKey;

  /// 0..1, shown to the citizen as a percentage.
  final double confidence;

  /// Severity the model read from the photo.
  final ReportPriority severity;

  /// Which backend provider answered, kept for auditing.
  final String? provider;

  /// One or two sentences about what the photo shows, written to pre-fill the
  /// report's "What is wrong?" field. Null when the model wrote nothing usable,
  /// in which case the field is left to the citizen.
  final String? description;

  /// A suggestion below this is treated as no suggestion at all, which is the
  /// AC's "fallback to manual selection" path.
  static const minConfidence = 0.55;

  int get confidencePercent => (confidence * 100).round();

  bool get isConfident => confidence >= minConfidence;

  Map<String, Object?> toJson() => {
    'category': categoryKey,
    'confidence': confidence,
    'severity': severity.key,
    if (provider != null) 'provider': provider,
  };

  static AiSuggestion? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final category = raw['category'];
    if (category is! String || category.trim().isEmpty) return null;
    final confidence = raw['confidence'];
    if (confidence is! num) return null;
    return AiSuggestion(
      categoryKey: category.trim(),
      confidence: confidence.toDouble().clamp(0.0, 1.0).toDouble(),
      severity: ReportPriority.fromValue(raw['severity']),
      provider: raw['provider'] is String ? raw['provider'] as String : null,
      description: switch (raw['description']) {
        final String text when text.trim().isNotEmpty => text.trim(),
        _ => null,
      },
    );
  }
}
