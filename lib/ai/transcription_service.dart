import 'dart:io';

import 'package:whisper_ggml/whisper_ggml.dart';

import '../subtitles/transcript.dart';
import 'transcription_provider.dart';

/// Fully on-device Whisper.cpp transcription. Audio is never uploaded.
class LocalWhisperTranscriptionProvider implements TranscriptionProvider {
  static final WhisperController _controller = WhisperController();

  @override
  String get id => 'whisper_cpp_local';

  @override
  String get displayName => 'Whisper.cpp (on-device)';

  static WhisperModel modelFromId(String id) {
    switch (id) {
      case 'tiny':
        return WhisperModel.tiny;
      case 'small':
        return WhisperModel.small;
      case 'base':
      default:
        return WhisperModel.base;
    }
  }

  Future<bool> isModelDownloaded(String modelId) async {
    final path = await _controller.getPath(modelFromId(modelId));
    return File(path).exists();
  }

  Future<String> downloadModel(String modelId) async {
    final model = modelFromId(modelId);
    final existingPath = await _controller.getPath(model);
    if (await File(existingPath).exists()) return existingPath;
    return _controller.downloadModel(model);
  }

  @override
  Future<TranscriptDocument> transcribe({
    required String audioFilePath,
    String? language,
    String modelId = 'base',
    void Function(int percent)? onProgress,
  }) async {
    final audio = File(audioFilePath);
    if (!await audio.exists()) {
      throw const TranscriptionException('Извлечённый WAV-файл не найден.');
    }

    final model = modelFromId(modelId);
    final modelPath = await _controller.getPath(model);
    if (!await File(modelPath).exists()) {
      throw TranscriptionException(
        'Модель Whisper ' + modelId.toUpperCase() + ' не скачана. Скачайте её перед распознаванием.',
      );
    }

    final result = await _controller.transcribe(
      model: model,
      audioPath: audio.path,
      lang: language == null || language == 'auto' ? 'auto' : language,
      withSegments: true,
      onProgress: onProgress,
    );

    if (result == null) {
      throw const TranscriptionException('Whisper не вернул результат распознавания.');
    }

    final rawSegments = result.transcription.segments ?? const [];
    final segments = rawSegments
        .map((segment) => TranscriptSegment(
              text: segment.text.trim(),
              startMs: segment.fromTs.inMilliseconds,
              endMs: segment.toTs.inMilliseconds,
            ))
        .where((segment) => segment.text.isNotEmpty && segment.endMs > segment.startMs)
        .toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    if (segments.isEmpty) {
      throw const TranscriptionException('В аудио не обнаружена речь или Whisper не вернул временные метки.');
    }

    return TranscriptDocument(
      provider: id,
      createdAt: DateTime.now().toUtc(),
      language: language == null || language == 'auto' ? null : language,
      text: result.transcription.text.trim(),
      segments: segments,
    );
  }
}

class TranscriptionException implements Exception {
  const TranscriptionException(this.message);
  final String message;

  @override
  String toString() => message;
}
