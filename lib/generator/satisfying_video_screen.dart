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

  Widget _gameChoice(int index, String ru, String en) {
    return ChoiceChip(
      label: Text(AppLocale.text(ru, en)),
      selected: _style == index,
      onSelected: _rendering ? null : (_) => setState(() {
        _style = index;
        _player?.pause();
        _player = null;
        _outputPath = null;
      }),
    );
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
          Size(width.toDouble(), height.toDouble()),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _gameChoice(0, 'Кольца ×4', 'Rings ×4'),
              _gameChoice(1, 'Восьмёрка', 'Double loop'),
              _gameChoice(2, 'Фигуры', 'Shape sorter'),
              _gameChoice(3, 'Вращающиеся лучи', 'Rotating bars'),
              _gameChoice(4, 'Пинбол', 'Pinball'),
              _gameChoice(5, 'Воронка', 'Funnel'),
              _gameChoice(6, 'Орбиты', 'Orbits'),
              _gameChoice(7, 'Лавовые шары', 'Lava balls'),
            ],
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

  static const palette = [
    Color(0xFF00F5D4), Color(0xFFFF3CAC), Color(0xFF7B61FF),
    Color(0xFFFFD166), Color(0xFF4CC9F0), Color(0xFFFF6B35),
  ];

  void ball(Canvas canvas, Offset p, double r, Color color) {
    canvas.drawCircle(p, r * 2.2, Paint()
      ..color = color.withValues(alpha: .18)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    canvas.drawCircle(p, r, Paint()..color = color);
    canvas.drawCircle(p.translate(-r * .3, -r * .3), r * .28,
        Paint()..color = Colors.white.withValues(alpha: .85));
  }

  void ring(Canvas canvas, Offset c, double r, double rotation,
      Color color, {double gap = .42, double stroke = 8}) {
    final rect = Rect.fromCircle(center: c, radius: r);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, rotation + gap / 2, math.pi * 2 - gap, false, paint);
    canvas.drawCircle(c, 2.5, Paint()..color = Colors.white54);
  }

  void polygon(Canvas canvas, Offset c, double radius, int sides,
      double angle, Color color) {
    final path = Path();
    for (var i = 0; i < sides; i++) {
      final a = angle + i * math.pi * 2 / sides;
      final p = Offset(c.dx + math.cos(a) * radius,
          c.dy + math.sin(a) * radius);
      if (i == 0) { path.moveTo(p.dx, p.dy); } else { path.lineTo(p.dx, p.dy); }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .65));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFF050711), Color(0xFF160B27), Color(0xFF080B18)],
    ).createShader(rect));
    final c = Offset(size.width / 2, size.height * .49);
    final r = size.width * .32;
    final t = time;
    final bounds = Rect.fromLTWH(size.width * .12, size.height * .18,
        size.width * .76, size.height * .64);
    canvas.drawRect(bounds, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .22));

    switch (style) {
      case 0: // Balls enter a rotating ring and split into four new colours.
        ring(canvas, c, r, t * 1.15, Colors.white, gap: .56, stroke: 7);
        ring(canvas, c, r * .57, -t * 1.7, palette[2], gap: .85, stroke: 6);
        for (var i = 0; i < 7; i++) {
          final birth = i * 1.35;
          final age = t - birth;
          if (age < 0) continue;
          final cycle = age % 3.8;
          if (cycle < .72) {
            final a = -math.pi / 2 + cycle * 1.6;
            final p = Offset(c.dx + math.cos(a) * r * 1.24,
                c.dy + math.sin(a) * r * 1.24);
            ball(canvas, p, 6, palette[i % palette.length]);
          } else {
            final phase = cycle - .72;
            for (var k = 0; k < 4; k++) {
              final a = k * math.pi / 2 + i * .7 + phase * (k.isEven ? 1 : -1);
              final distance = 9 + phase * 25;
              final p = Offset(c.dx + math.cos(a) * distance,
                  c.dy + math.sin(a) * distance);
              ball(canvas, p, 4.5, palette[(i + k + 1) % palette.length]);
            }
          }
        }
        break;
      case 1: // Twin rotating loops.
        for (var i = 0; i < 2; i++) {
          final cc = c.translate(0, (i == 0 ? -1 : 1) * r * .64);
          ring(canvas, cc, r * .66, t * (i == 0 ? 1.1 : -1.25),
              palette[i], gap: .7, stroke: 8);
          final a = t * (i == 0 ? 1.4 : -1.6);
          ball(canvas, cc.translate(math.cos(a) * r * .66,
              math.sin(a) * r * .66), 7, palette[(i + 2) % palette.length]);
        }
        break;
      case 2: // Colourful shapes falling into a sorting box.
        canvas.drawLine(Offset(bounds.left, bounds.bottom),
            Offset(bounds.right, bounds.bottom), Paint()
              ..color = Colors.white70 ..strokeWidth = 5);
        for (var i = 0; i < 24; i++) {
          final x = bounds.left + ((i * 47) % 257) / 257 * bounds.width;
          final y = bounds.top + ((t * 75 + i * 61) % bounds.height);
          polygon(canvas, Offset(x, y), 7 + (i % 3) * 2,
              3 + i % 4, t * (i.isEven ? 1 : -1) + i,
              palette[i % palette.length]);
        }
        break;
      case 3: // Rotating bars and bouncing particles.
        for (var i = 0; i < 6; i++) {
          final a = t * (i.isEven ? 1.15 : -1.05) + i * math.pi / 6;
          final p1 = c.translate(math.cos(a) * r * .9, math.sin(a) * r * .9);
          final p2 = c.translate(-math.cos(a) * r * .9, -math.sin(a) * r * .9);
          canvas.drawLine(p1, p2, Paint()
            ..color = palette[i] ..strokeWidth = 5 ..strokeCap = StrokeCap.round);
        }
        for (var i = 0; i < 8; i++) {
          final a = t * (1.4 + i * .05) + i * 2.4;
          final d = r * (.25 + .65 * (.5 + .5 * math.sin(t * 2 + i)));
          ball(canvas, c.translate(math.cos(a) * d, math.sin(a) * d),
              4.5, palette[i % palette.length]);
        }
        canvas.drawCircle(c, 8, Paint()..color = Colors.white70);
        break;
      case 4: // Pinball with bumpers.
        for (var i = 0; i < 7; i++) {
          final bx = bounds.left + (i % 3 + 1) * bounds.width / 4;
          final by = bounds.top + (i ~/ 3 + 1) * bounds.height / 3.5;
          canvas.drawCircle(Offset(bx, by), 12, Paint()
            ..color = palette[i % palette.length].withValues(alpha: .7));
        }
        final x = c.dx + math.sin(t * 2.1) * r * .65;
        final y = bounds.top + ((t * 110) % bounds.height);
        ball(canvas, Offset(x, y), 8, palette[(t * 2).floor() % palette.length]);
        break;
      case 5: // Spiral funnel.
        for (var i = 0; i < 5; i++) {
          final rr = r * (1 - i * .16);
          canvas.drawArc(Rect.fromCircle(center: c, radius: rr),
              t * (i.isEven ? 1 : -1) + .4, math.pi * 1.65, false,
              Paint()..style = PaintingStyle.stroke
                ..strokeWidth = 5 ..color = palette[i]);
        }
        for (var i = 0; i < 12; i++) {
          final phase = t * 1.7 + i * math.pi / 6;
          final rr = r * (.12 + .75 * ((i * .13 + t * .17) % 1));
          ball(canvas, c.translate(math.cos(phase) * rr,
              math.sin(phase) * rr), 4, palette[i % palette.length]);
        }
        break;
      case 6: // Orbital marbles.
        for (var i = 0; i < 5; i++) {
          final rr = r * (.2 + i * .17);
          canvas.drawCircle(c, rr, Paint()
            ..style = PaintingStyle.stroke ..strokeWidth = 1.5
            ..color = palette[i].withValues(alpha: .55));
          final a = t * (i.isEven ? 1 : -1) * (1 + i * .12) + i;
          ball(canvas, c.translate(math.cos(a) * rr, math.sin(a) * rr),
              6, palette[i]);
        }
        break;
      default: // Lava balls collide and pulse.
        for (var i = 0; i < 14; i++) {
          final x = c.dx + math.sin(t * (1 + i * .07) + i) * r * .78;
          final y = c.dy + math.cos(t * (1.3 + i * .04) + i * 2) * r * .78;
          ball(canvas, Offset(x, y), 5 + (i % 3), palette[i % palette.length]);
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _SatisfyingPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.style != style;
}
