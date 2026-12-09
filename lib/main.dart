import 'package:flutter/material.dart';

import 'ai/gateway_settings_screen.dart';
import 'app_locale.dart';
import 'projects/projects.dart';
import 'generator/satisfying_video_screen.dart';
import 'generator/minute_mix_screen.dart';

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
                    icon: Icons.auto_awesome_rounded,
                    title: AppLocale.text('Генератор залипательных видео', 'Satisfying video generator'),
                    description: AppLocale.text(
                      'Создавайте игровые анимации для нижней части Shorts: шарики, кольца, физика и яркие эффекты.',
                      'Create game-like animations for the bottom half of Shorts: balls, rings, physics and vivid effects.',
                    ),
                    accent: const Color(0xFF55D6B0),
                    tag: AppLocale.text('НОВАЯ ФУНКЦИЯ', 'NEW FEATURE'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const SatisfyingVideoScreen()),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ModeCard(
                    icon: Icons.splitscreen_rounded,
                    title: AppLocale.text('Минутные нарезки', 'Minute Mix'),
                    description: AppLocale.text(
                      'Режет длинное видео на минуты, добавляет случайные расслабляющие ролики снизу и автоматически накладывает субтитры.',
                      'Splits long videos into minutes, adds random relaxing clips below and burns in timed subtitles.',
                    ),
                    accent: const Color(0xFFB39BFF),
                    tag: AppLocale.text('АВТОМОНТАЖ', 'AUTO EDIT'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const MinuteMixScreen()),
                    ),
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
