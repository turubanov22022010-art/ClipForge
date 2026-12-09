import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:path/path.dart' as p;

/// Finds a stable face position in a stream overlay and renders a 9:16 layout.
/// The webcam is extracted as a rectangular crop; person-background removal is
/// intentionally a separate segmentation feature.
class WebcamCompositionService {
  // 720p is intentionally used for the first mobile render pass. It keeps
  // FFmpeg's peak memory use reasonable on mid-range Android devices.
  static const int outputWidth = 480;
  static const int webcamPanelHeight = 320;
  static const int gameplayPanelHeight = 534;

  Future<WebcamCompositionResult> detectAndCompose({
    required String sourceVideoPath,
    required String projectDirectory,
    required int sourceWidth,
    required int sourceHeight,
    required Duration duration,
    void Function(String status)? onStatus,
  }) async {
    final source = File(sourceVideoPath);
    if (!await source.exists()) {
      throw const WebcamCompositionException('Исходное видео не найдено.');
    }
    if (sourceWidth < 2 || sourceHeight < 2) {
      throw const WebcamCompositionException('Не удалось определить разрешение видео.');
    }
    if (sourceWidth <= sourceHeight) {
      throw const WebcamCompositionException('Для автоматической компоновки требуется горизонтальное видео.');
    }

    final workDirectory = Directory(p.join(projectDirectory, 'webcam_analysis'));
    final framesDirectory = Directory(p.join(workDirectory.path, 'frames'));
    final outputDirectory = Directory(p.join(projectDirectory, 'output'));
    await framesDirectory.create(recursive: true);
    await outputDirectory.create(recursive: true);

    final output = File(p.join(outputDirectory.path, 'vertical_webcam.mp4'));
    if (await output.exists()) await output.delete();

    try {
      onStatus?.call('Ищу лицо веб-камеры в кадрах…');
      final crop = await _detectWebcamCrop(
        sourcePath: source.absolute.path,
        framesDirectory: framesDirectory,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        duration: duration,
      );

      onStatus?.call('Собираю вертикальное видео 480×854…');

      // Render each panel in a separate, short-lived FFmpeg process. This
      // avoids keeping two full-resolution filter branches alive at once,
      // which caused native crashes on some Android devices.
      final temporaryDirectory = Directory(p.join(workDirectory.path, 'render'));
      await temporaryDirectory.create(recursive: true);
      final webcamPanel = File(p.join(temporaryDirectory.path, 'webcam.mp4'));
      final gameplayPanel = File(p.join(temporaryDirectory.path, 'gameplay.mp4'));
      if (await webcamPanel.exists()) await webcamPanel.delete();
      if (await gameplayPanel.exists()) await gameplayPanel.delete();

      final cropLeft = crop.left - (crop.left % 2);
      final cropTop = crop.top - (crop.top % 2);
      final cropWidth = math.max(2, crop.width - (crop.width % 2));
      final cropHeight = math.max(2, crop.height - (crop.height % 2));
      final sourceArgument = _quotePath(source.absolute.path);
      final webcamArgument = _quotePath(webcamPanel.absolute.path);
      final gameplayArgument = _quotePath(gameplayPanel.absolute.path);
      final outputArgument = _quotePath(output.absolute.path);

      onStatus?.call('Обрабатываю веб-камеру…');
      final webcamCommand = '-y -i ' + sourceArgument +
          ' -an -vf "crop=' + cropWidth.toString() + ':' +
          cropHeight.toString() + ':' + cropLeft.toString() + ':' +
          cropTop.toString() + ',scale=' + outputWidth.toString() + ':' +
          webcamPanelHeight.toString() +
          ':force_original_aspect_ratio=decrease,pad=' +
          outputWidth.toString() + ':' + webcamPanelHeight.toString() +
          ':(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30,format=yuv420p"' +
          ' -c:v mpeg4 -q:v 8 -threads 1 -r 30 ' + webcamArgument;
      await _executeChecked(webcamCommand, webcamPanel, 'Не удалось обработать веб-камеру.');

      onStatus?.call('Обрабатываю игровой экран…');
      final gameplayCommand = '-y -i ' + sourceArgument +
          ' -an -vf "scale=' + outputWidth.toString() + ':' +
          gameplayPanelHeight.toString() +
          ':force_original_aspect_ratio=increase,crop=' +
          outputWidth.toString() + ':' + gameplayPanelHeight.toString() +
          ',setsar=1,fps=30,format=yuv420p"' +
          ' -c:v mpeg4 -q:v 8 -threads 1 -r 30 ' + gameplayArgument;
      await _executeChecked(
        gameplayCommand,
        gameplayPanel,
        'Не удалось обработать игровой экран.',
      );

      onStatus?.call('Объединяю две дорожки…');
      final combineCommand = '-y -i ' + webcamArgument +
          ' -i ' + gameplayArgument +
          ' -i ' + sourceArgument +
          ' -filter_complex "[0:v][1:v]vstack=inputs=2[v]"' +
          ' -map "[v]" -map "2:a?" -c:v mpeg4 -q:v 8' +
          ' -threads 1 -pix_fmt yuv420p -r 30' +
          ' -c:a aac -b:a 96k -shortest -movflags +faststart ' +
          outputArgument;
      await _executeChecked(
        combineCommand,
        output,
        'Не удалось объединить панели в вертикальное видео.',
      );

      return WebcamCompositionResult(
        outputPath: output.path,
        webcamCrop: crop,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        sampledFrames: crop.sampledFrames,
        detectedFaceFrames: crop.detectedFaceFrames,
      );
    } on WebcamCompositionException {
      rethrow;
    } catch (error) {
      throw WebcamCompositionException(
        'Ошибка обработки видео: $error',
      );
    } finally {
      if (await framesDirectory.exists()) {
        await framesDirectory.delete(recursive: true);
      }
      final renderDirectory = Directory(p.join(workDirectory.path, 'render'));
      if (await renderDirectory.exists()) {
        await renderDirectory.delete(recursive: true);
      }
    }
  }

  Future<_DetectedCrop> _detectWebcamCrop({
    required String sourcePath,
    required Directory framesDirectory,
    required int sourceWidth,
    required int sourceHeight,
    required Duration duration,
  }) async {
    final sampleDuration = math.min(
      90,
      math.max(1, duration.inSeconds),
    );
    final pattern = p.join(framesDirectory.path, 'frame_%03d.jpg');
    final command = '-y -i ' + _quotePath(sourcePath) +
        ' -t ' + sampleDuration.toString() +
        ' -vf "fps=1/5,scale=640:-2" -q:v 3 ' +
        _quotePath(pattern);
    final session = await FFmpegKit.execute(command);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      throw WebcamCompositionException(
        await _ffmpegError(session, 'Не удалось подготовить кадры для анализа.'),
      );
    }

    final frames = <File>[];
    await for (final entity in framesDirectory.list(followLinks: false)) {
      if (entity is File && p.extension(entity.path).toLowerCase() == '.jpg') {
        frames.add(entity);
      }
    }
    frames.sort((a, b) => a.path.compareTo(b.path));
    if (frames.isEmpty) {
      throw const WebcamCompositionException('Не удалось извлечь кадры из видео.');
    }

    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        enableLandmarks: false,
        enableContours: false,
        enableClassification: false,
        minFaceSize: 0.04,
      ),
    );
    final observations = <_FaceObservation>[];
    var detectedFaceFrames = 0;
    final sampleHeight = 640.0 * sourceHeight / sourceWidth;

    try {
      for (final frame in frames) {
        final faces = await detector.processImage(
          InputImage.fromFilePath(frame.path),
        );
        if (faces.isNotEmpty) detectedFaceFrames++;
        for (final face in faces) {
          final box = face.boundingBox;
          if (box.width < 18 || box.height < 18) continue;
          observations.add(
            _FaceObservation(
              Rect.fromLTRB(
                (box.left / 640.0).clamp(0.0, 1.0),
                (box.top / sampleHeight).clamp(0.0, 1.0),
                (box.right / 640.0).clamp(0.0, 1.0),
                (box.bottom / sampleHeight).clamp(0.0, 1.0),
              ),
            ),
          );
        }
      }
    } finally {
      await detector.close();
    }

    if (observations.isEmpty) {
      throw const WebcamCompositionException(
        'Не нашёл лицо в первых 90 секундах. Проверь, что вебка видна в начале записи.',
      );
    }

    final clusters = <_FaceCluster>[];
    for (final observation in observations) {
      _FaceCluster? match;
      for (final cluster in clusters) {
        if (cluster.matches(observation)) {
          match = cluster;
          break;
        }
      }
      if (match == null) {
        clusters.add(_FaceCluster()..add(observation));
      } else {
        match.add(observation);
      }
    }
    clusters.sort((a, b) {
      final countOrder = b.observations.length.compareTo(a.observations.length);
      if (countOrder != 0) return countOrder;
      return b.averageArea.compareTo(a.averageArea);
    });
    final best = clusters.first;
    if (best.observations.length < 2 && frames.length > 1) {
      throw const WebcamCompositionException(
        'Не удалось уверенно определить постоянную область веб-камеры. Нужна запись, где лицо видно несколько раз.',
      );
    }

    final normalized = best.averageRect;
    final centerX = normalized.center.dx * sourceWidth;
    final centerY = normalized.center.dy * sourceHeight;
    final faceHeight = normalized.height * sourceHeight;

    var cropHeight = (faceHeight * 2.4).round();
    cropHeight = cropHeight.clamp(
      (sourceHeight * 0.14).round(),
      (sourceHeight * 0.48).round(),
    );
    var cropWidth = (cropHeight * 16 / 9).round();
    final maxWidth = (sourceWidth * 0.52).round();
    if (cropWidth > maxWidth) {
      cropWidth = maxWidth;
      cropHeight = (cropWidth * 9 / 16).round();
    }
    cropWidth = cropWidth.clamp(2, sourceWidth);
    cropHeight = cropHeight.clamp(2, sourceHeight);

    final left = (centerX - cropWidth / 2)
        .round()
        .clamp(0, sourceWidth - cropWidth);
    final top = (centerY - cropHeight / 2)
        .round()
        .clamp(0, sourceHeight - cropHeight);

    return _DetectedCrop(
      left: left,
      top: top,
      width: cropWidth,
      height: cropHeight,
      sampledFrames: frames.length,
      detectedFaceFrames: detectedFaceFrames,
    );
  }


  Future<void> _executeChecked(
    String command,
    File expectedOutput,
    String fallback,
  ) async {
    final session = await FFmpegKit.execute(command);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      throw WebcamCompositionException(await _ffmpegError(session, fallback));
    }
    if (!await expectedOutput.exists() || await expectedOutput.length() < 1024) {
      throw WebcamCompositionException(fallback);
    }
  }

  Future<String> _ffmpegError(dynamic session, String fallback) async {
    try {
      final logs = await session.getLogs();
      final messages = logs
          .map((entry) => entry.getMessage())
          .where((message) => message.trim().isNotEmpty)
          .toList();
      final detail = messages.reversed.take(8).toList().reversed.join('\n');
      return detail.isEmpty ? fallback : fallback + '\n' + detail;
    } catch (_) {
      return fallback;
    }
  }

  String _quotePath(String value) {
    final normalized = value.replaceAll('\\', '/').replaceAll('"', r'\"');
    return '"' + normalized + '"';
  }
}

class _FaceObservation {
  const _FaceObservation(this.rect);
  final Rect rect;
}

class _FaceCluster {
  final List<_FaceObservation> observations = [];

  void add(_FaceObservation observation) => observations.add(observation);

  bool matches(_FaceObservation candidate) {
    if (observations.isEmpty) return false;
    final reference = averageRect;
    final distance = (reference.center - candidate.rect.center).distance;
    final heightRatio = candidate.rect.height / reference.height;
    return distance < 0.12 && heightRatio > 0.45 && heightRatio < 2.2;
  }

  Rect get averageRect {
    if (observations.isEmpty) return Rect.zero;
    var left = 0.0;
    var top = 0.0;
    var right = 0.0;
    var bottom = 0.0;
    for (final observation in observations) {
      left += observation.rect.left;
      top += observation.rect.top;
      right += observation.rect.right;
      bottom += observation.rect.bottom;
    }
    final count = observations.length.toDouble();
    return Rect.fromLTRB(left / count, top / count, right / count, bottom / count);
  }

  double get averageArea => averageRect.width * averageRect.height;
}

class _DetectedCrop {
  const _DetectedCrop({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.sampledFrames,
    required this.detectedFaceFrames,
  });

  final int left;
  final int top;
  final int width;
  final int height;
  final int sampledFrames;
  final int detectedFaceFrames;
}

class WebcamCompositionResult {
  const WebcamCompositionResult({
    required this.outputPath,
    required this.webcamCrop,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.sampledFrames,
    required this.detectedFaceFrames,
  });

  final String outputPath;
  final _DetectedCrop webcamCrop;
  final int sourceWidth;
  final int sourceHeight;
  final int sampledFrames;
  final int detectedFaceFrames;
}

class WebcamCompositionException implements Exception {
  const WebcamCompositionException(this.message);
  final String message;

  @override
  String toString() => message;
}
