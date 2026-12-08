import '../subtitles/transcript.dart';

/// Contract implemented by cloud or on-device speech recognition providers.
///
/// Implementations must return timestamps relative to the beginning of the
/// supplied audio file. The caller owns persistence of the returned document.
abstract interface class TranscriptionProvider {
  String get id;

  String get displayName;

  Future<TranscriptDocument> transcribe({
    required String audioFilePath,
    String? language,
  });
}
