import 'package:flutter/material.dart';

import 'ai/gateway_settings_screen.dart';
import 'app_locale.dart';
import 'projects/projects.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLocale.load();
  runApp(const ClipForgeApp());
}

class ClipForgeApp extends StatelessWidget {
  const ClipForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppLocale.isRussian,
      builder: (context, isRussian, _) => MaterialApp(
      title: 'ClipForge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9B7BFF),
          brightness: Brightness.dark,
          surface: const Color(0xFF111116),
        ),
        scaffoldBackgroundColor: const Color(0xFF0B0B0F),
        cardTheme: CardThemeData(
          color: const Color(0xFF17171F),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF292934)),
          ),
        ),
      ),
      home: const HomeScreen(),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ClipForgeProject> _projects = [];
  bool _loadingProjects = true;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  Future<void> _loadProjects() async {
    try {
      final projects = await ProjectRepository().list();
      if (mounted) setState(() => _projects = projects);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocale.text('Не удалось загрузить проекты.', 'Could not load projects.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingProjects = false);
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const GatewaySettingsScreen()),
    );
  }

  Future<void> _createProject(ClipForgeMode mode) async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => ProjectCreationScreen(mode: mode)),
    );
    if (created == true) await _loadProjects();
  }

  Future<void> _openProject(ClipForgeProject project) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ProjectDetailsScreen(project: project)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _TopBar(onSettings: _openSettings),
                  const SizedBox(height: 34),
                  Text(
                    AppLocale.text('Превращайте записи\nв короткие ролики.', 'Turn recordings into\nshort-form videos.'),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.08,
                          letterSpacing: -1,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppLocale.text('Выберите режим монтажа, чтобы начать.', 'Choose an editing mode to get started.'),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.white60,
                        ),
                  ),
                  const SizedBox(height: 28),
                  _ModeCard(
                    icon: Icons.videocam_rounded,
                    title: AppLocale.text('Оригинальный контент', 'Original Content'),
                    description:
                        AppLocale.text('Сохраните исходный геймплей или видео. Разместите веб-камеру, добавьте субтитры и соберите вертикальный ролик.', 'Keep the original gameplay or footage. Arrange the webcam, add subtitles, and build a vertical edit.'),
                    accent: const Color(0xFF9B7BFF),
                    tag: AppLocale.text('ИСХОДНОЕ ВИДЕО', 'SOURCE VIDEO'),
                    onTap: () => _createProject(ClipForgeMode.original),
                  ),
                  const SizedBox(height: 14),
                  _ModeCard(
                    icon: Icons.spa_rounded,
                    title: AppLocale.text('Расслабляющий фон', 'Relaxing Background'),
                    description:
                        AppLocale.text('Совместите говорящего с приятными или игровыми фрагментами, подобранными по смыслу речи.', 'Pair the speaker with satisfying or gameplay clips selected to match what is being said.'),
                    accent: const Color(0xFF55D6B0),
                    tag: AppLocale.text('УМНЫЙ ФОН', 'SMART BACKGROUND'),
                    onTap: () => _createProject(ClipForgeMode.relaxing),
                  ),
                  const SizedBox(height: 30),
                  _SectionHeader(
                    title: AppLocale.text('Ваши проекты', 'Your projects'),
                    subtitle: AppLocale.text('Импортированные видео и созданные проекты.', 'Imported videos and created projects.'),
                  ),
                  const SizedBox(height: 14),
                  if (_loadingProjects)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_projects.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          AppLocale.text('Пока нет проектов. Выберите режим выше и импортируйте видео.', 'No projects yet. Choose a mode above and import a video.'),
                          style: const TextStyle(color: Colors.white60),
                        ),
                      ),
                    )
                  else
                    ..._projects.map((project) => Card(
                      child: ListTile(
                        onTap: () => _openProject(project),
                        leading: const Icon(Icons.movie_outlined, color: Color(0xFFB39BFF)),
                        title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(project.sourceName, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.chevron_right_rounded),
                      ),
                    )),
                  const SizedBox(height: 26),
                  Center(
                    child: Text(
                      AppLocale.text('CLIPFORGE  •  РАННЯЯ РАЗРАБОТКА', 'CLIPFORGE  •  EARLY DEVELOPMENT'),
                      style: TextStyle(
                        color: Colors.white30,
                        fontSize: 10,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFB39BFF), Color(0xFF7657D8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(13),
          ),
          child: const Icon(Icons.content_cut_rounded, color: Colors.white),
        ),
        const SizedBox(width: 12),
        const Text(
          'ClipForge',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const Spacer(),
        IconButton(
          tooltip: AppLocale.text('Настройки ИИ', 'AI settings'),
          onPressed: onSettings,
          icon: const Icon(Icons.settings_outlined),
        ),
        IconButton(
          tooltip: AppLocale.text('Переключить язык', 'Switch language'),
          onPressed: AppLocale.toggle,
          icon: const Icon(Icons.language_rounded),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.accent,
    required this.tag,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final Color accent;
  final String tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: accent),
                  ),
                  const Spacer(),
                  Text(
                    tag,
                    style: TextStyle(
                      color: accent,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_outward_rounded,
                      size: 17, color: Colors.white54),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 7),
              Text(
                description,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
