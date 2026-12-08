import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:path/path.dart' as p;

/// Extracts a compact, speech-recognition-friendly WAV from a project's source video.
class AudioExtractionService {
  static const sampleRate = 16000;
  static const channels = 1;

  Future<AudioExtractionResult> extractSpeechAudio({
    required String sourceVideoPath,
    required String projectDirectory,
  }) async {
    final source = File(sourceVideoPath);
    if (!await source.exists()) {
      throw const FileSystemException('Source video does not exist.');
    }

    final audioDirectory = Directory(p.join(projectDirectory, 'audio'));
    await audioDirectory.create(recursive: true);
    final output = File(p.join(audioDirectory.path, 'speech.wav'));
    final metadataFile = File(p.join(audioDirectory.path, 'audio_metadata.json'));

    // FFmpeg's command parser accepts double-quoted paths; forward slashes also
    // avoid Windows backslash-escape ambiguity.
    final inputArgument = _quotePath(source.absolute.path);
    final outputArgument = _quotePath(output.absolute.path);
    final command = '-y -i $inputArgument -map 0:a:0 -vn '
        '-ac $channels -ar $sampleRate -c:a pcm_s16le -f wav $outputArgument';

    final session = await FFmpegKit.execute(command);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getLogs();
      final detail = logs
          .map((entry) => entry.getMessage())
          .where((message) => message.trim().isNotEmpty)
          .toList()
          .reversed
          .take(8)
          .toList()
          .reversed
          .join('\n');
      if (await output.exists()) await output.delete();
      throw AudioExtractionException(
        detail.isEmpty
            ? 'FFmpeg could not extract an audio stream. The video may not contain audio.'
            : detail,
      );
    }

    if (!await output.exists()) {
      throw const AudioExtractionException('FFmpeg completed without creating the WAV file.');
    }
    final size = await output.length();
    if (size <= 44) {
      await output.delete();
      throw const AudioExtractionException('The extracted audio file is empty.');
    }

    final createdAt = DateTime.now().toUtc();
    final metadata = <String, Object?>{
      'version': 1,
      'sourceVideoPath': source.absolute.path,
      'audioPath': output.absolute.path,
      'format': 'wav',
      'codec': 'pcm_s16le',
      'sampleRate': sampleRate,
      'channels': channels,
      'fileSizeBytes': size,
      'createdAt': createdAt.toIso8601String(),
    };
    await metadataFile.writeAsString(jsonEncode(metadata), flush: true);

    return AudioExtractionResult(
      filePath: output.path,
      fileSizeBytes: size,
      sampleRate: sampleRate,
      channels: channels,
      createdAt: createdAt,
    );
  }

  String _quotePath(String value) {
    final normalized = value.replaceAll(r'\\', '/').replaceAll('"', r'\"');
    return '"$normalized"';
  }
}

class AudioExtractionResult {
  const AudioExtractionResult({
    required this.filePath,
    required this.fileSizeBytes,
    required this.sampleRate,
    required this.channels,
    required this.createdAt,
  });

  final String filePath;
  final int fileSizeBytes;
  final int sampleRate;
  final int channels;
  final DateTime createdAt;
}

class AudioExtractionException implements Exception {
  const AudioExtractionException(this.message);
  final String message;

  @override
  String toString() => message;
}
