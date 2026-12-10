import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../ai/transcription_service.dart';
import '../media/audio_extraction_service.dart';
import '../app_locale.dart';

class MinuteMixScreen extends StatefulWidget {
  const MinuteMixScreen({super.key});
  @override
  State<MinuteMixScreen> createState() => _MinuteMixScreenState();
}

class _MinuteMixScreenState extends State<MinuteMixScreen> {
  PlatformFile? mainVideo;
  List<PlatformFile> relaxVideos = [];
  bool busy = false;
  double progress = 0;
  String status = '';
  String? error;
  String? outputPath;
  String model = 'tiny';
  String tr(String ru, String en) => AppLocale.text(ru, en);

  Future<void> pickMain() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video, withData: false);
    if (r != null && r.files.single.path != null) {
      setState(() { mainVideo = r.files.single; error = null; outputPath = null; });
    }
  }

  Future<void> pickRelax() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video, allowMultiple: true, withData: false);
    if (r != null) setState(() {
      relaxVideos = r.files.where((f) => f.path != null).toList();
      error = null; outputPath = null;
    });
  }

  String q(String s) => '"${s.replaceAll('\\', '/').replaceAll('"', r'\\"')}"';

  Future<void> ff(String command, String stage) async {
    final session = await FFmpegKit.execute(command);
    if (!ReturnCode.isSuccess(await session.getReturnCode())) {
      final logs = await session.getLogs();
      final detail = logs.map((e) => e.getMessage()).where((e) => e.trim().isNotEmpty).toList();
      throw StateError('$stage\\n${detail.reversed.take(8).toList().reversed.join('\\n')}');
    }
  }

  // Prefer Android hardware H.264; use software MPEG-4 when MediaCodec is unavailable.
  Future<void> ffVideo(String hardwareCommand, String softwareCommand, String stage) async {
    final hardware = await FFmpegKit.execute(hardwareCommand);
    if (ReturnCode.isSuccess(await hardware.getReturnCode())) return;
    await ff(softwareCommand, stage);
  }

  Future<void> stage(String text, double value) async {
    if (mounted) setState(() { status = text; progress = value.clamp(0, 1).toDouble(); });
  }

  Future<void> create() async {
    if (busy || mainVideo?.path == null || relaxVideos.isEmpty) return;
    setState(() { busy = true; progress = 0; error = null; outputPath = null; });
    try {
      final main = mainVideo!.path!;
      final relax = relaxVideos.map((e) => e.path!).toList()..shuffle(Random());
      await stage(tr('Читаю длительность…', 'Reading duration…'), .02);
      Future<double> readDuration(String path) async {
        // Use the FFmpeg binary already bundled with the editor. Avoid a second
        // Android metadata plugin, which can terminate the process on some devices.
        final session = await FFmpegKit.execute('-hide_banner -i \${q(path)}')
            .timeout(const Duration(seconds: 60));
        final logs = await session.getLogs();
        final output = logs.map((entry) => entry.getMessage()).join('\n');
        final match = RegExp(
          r'Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)',
        ).firstMatch(output);
        if (match == null) {
          final tail = output.split('\n').where((line) => line.trim().isNotEmpty).toList();
          throw StateError(tr(
            'FFmpeg не смог определить длительность \${p.basename(path)}. \${tail.take(5).join(' ')}',
            'FFmpeg could not determine duration for \${p.basename(path)}. \${tail.take(5).join(' ')}',
          ));
        }
        final hours = int.parse(match.group(1)!);
        final minutes = int.parse(match.group(2)!);
        final seconds = double.parse(match.group(3)!);
        final duration = hours * 3600.0 + minutes * 60.0 + seconds;
        if (!duration.isFinite || duration <= 0) {
          throw StateError(tr(
            'Некорректная длительность файла: \${p.basename(path)}',
            'Invalid media duration: \${p.basename(path)}',
          ));
        }
        return duration;
      }
      final duration = await readDuration(main);
      final relaxStarts = <String, double>{};
      for (final path in relax) {
        final relaxDuration = await readDuration(path);
        // Long relaxing clips are sampled from the centered 60-second window.
        // Example: 1:26 -> (86 - 60) / 2 = 13 seconds, so use 0:13–1:13.
        relaxStarts[path] = relaxDuration > 60 ? (relaxDuration - 60) / 2 : 0;
      }
      final app = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(app.path, 'ClipForge', 'minute_mix'));
      await root.create(recursive: true);
      final work = Directory(p.join(root.path, 'job_${DateTime.now().millisecondsSinceEpoch}'));
      await work.create(recursive: true);
      final count = (duration / 60).ceil();
      final parts = <File>[];

      for (var i = 0; i < count; i++) {
        final start = i * 60.0;
        final len = min(60.0, duration - start);
        final relaxPath = relax[i % relax.length];
        final out = File(p.join(work.path, 'part_${i.toString().padLeft(3, '0')}.mp4'));
        // Scale to full half-height, then crop only horizontally. Narrow sources get side padding.
        // 720x1280 reduces per-frame work substantially on mid-range phones.
        const filters = '[0:v]scale=-2:640,pad=ceil(max(iw\\\\,720)/2)*2:640:(ow-iw)/2:0,crop=720:640:(iw-720)/2:0,setsar=1[top];'
            '[1:v]scale=-2:640,pad=ceil(max(iw\\\\,720)/2)*2:640:(ow-iw)/2:0,crop=720:640:(iw-720)/2:0,setsar=1[bottom];'
            '[top][bottom]vstack=inputs=2,fps=30,setsar=1[v]';
        final inputs = '-y -ss ${start.toStringAsFixed(3)} -i ${q(main)} '
            '-ss ${relaxStarts[relaxPath]!.toStringAsFixed(3)} -stream_loop -1 -i ${q(relaxPath)} -filter_complex "$filters" -map "[v]" -map 0:a:0? '
            '-t ${len.toStringAsFixed(3)}';
        final hardwareCmd = '$inputs -r 30 -c:v h264_mediacodec -b:v 4M -pix_fmt yuv420p '
            '-c:a aac -b:a 128k -movflags +faststart ${q(out.path)}';
        final softwareCmd = '$inputs -r 30 -c:v mpeg4 -q:v 5 -threads 0 -pix_fmt yuv420p '
            '-c:a aac -b:a 128k -movflags +faststart ${q(out.path)}';
        await ffVideo(hardwareCmd, softwareCmd,
            tr('Ошибка сборки отрывка ${i + 1}', 'Failed to render segment ${i + 1}'));
                parts.add(out);
        await stage(tr('Сборка отрывков: ${i + 1}/$count', 'Rendering segments: ${i + 1}/$count'), .05 + .53 * (i + 1) / count);
      }

      final list = File(p.join(work.path, 'concat.txt'));
      await list.writeAsString(parts.map((f) => "file '${f.path.replaceAll("'", r"'\''")}'").join('\n'));
      final joined = File(p.join(work.path, 'joined.mp4'));
      await ff('-y -f concat -safe 0 -i ${q(list.path)} -c copy ${q(joined.path)}', tr('Ошибка объединения частей.', 'Failed to join segments.'));
      await stage(tr('Извлекаю речь и распознаю субтитры…', 'Extracting speech and transcribing…'), .62);

      final audio = await AudioExtractionService().extractSpeechAudio(sourceVideoPath: main, projectDirectory: work.path);
      final whisper = LocalWhisperTranscriptionProvider();
      if (!await whisper.isModelDownloaded(model)) {
        await stage(tr('Скачиваю модель Whisper…', 'Downloading Whisper model…'), .65);
        await whisper.downloadModel(model);
      }
      final transcript = await whisper.transcribe(
        audioFilePath: audio.filePath, language: 'auto', modelId: model,
        onProgress: (v) => stage(tr('Распознавание речи: $v%', 'Transcribing: $v%'), .65 + .17 * v / 100),
      );

      String stamp(int ms) {
        final cs = ms ~/ 10;
        return '${cs ~/ 360000}:${((cs ~/ 6000) % 60).toString().padLeft(2, '0')}:${((cs ~/ 100) % 60).toString().padLeft(2, '0')}.${(cs % 100).toString().padLeft(2, '0')}';
      }
      final ass = File(p.join(work.path, 'subs.ass'));
      final b = StringBuffer()
        ..writeln('[Script Info]')
        ..writeln('ScriptType: v4.00+')
        ..writeln('PlayResX: 720')
        ..writeln('PlayResY: 1280')
        ..writeln('[V4+ Styles]')
        ..writeln('Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding')
        ..writeln('Style: Mid,Arial,38,&H00FFFFFF,&H0000FFFF,&H00000000,&H90000000,-1,0,0,0,100,100,0,0,1,3,1,5,45,45,0,1')
        ..writeln('[Events]')
        ..writeln('Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text');
      for (final s in transcript.segments) {
        final text = s.text.replaceAll('\\', r'\\').replaceAll('{', r'\\{').replaceAll('}', r'\\}').replaceAll('\n', ' ');
        b.writeln('Dialogue: 0,${stamp(s.startMs)},${stamp(s.endMs)},Mid,,0,0,0,,$text');
      }
      await ass.writeAsString(b.toString(), flush: true);
      await stage(tr('Накладываю субтитры…', 'Burning subtitles…'), .9);
      final output = File(p.join(root.path, 'minute_mix_${DateTime.now().millisecondsSinceEpoch}.mp4'));
      // App-private paths contain no filter separators; pass the ASS path directly.
      // Quoting inside the filter made FFmpeg parse the leading quote as an option.
      final assPath = ass.path.replaceAll('\\', '/').replaceAll(':', r'\\:');
      final subtitleInput = '-y -i ${q(joined.path)} -vf subtitles=$assPath';
      await ffVideo(
          '$subtitleInput -c:v h264_mediacodec -b:v 4M -pix_fmt yuv420p -c:a copy -movflags +faststart ${q(output.path)}',
          '$subtitleInput -c:v mpeg4 -q:v 4 -threads 0 -pix_fmt yuv420p -c:a copy -movflags +faststart ${q(output.path)}',
          tr('Ошибка наложения субтитров.', 'Subtitle rendering failed.'));
      if (!await output.exists() || await output.length() < 4096) throw StateError('Final MP4 was not created');
      if (mounted) setState(() { outputPath = output.path; progress = 1; status = tr('Готово: $count отрывков', 'Done: $count segments'); });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveOutput() async {
    if (outputPath == null) return;
    final destination = await FilePicker.platform.saveFile(
      dialogTitle: tr('Сохранить итоговое видео', 'Save final video'),
      fileName: p.basename(outputPath!),
    );
    if (destination == null || destination == outputPath) return;
    await File(outputPath!).copy(destination);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Видео сохранено.', 'Video saved.'))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Минутные нарезки', 'Minute Mix'))),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      Card(child: ListTile(
        leading: const Icon(Icons.video_file, color: Color(0xFFB39BFF)),
        title: Text(tr('Основной ролик', 'Main video')),
        subtitle: Text(mainVideo?.name ?? tr('Не выбран', 'Not selected'), maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: IconButton(onPressed: busy ? null : pickMain, icon: const Icon(Icons.upload_file)),
      )),
      Card(child: ListTile(
        leading: const Icon(Icons.spa, color: Color(0xFF55D6B0)),
        title: Text(tr('Расслабляющие видео', 'Relaxing videos')),
        subtitle: Text(tr('Выбрано файлов: ${relaxVideos.length}', 'Files selected: ${relaxVideos.length}')),
        trailing: IconButton(onPressed: busy ? null : pickRelax, icon: const Icon(Icons.video_library)),
      )),
      const SizedBox(height: 12),
      Text(tr('Субтитры по настоящей речи', 'Speech-based subtitles'), style: const TextStyle(fontWeight: FontWeight.bold)),
      Text(tr('Whisper распознаёт речь и тайминги локально. Текст не генерируется нейросетью.', 'Whisper transcribes speech and timestamps locally. Subtitles are not AI-generated.'), style: const TextStyle(color: Colors.white60)),
      DropdownButtonFormField<String>(
        initialValue: model,
        decoration: InputDecoration(labelText: tr('Модель Whisper', 'Whisper model')),
        items: const [
          DropdownMenuItem(value: 'tiny', child: Text('Tiny — быстрее')),
          DropdownMenuItem(value: 'base', child: Text('Base — точнее')),
          DropdownMenuItem(value: 'small', child: Text('Small — медленнее')),
        ],
        onChanged: busy ? null : (v) => setState(() => model = v ?? 'tiny'),
      ),
      const SizedBox(height: 18),
      FilledButton.icon(
        onPressed: busy || mainVideo == null || relaxVideos.isEmpty ? null : create,
        icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.movie_creation),
        label: Text(busy ? tr('Создаю видео…', 'Creating…') : tr('Собрать итоговое видео', 'Create final video')),
      ),
      if (busy) ...[const SizedBox(height: 12), LinearProgressIndicator(value: progress), const SizedBox(height: 8), Text(status)],
      if (error != null) ...[const SizedBox(height: 12), SelectableText(error!, style: const TextStyle(color: Colors.redAccent))],
      if (outputPath != null) ...[
        const SizedBox(height: 16),
        Card(child: ListTile(leading: const Icon(Icons.check_circle, color: Colors.green), title: Text(tr('Видео готово', 'Video ready')), subtitle: SelectableText(outputPath!), trailing: IconButton(onPressed: saveOutput, icon: const Icon(Icons.save_alt)))),
      ],
      const SizedBox(height: 16),
      Text(tr('1080×1920: основной ролик сверху, случайный расслабляющий ролик снизу. Кадр обрезается по центру только по ширине, высота сохраняется. Субтитры — на стыке половин.', '1080×1920: main video on top, random relaxing video below. Center crop is horizontal only; full height is preserved. Subtitles are centered on the seam.'), style: const TextStyle(color: Colors.white38, fontSize: 12)),
    ]),
  );
}
