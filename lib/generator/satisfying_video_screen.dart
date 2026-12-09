import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../app_locale.dart';

class SatisfyingVideoScreen extends StatefulWidget {
  const SatisfyingVideoScreen({super.key});

  @override
  State<SatisfyingVideoScreen> createState() => _SatisfyingVideoScreenState();
}

class _SatisfyingVideoScreenState extends State<SatisfyingVideoScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _preview;
  VideoPlayerController? _player;
  bool _rendering = false;
  double _duration = 8;
  int _style = 0;
  double _progress = 0;
  String? _outputPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _preview = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _preview.dispose();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_rendering) return;
    setState(() {
      _rendering = true;
      _progress = 0;
      _error = null;
      _outputPath = null;
    });
    VideoPlayerController? oldPlayer = _player;
    _player = null;
    await oldPlayer?.dispose();

    Directory? frames;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(appDir.path, 'ClipForge', 'generated'));
      await root.create(recursive: true);
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      frames = Directory(p.join(root.path, 'frames_$id'));
      await frames.create(recursive: true);
      final output = File(p.join(root.path, 'satisfying_$id.mp4'));
      const fps = 24;
      final totalFrames = (_duration * fps).round();
      const width = 360;
      const height = 640;

      for (var i = 0; i < totalFrames; i++) {
        if (!mounted) return;
        final t = i / fps;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        _SatisfyingPainter(time: t, style: _style).paint(
          canvas,
          const Size(width.toDouble(), height.toDouble()),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(width, height);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('PNG frame encoding failed');
        await File(p.join(frames.path, 'frame_${i.toString().padLeft(5, '0')}.png'))
            .writeAsBytes(bytes.buffer.asUint8List(), flush: false);
        image.dispose();
        picture.dispose();
        if (i % 6 == 0 && mounted) {
          setState(() => _progress = (i + 1) / totalFrames * 0.82);
        }
      }

      final pattern = p.join(frames.path, 'frame_%05d.png').replaceAll('\\', '/');
      final target = output.path.replaceAll('\\', '/');
      final command = '-y -framerate $fps -i "$pattern" '
          '-c:v mpeg4 -q:v 4 -pix_fmt yuv420p -r $fps '
          '-movflags +faststart "$target"';
      final session = await FFmpegKit.execute(command);
      final code = await session.getReturnCode();
      if (!ReturnCode.isSuccess(code) ||
          !await output.exists() ||
          await output.length() < 2048) {
        final logs = await session.getLogs();
        final detail = logs.map((e) => e.getMessage()).where((e) => e.isNotEmpty).toList();
        throw StateError(detail.reversed.take(5).toList().reversed.join('\\n'));
      }
      final player = VideoPlayerController.file(output);
      await player.initialize();
      await player.setLooping(true);
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _outputPath = output.path;
        _progress = 1;
      });
      await player.play();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (frames != null && await frames.exists()) {
        try { await frames.delete(recursive: true); } catch (_) {}
      }
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = AppLocale.isRussian.value;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocale.text('Генератор залипательных видео', 'Satisfying video generator'))),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          AspectRatio(
            aspectRatio: 9 / 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: _player != null && _player!.value.isInitialized
                  ? GestureDetector(
                      onTap: () => setState(() {
                        _player!.value.isPlaying ? _player!.pause() : _player!.play();
                      }),
                      child: Stack(fit: StackFit.expand, children: [
                        FittedBox(fit: BoxFit.cover, child: SizedBox(
                          width: _player!.value.size.width,
                          height: _player!.value.size.height,
                          child: VideoPlayer(_player!),
                        )),
                        const Center(child: Icon(Icons.play_circle_outline, size: 54, color: Colors.white70)),
                      ]),
                    )
                  : AnimatedBuilder(
                      animation: _preview,
                      builder: (_, __) => CustomPaint(
                        painter: _SatisfyingPainter(time: _preview.value * 8, style: _style),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 22),
          Text(AppLocale.text('Стиль анимации', 'Animation style'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 0, label: Text(AppLocale.text('Неоновое кольцо', 'Neon ring'))),
              ButtonSegment(value: 1, label: Text(AppLocale.text('Лава', 'Liquid'))),
            ],
            selected: {_style},
            onSelectionChanged: _rendering ? null : (v) => setState(() => _style = v.first),
          ),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: Text(AppLocale.text('Длительность', 'Duration'),
                style: const TextStyle(fontWeight: FontWeight.w700))),
            Text('${_duration.round()} сек.'),
          ]),
          Slider(
            value: _duration,
            min: 5,
            max: 20,
            divisions: 15,
            onChanged: _rendering ? null : (v) => setState(() => _duration = v),
          ),
          if (_rendering) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 6),
            Text(AppLocale.text('Рендер кадров и сборка MP4…', 'Rendering frames and encoding MP4…'),
                style: const TextStyle(color: Colors.white60, fontSize: 12)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFFFF7777))),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _rendering ? null : _generate,
            icon: _rendering
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(_rendering
                ? AppLocale.text('Создаю видео…', 'Generating video…')
                : AppLocale.text('Сгенерировать MP4', 'Generate MP4')),
          ),
          if (_outputPath != null) ...[
            const SizedBox(height: 12),
            SelectableText(AppLocale.text('Видео сохранено: ', 'Video saved: ') + _outputPath!,
                style: const TextStyle(color: Color(0xFF55D6B0), fontSize: 12)),
          ],
          const SizedBox(height: 10),
          Text(
            AppLocale.text(
              'Это процедурная генерация: анимация рассчитывается на устройстве, без API и без загрузки чужих роликов. Позже добавим новые игровые механики и управление ими через ИИ.',
              'Procedural generation: the animation is rendered on-device without an API or downloaded clips. More game mechanics and AI-controlled variations can be added later.',
            ),
            style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _SatisfyingPainter extends CustomPainter {
  const _SatisfyingPainter({required this.time, required this.style});
  final double time;
  final int style;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFF080B18), Color(0xFF130A25), Color(0xFF050711)],
    ).createShader(rect));
    final center = Offset(size.width / 2, size.height * .48);
    final radius = size.width * .34;
    final colors = style == 0
        ? const [Color(0xFF00F5D4), Color(0xFFFF3CAC), Color(0xFF7B61FF)]
        : const [Color(0xFFFF6B35), Color(0xFFFFD166), Color(0xFFEF476F)];

    final glow = Paint()..color = colors[0].withValues(alpha: .10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);
    canvas.drawCircle(center, radius * 1.16, glow);

    const count = 84;
    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + time * .24;
      final gap = (angle - (time * .8) % (math.pi * 2)).abs();
      final normalizedGap = math.min(gap, math.pi * 2 - gap);
      if (normalizedGap < .19) continue;
      final inner = radius * .91;
      final outer = radius * (1.08 + .035 * math.sin(time * 3 + i));
      final a = Offset(center.dx + math.cos(angle) * inner, center.dy + math.sin(angle) * inner);
      final b = Offset(center.dx + math.cos(angle) * outer, center.dy + math.sin(angle) * outer);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: .95)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(a, b, paint);
    }

    canvas.drawCircle(center, radius * .89, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: .15));

    for (var i = 0; i < 5; i++) {
      final orbit = radius * (.18 + i * .13);
      final angle = time * (1.2 + i * .13) * (i.isEven ? 1 : -1) + i * 2.1;
      final point = Offset(center.dx + math.cos(angle) * orbit,
          center.dy + math.sin(angle) * orbit);
      final ballRadius = 5.5 + (i % 2) * 2.5;
      final ballPaint = Paint()
        ..color = colors[i % colors.length]
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawCircle(point, ballRadius * 1.8, ballPaint);
      canvas.drawCircle(point, ballRadius, Paint()..color = colors[i % colors.length]);
      canvas.drawCircle(point.translate(-2, -2), ballRadius * .28,
          Paint()..color = Colors.white.withValues(alpha: .8));
    }

    final pulse = .5 + .5 * math.sin(time * 2.4);
    final centerPaint = Paint()..color = colors[1].withValues(alpha: .18 + pulse * .16);
    canvas.drawCircle(center, radius * (.13 + pulse * .035), centerPaint);
    canvas.drawCircle(center, radius * .055, Paint()..color = Colors.white.withValues(alpha: .9));
  }

  @override
  bool shouldRepaint(covariant _SatisfyingPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.style != style;
}
