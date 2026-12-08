/// A word-level timestamp returned by a transcription engine.
class TranscriptWord {
  const TranscriptWord({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.confidence,
  });

  final String text;
  final int startMs;
  final int endMs;
  final double? confidence;

  Map<String, Object?> toJson() => {
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        if (confidence != null) 'confidence': confidence,
      };

  factory TranscriptWord.fromJson(Map<String, dynamic> json) => TranscriptWord(
        text: json['text'] as String,
        startMs: (json['startMs'] as num).round(),
        endMs: (json['endMs'] as num).round(),
        confidence: (json['confidence'] as num?)?.toDouble(),
      );
}

/// A sentence or phrase with timing and optional word-level alignment.
class TranscriptSegment {
  const TranscriptSegment({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.words = const [],
  });

  final String text;
  final int startMs;
  final int endMs;
  final List<TranscriptWord> words;

  Map<String, Object?> toJson() => {
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        'words': words.map((word) => word.toJson()).toList(),
      };

  factory TranscriptSegment.fromJson(Map<String, dynamic> json) =>
      TranscriptSegment(
        text: json['text'] as String,
        startMs: (json['startMs'] as num).round(),
        endMs: (json['endMs'] as num).round(),
        words: (json['words'] as List? ?? const [])
            .whereType<Map>()
            .map((word) => TranscriptWord.fromJson(
                  Map<String, dynamic>.from(word),
                ))
            .toList(),
      );
}

/// Provider-neutral transcript document persisted in a project.
class TranscriptDocument {
  const TranscriptDocument({
    required this.provider,
    required this.createdAt,
    required this.segments,
    this.language,
    this.text,
  });

  final String provider;
  final DateTime createdAt;
  final List<TranscriptSegment> segments;
  final String? language;
  final String? text;

  Map<String, Object?> toJson() => {
        'version': 1,
        'provider': provider,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (language != null) 'language': language,
        if (text != null) 'text': text,
        'segments': segments.map((segment) => segment.toJson()).toList(),
      };

  factory TranscriptDocument.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) {
      throw const FormatException('Unsupported transcript document version.');
    }
    return TranscriptDocument(
      provider: json['provider'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      language: json['language'] as String?,
      text: json['text'] as String?,
      segments: (json['segments'] as List? ?? const [])
          .whereType<Map>()
          .map((segment) => TranscriptSegment.fromJson(
                Map<String, dynamic>.from(segment),
              ))
          .toList(),
    );
  }
}
