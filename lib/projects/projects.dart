import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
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

class ProjectDetailsScreen extends StatelessWidget {
  const ProjectDetailsScreen({super.key, required this.project});
  final ClipForgeProject project;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(project.name)),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Container(height: 180, decoration: BoxDecoration(color: const Color(0xFF17171F), borderRadius: BorderRadius.circular(18)), child: const Icon(Icons.video_file_outlined, size: 60, color: Color(0xFFB39BFF))),
      const SizedBox(height: 20),
      Text(AppLocale.text('Исходное видео', 'Source video'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      const SizedBox(height: 8), Text(project.sourceName),
      const SizedBox(height: 8),
      Text(AppLocale.text('Файл сохранён в папке проекта. Следующий этап добавит анализ видео и предпросмотр.', 'The file is stored in the project folder. Video analysis and preview are next.'), style: const TextStyle(color: Colors.white60, height: 1.5)),
    ]));
}
