import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:media_metadata/media_metadata.dart';
import '../media/audio_extraction_service.dart';
import '../app_locale.dart';

enum ClipForgeMode { original, relaxing }

class ClipForgeProject {
  const ClipForgeProject({required this.id, required this.name, required this.mode, required this.sourceName, required this.sourcePath, required this.createdAt});
  final String id, name, sourceName, sourcePath;
  final ClipForgeMode mode;
  final DateTime createdAt;
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'mode': mode.name, 'sourceName': sourceName, 'sourcePath': sourcePath, 'createdAt': createdAt.toIso8601String()};
  factory ClipForgeProject.fromJson(Map<String, dynamic> j) => ClipForgeProject(
    id: j['id'] as String, name: j['name'] as String,
    mode: ClipForgeMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => ClipForgeMode.original),
    sourceName: j['sourceName'] as String, sourcePath: j['sourcePath'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String));
}

class ProjectRepository {
  Future<Directory> _root() async {
    final app = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(app.path, 'ClipForge', 'projects'));
    await dir.create(recursive: true);
    return dir;
  }
  Future<List<ClipForgeProject>> list() async {
    final result = <ClipForgeProject>[];
    await for (final entity in (await _root()).list(followLinks: false)) {
      if (entity is! Directory) continue;
      final file = File(p.join(entity.path, 'project.json'));
      if (!await file.exists()) continue;
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) result.add(ClipForgeProject.fromJson(data));
      } on FormatException { /* Skip incomplete metadata. */ }
        on TypeError { /* Skip incompatible metadata. */ }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }
  Future<ClipForgeProject> create({required String name, required ClipForgeMode mode, required String sourcePath}) async {
    final source = File(sourcePath);
    if (!await source.exists()) throw const FileSystemException('Selected video does not exist.');
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final folder = Directory(p.join((await _root()).path, id));
    await folder.create(recursive: true);
    final sourceName = p.basename(sourcePath);
    final target = File(p.join(folder.path, 'source' + p.extension(sourceName)));
    try {
      await source.copy(target.path);
      final project = ClipForgeProject(
        id: id, name: name.trim().isEmpty ? p.basenameWithoutExtension(sourceName) : name.trim(),
        mode: mode, sourceName: sourceName, sourcePath: target.path, createdAt: DateTime.now());
      await File(p.join(folder.path, 'project.json')).writeAsString(jsonEncode(project.toJson()), flush: true);
      return project;
    } catch (_) {
      if (await folder.exists()) await folder.delete(recursive: true);
      rethrow;
    }
  }
}

class ProjectCreationScreen extends StatefulWidget {
  const ProjectCreationScreen({super.key, required this.mode});
  final ClipForgeMode mode;
  @override
  State<ProjectCreationScreen> createState() => _ProjectCreationScreenState();
}
class _ProjectCreationScreenState extends State<ProjectCreationScreen> {
  final _name = TextEditingController();
  String? _path, _fileName, _error;
  bool _busy = false;
  @override
  void dispose() { _name.dispose(); super.dispose(); }
  Future<void> _pick() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.video, allowMultiple: false);
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      if (file.path == null) throw StateError('File path unavailable');
      setState(() {
        _path = file.path; _fileName = file.name; _error = null;
        if (_name.text.trim().isEmpty) _name.text = p.basenameWithoutExtension(file.name);
      });
    } catch (e) {
      if (mounted) setState(() => _error = AppLocale.text('Не удалось выбрать видео: ' + e.runtimeType.toString(), 'Could not select video: ' + e.runtimeType.toString()));
    }
  }
  Future<void> _create() async {
    if (_path == null) { setState(() => _error = AppLocale.text('Сначала выберите видео.', 'Choose a video first.')); return; }
    setState(() { _busy = true; _error = null; });
    try {
      await ProjectRepository().create(name: _name.text, mode: widget.mode, sourcePath: _path!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = AppLocale.text('Ошибка создания: ' + e.runtimeType.toString(), 'Creation failed: ' + e.runtimeType.toString()));
    } finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final original = widget.mode == ClipForgeMode.original;
    return Scaffold(appBar: AppBar(title: Text(AppLocale.text('Новый проект', 'New project'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(original ? AppLocale.text('Оригинальный контент', 'Original Content') : AppLocale.text('Расслабляющий фон', 'Relaxing Background'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 22),
        Text(AppLocale.text('Название проекта', 'Project name'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(controller: _name, decoration: InputDecoration(hintText: AppLocale.text('Например, Лучшие моменты', 'For example, Best moments'), border: const OutlineInputBorder())),
        const SizedBox(height: 22),
        OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.video_file_outlined), label: Text(AppLocale.text('Выбрать видео на устройстве', 'Choose video from device'))),
        if (_fileName != null) ListTile(leading: const Icon(Icons.check_circle, color: Color(0xFF55D6B0)), title: Text(_fileName!, maxLines: 2, overflow: TextOverflow.ellipsis)),
        if (_error != null) Text(_error!, style: const TextStyle(color: Color(0xFFFF7777))),
        const SizedBox(height: 24),
        FilledButton.icon(onPressed: _busy ? null : _create, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add), label: Text(_busy ? AppLocale.text('Создание…', 'Creating…') : AppLocale.text('Создать проект', 'Create project'))),
        const SizedBox(height: 12),
        Text(AppLocale.text('Видео будет скопировано во внутреннюю папку проекта. Исходный файл не изменяется.', 'The video will be copied into the app project folder. The original file is not modified.'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ]));
  }
}

class ProjectDetailsScreen extends StatefulWidget {
  const ProjectDetailsScreen({super.key, required this.project});
  final ClipForgeProject project;

  @override
  State<ProjectDetailsScreen> createState() => _ProjectDetailsScreenState();
}

class _ProjectDetailsScreenState extends State<ProjectDetailsScreen> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _probing = true;
  Metadata? _metadata;
  int? _fileSize;
  String? _probeError;
  String? _error;
  bool _extractingAudio = false;
  AudioExtractionResult? _audioResult;
  String? _audioError;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.project.sourcePath));
    _initializeVideo();
    _probeMedia();
  }

  Future<void> _probeMedia() async {
    try {
      final file = File(widget.project.sourcePath);
      final size = await file.length();
      final metadata = await MediaMetadata.read(widget.project.sourcePath);
      if (!mounted) return;
      setState(() {
        _fileSize = size;
        _metadata = metadata;
        _probing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _probeError = error.runtimeType.toString();
        _probing = false;
      });
    }
  }

  String _formatBytes(int? bytes) {
    if (bytes == null) return '—';
    if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  Future<void> _extractAudio() async {
    setState(() {
      _extractingAudio = true;
      _audioError = null;
    });
    try {
      final result = await AudioExtractionService().extractSpeechAudio(
        sourceVideoPath: widget.project.sourcePath,
        projectDirectory: p.dirname(widget.project.sourcePath),
      );
      if (mounted) setState(() => _audioResult = result);
    } catch (error) {
      if (mounted) setState(() => _audioError = error.toString());
    } finally {
      if (mounted) setState(() => _extractingAudio = false);
    }
  }

  Future<void> _initializeVideo() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(true);
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppLocale.text(
          'Не удалось открыть видео. Возможно, файл повреждён или формат не поддерживается.',
          'Could not open this video. The file may be damaged or its format may be unsupported.',
        ));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '${duration.inMinutes}:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    return Scaffold(
      appBar: AppBar(title: Text(project.name)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              color: const Color(0xFF17171F),
              constraints: const BoxConstraints(minHeight: 190),
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline, size: 42, color: Colors.orangeAccent),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                        ],
                      ),
                    )
                  : !_ready
                      ? const SizedBox(
                          height: 210,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: _controller,
                          builder: (context, value, _) => Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AspectRatio(
                                aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                                child: VideoPlayer(_controller),
                              ),
                              VideoProgressIndicator(
                                _controller,
                                allowScrubbing: true,
                                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                child: Row(
                                  children: [
                                    IconButton(
                                      onPressed: () => value.isPlaying ? _controller.pause() : _controller.play(),
                                      icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                                    ),
                                    Text(
                                      '${_formatDuration(value.position)} / ${_formatDuration(value.duration)}',
                                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: AppLocale.text('Перезапустить', 'Restart'),
                                      onPressed: () => _controller.seekTo(Duration.zero),
                                      icon: const Icon(Icons.replay_rounded),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
            ),
          ),
          const SizedBox(height: 22),
          Text(AppLocale.text('Информация о видео', 'Video information'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          const SizedBox(height: 12),
          _InfoRow(label: AppLocale.text('Файл', 'File'), value: project.sourceName),
          if (_ready) ...[
            _InfoRow(
              label: AppLocale.text('Длительность', 'Duration'),
              value: _formatDuration(_controller.value.duration),
            ),
            _InfoRow(
              label: AppLocale.text('Разрешение', 'Resolution'),
              value: '${_controller.value.size.width.round()} × ${_controller.value.size.height.round()}',
            ),
            _InfoRow(
              label: AppLocale.text('Соотношение сторон', 'Aspect ratio'),
              value: _controller.value.aspectRatio.toStringAsFixed(2),
            ),
          ],
          _InfoRow(
            label: AppLocale.text('Размер файла', 'File size'),
            value: _formatBytes(_fileSize),
          ),
          if (_probing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            )
          else if (_probeError != null)
            Text(
              AppLocale.text('Не удалось прочитать все метаданные: ', 'Could not read all media metadata: ') + _probeError!,
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
            )
          else if (_metadata != null) ...[
            _InfoRow(
              label: 'FPS',
              value: _metadata!.frameRate == null ? '—' : _metadata!.frameRate!.toStringAsFixed(2),
            ),
            _InfoRow(
              label: AppLocale.text('Видеокодек', 'Video codec'),
              value: _metadata!.videoCodec ?? '—',
            ),
            _InfoRow(
              label: AppLocale.text('Видеобитрейт', 'Video bitrate'),
              value: _metadata!.videoBitrate == null ? '—' : '${(_metadata!.videoBitrate! / 1000000).toStringAsFixed(2)} Mbps',
            ),
            _InfoRow(
              label: AppLocale.text('Аудиодорожка', 'Audio track'),
              value: _metadata!.audioCodec == null
                  ? AppLocale.text('Не обнаружена', 'Not detected')
                  : _metadata!.audioCodec!,
            ),
            _InfoRow(
              label: AppLocale.text('Частота аудио', 'Audio sample rate'),
              value: _metadata!.sampleRate == null ? '—' : '${_metadata!.sampleRate} Hz',
            ),
            _InfoRow(
              label: AppLocale.text('Каналы', 'Audio channels'),
              value: _metadata!.audioChannels?.toString() ?? '—',
            ),
          ],
          _InfoRow(
            label: AppLocale.text('Режим', 'Mode'),
            value: project.mode == ClipForgeMode.original
                ? AppLocale.text('Оригинальный контент', 'Original Content')
                : AppLocale.text('Расслабляющий фон', 'Relaxing Background'),
          ),
          _InfoRow(
            label: AppLocale.text('Создан', 'Created'),
            value: MaterialLocalizations.of(context).formatShortDate(project.createdAt),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _extractingAudio ? null : _extractAudio,
            icon: _extractingAudio
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.graphic_eq_rounded),
            label: Text(_extractingAudio
                ? AppLocale.text('Извлечение аудио…', 'Extracting audio…')
                : AppLocale.text('Извлечь аудио для распознавания', 'Extract audio for transcription')),
          ),
          if (_audioResult != null) ...[
            const SizedBox(height: 8),
            _InfoRow(
              label: AppLocale.text('Аудиофайл', 'Audio file'),
              value: 'speech.wav · ${_formatBytes(_audioResult!.fileSizeBytes)}',
            ),
            _InfoRow(
              label: AppLocale.text('Формат', 'Format'),
              value: 'WAV · PCM 16-bit · 16 kHz · mono',
            ),
          ],
          if (_audioError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_audioError!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
            ),
          const SizedBox(height: 18),
          Text(
            AppLocale.text(
              'Следующий этап — распознавание речи и поиск интересных фрагментов.',
              'Speech extraction and highlight detection are next.',
            ),
            style: const TextStyle(color: Colors.white54, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 132,
          child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 13)),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}
