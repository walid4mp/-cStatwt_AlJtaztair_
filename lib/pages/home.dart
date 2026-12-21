import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/header.dart';
import 'lostfound.dart';
import 'news.dart';
import 'posts.dart';
import 'reports.dart';
import 'stories.dart';
import 'videos.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _push(Widget page) async {
    final r = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => page));
    if (r == true) bumpContent();
  }

  Widget _quickActions() => SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          _Quick(icon: Icons.add_alert_rounded, color: kRed, label: context.tr('new_report'), onTap: () => _push(const CreateReportPage())),
          _Quick(icon: Icons.edit_note_rounded, color: kGreen, label: context.tr('new_post'), onTap: () => _push(const CreatePostPage())),
          _Quick(icon: Icons.play_circle_fill_rounded, color: const Color(0xFF7B1FA2), label: context.tr('videos'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VideosPage()))),
          _Quick(icon: Icons.manage_search_rounded, color: const Color(0xFF00838F), label: context.tr('lost_found'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LostFoundPage()))),
          _Quick(icon: Icons.bookmark_rounded, color: const Color(0xFFEF6C00), label: context.tr('saved_posts'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SavedPostsPage()))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final feedHeader = Column(mainAxisSize: MainAxisSize.min, children: [const StoriesBar(), _quickActions(), const SizedBox(height: 8)]);
    return Column(children: [
      TopHeader(title: context.tr('app_name'), subtitle: context.tr('tagline_short')),
      ListenableBuilder(
        listenable: Session.I,
        builder: (context, _) {
          final s = Session.I.settings;
          if (s.announcement.isEmpty) return const SizedBox.shrink();
          final color = s.announcementLevel == 'critical' ? kRed : (s.announcementLevel == 'warning' ? const Color(0xFFEF6C00) : const Color(0xFF1565C0));
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(AppTokens.radiusM), border: Border.all(color: color.withValues(alpha: 0.35))),
            child: Row(children: [
              Icon(Icons.campaign_rounded, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(s.announcement, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4))),
            ]),
          );
        },
      ),
      SizedBox(
        height: 44,
        child: TabBar(
          controller: _tabs,
          isScrollable: true,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          labelPadding: const EdgeInsets.symmetric(horizontal: 18),
          tabs: [
            Tab(text: context.tr('tab_for_you')),
            Tab(text: context.tr('tab_following')),
            Tab(text: context.tr('tab_news')),
            Tab(text: context.tr('tab_reports')),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: TabBarView(controller: _tabs, children: [
          _KeepAlive(child: PostsFeed(key: const ValueKey('home_all'), scope: 'all', header: feedHeader, showAds: true)),
          _KeepAlive(child: PostsFeed(key: const ValueKey('home_following'), scope: 'following', header: const StoriesBar())),
          const _KeepAlive(child: NewsFeed()),
          const _KeepAlive(child: ReportsList(key: ValueKey('home_reports'))),
        ]),
      ),
    ]);
  }
}

class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});
  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _Quick extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  const _Quick({required this.icon, required this.color, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: cs.surface,
        shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 14, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.13), shape: BoxShape.circle),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      ),
    );
  }
}
