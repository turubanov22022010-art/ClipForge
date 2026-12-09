import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../subtitles/transcript.dart';
import 'transcription_provider.dart';

class OpenAiCompatibleTranscriptionProvider implements TranscriptionProvider {
  static const _storage = FlutterSecureStorage();
  static const _baseUrlKey = 'ai_gateway_base_url';
  static const _apiKeyKey = 'ai_gateway_api_key';
  static const _modelKey = 'ai_transcription_model';
  static const _chunkSeconds = 600;
  static const _maxUploadBytes = 24 * 1024 * 1024;

  String get id => 'openai_compatible_audio';
  String get displayName => 'OpenAI-compatible audio transcription';

  Future<TranscriptDocument> transcribe({
    required String audioFilePath,
    String? language,
    void Function(int completed, int total)? onProgress,
  }) async {
    final audio = File(audioFilePath);
    if (!await audio.exists()) {
      throw const TranscriptionException('Извлечённый WAV-файл не найден.');
    }
    final settings = await Future.wait([
      _storage.read(key: _baseUrlKey),
      _storage.read(key: _apiKeyKey),
      _storage.read(key: _modelKey),
    ]);
    final baseUrl = (settings[0] ?? '').trim().replaceFirst(RegExp(r'/+$'), '');
    final apiKey = (settings[1] ?? '').trim();
    final model = (settings[2] ?? 'whisper-1').trim();
    if (baseUrl.isEmpty || apiKey.isEmpty) {
      throw const TranscriptionException('Сначала настройте адрес шлюза и API-ключ в настройках ИИ.');
    }
    if (model.isEmpty) {
      throw const TranscriptionException('Не указана модель распознавания речи.');
    }

    final chunks = await _createChunks(audio);
    final segments = <TranscriptSegment>[];
    final fullText = <String>[];
    String? detectedLanguage;
    try {
      for (var index = 0; index < chunks.length; index++) {
        final response = await _transcribeChunk(
          file: chunks[index],
          endpoint: '$baseUrl/audio/transcriptions',
          apiKey: apiKey,
          model: model,
          language: language,
        );
        final responseSegments = response['segments'];
        if (responseSegments is! List || responseSegments.isEmpty) {
          throw TranscriptionException('Шлюз не вернул сегменты с временными метками. Нужен verbose_json с поддержкой Whisper.');
        }
        final offsetMs = index * _chunkSeconds * 1000;
        for (final item in responseSegments.whereType<Map>()) {
          final start = _milliseconds(item['start']);
          final end = _milliseconds(item['end']);
          final text = item['text']?.toString().trim() ?? '';
          if (text.isEmpty || end <= start) continue;
          segments.add(TranscriptSegment(text: text, startMs: start + offsetMs, endMs: end + offsetMs));
        }
        final text = response['text']?.toString().trim();
        if (text != null && text.isNotEmpty) fullText.add(text);
        detectedLanguage ??= response['language']?.toString();
        onProgress?.call(index + 1, chunks.length);
      }
    } finally {
      for (final chunk in chunks) {
        if (chunk.path != audio.path && await chunk.exists()) await chunk.delete();
      }
    }
    if (segments.isEmpty) {
      throw const TranscriptionException('Распознавание завершилось без временных меток сегментов.');
    }
    segments.sort((a, b) => a.startMs.compareTo(b.startMs));
    return TranscriptDocument(
      provider: '$id:$model',
      createdAt: DateTime.now().toUtc(),
      language: detectedLanguage ?? (language == 'auto' ? null : language),
      text: fullText.join(' ').trim(),
      segments: segments,
    );
  }

  Future<List<File>> _createChunks(File audio) async {
    if (await audio.length() <= _maxUploadBytes) return [audio];
    final directory = audio.parent;
    await for (final entity in directory.list()) {
      if (entity is File && p.basename(entity.path).startsWith('speech_part_')) await entity.delete();
    }
    final input = _quotePath(audio.absolute.path);
    final output = _quotePath(p.join(directory.path, 'speech_part_%03d.wav'));
    final command = '-y -i $input -map 0:a:0 -vn -ac 1 -ar 16000 -c:a pcm_s16le '
        '-f segment -segment_time $_chunkSeconds -reset_timestamps 1 -segment_format wav $output';
    final session = await FFmpegKit.execute(command);
    final code = await session.getReturnCode();
    if (!ReturnCode.isSuccess(code)) {
      final logs = await session.getLogs();
      final detail = logs.map((entry) => entry.getMessage()).where((message) => message.trim().isNotEmpty).toList().reversed.take(6).toList().reversed.join('\n');
      throw TranscriptionException('Не удалось разделить длинное аудио на части. $detail');
    }
    final chunks = <File>[];
    await for (final entity in directory.list()) {
      if (entity is File && p.basename(entity.path).startsWith('speech_part_') && entity.path.toLowerCase().endsWith('.wav')) chunks.add(entity);
    }
    chunks.sort((a, b) => a.path.compareTo(b.path));
    if (chunks.isEmpty) throw const TranscriptionException('FFmpeg не создал части аудиофайла.');
    for (final chunk in chunks) {
      if (await chunk.length() > _maxUploadBytes) throw const TranscriptionException('Часть аудио превышает консервативный лимит загрузки 24 MiB.');
    }
    return chunks;
  }

  Future<Map<String, dynamic>> _transcribeChunk({
    required File file,
    required String endpoint,
    required String apiKey,
    required String model,
    required String? language,
  }) async {
    final request = http.MultipartRequest('POST', Uri.parse(endpoint))
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..fields['model'] = model
      ..fields['response_format'] = 'verbose_json'
      ..fields['timestamp_granularities[]'] = 'segment';
    if (language != null && language != 'auto') request.fields['language'] = language;
    request.files.add(await http.MultipartFile.fromPath('file', file.path, filename: p.basename(file.path)));

    late http.StreamedResponse streamed;
    try {
      streamed = await request.send().timeout(const Duration(minutes: 8));
    } on SocketException catch (error) {
      throw TranscriptionException('Нет соединения со шлюзом: ${error.message}');
    } on HttpException catch (error) {
      throw TranscriptionException('Ошибка HTTP: ${error.message}');
    } catch (error) {
      throw TranscriptionException('Не удалось отправить аудио: ${error.runtimeType}.');
    }
    final body = await streamed.stream.bytesToString().timeout(const Duration(minutes: 2));
    dynamic decoded;
    try { decoded = jsonDecode(body); } catch (_) { decoded = null; }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      var detail = 'HTTP ${streamed.statusCode}';
      if (decoded is Map && decoded['error'] is Map) {
        detail = decoded['error']['message']?.toString() ?? detail;
      } else if (decoded is Map && decoded['message'] != null) {
        detail = decoded['message'].toString();
      } else if (body.trim().isNotEmpty) {
        detail = body.length > 500 ? '${body.substring(0, 500)}…' : body;
      }
      throw TranscriptionException('Шлюз отклонил запрос транскрибации: $detail');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TranscriptionException('Шлюз вернул некорректный JSON вместо результата транскрибации.');
    }
    return decoded;
  }

  int _milliseconds(dynamic value) => value is num ? (value * 1000).round() : 0;

  String _quotePath(String value) {
    final normalized = value.replaceAll('\\', '/').replaceAll('"', r'\"');
    return '"$normalized"';
  }
}

class TranscriptionException implements Exception {
  const TranscriptionException(this.message);
  final String message;
  @override
  String toString() => message;
}
