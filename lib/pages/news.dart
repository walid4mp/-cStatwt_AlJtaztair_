import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/wilayas.dart';
import '../widgets/common.dart';

IconData newsCategoryIcon(String c) {
  switch (c) {
    case 'NATIONAL':
      return Icons.flag_rounded;
    case 'WILAYA':
      return Icons.location_city_rounded;
    case 'INTERNATIONAL':
      return Icons.public_rounded;
    case 'POLITICS':
      return Icons.account_balance_rounded;
    case 'ECONOMY':
      return Icons.trending_up_rounded;
    case 'SPORTS':
      return Icons.sports_soccer_rounded;
    case 'CULTURE':
      return Icons.theater_comedy_rounded;
    case 'TECH':
      return Icons.memory_rounded;
    case 'HEALTH':
      return Icons.health_and_safety_rounded;
    default:
      return Icons.article_rounded;
  }
}

String newsCategoryLabel(BuildContext c, String cat) => c.tr('news_cat_${cat.toLowerCase()}');

// ======================================================================== list
/// News feed with category chips and an optional wilaya filter. Embeddable (no Scaffold).
class NewsFeed extends StatefulWidget {
  final bool savedOnly;
  const NewsFeed({super.key, this.savedOnly = false});
  @override
  State<NewsFeed> createState() => _NewsFeedState();
}

class _NewsFeedState extends State<NewsFeed> {
  final List<NewsArticle> _items = [];
  final ScrollController _sc = ScrollController();
  String? _category;
  String? _wilaya;
  bool _loading = true;
  bool _loadingMore = false;
  bool _more = true;
  Object? _error;
  List<NewsArticle> _breaking = [];

  @override
  void initState() {
    super.initState();
    _sc.addListener(() {
      if (_sc.position.pixels > _sc.position.maxScrollExtent - 500) _loadMore();
    });
    _load();
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  String _path({String? before}) {
    if (widget.savedOnly) return '/me/saved-news';
    final q = <String>['limit=20'];
    if (_category != null) q.add('category=$_category');
    if (_wilaya != null) q.add('wilaya=${Uri.encodeComponent(_wilaya!)}');
    if (before != null) q.add('before=${Uri.encodeComponent(before)}');
    return '/news?${q.join('&')}';
  }

  Future<void> _load() async {
    setState(() { _loading = _items.isEmpty; _error = null; });
    try {
      final rows = asMapList(await api.get(_path())).map(NewsArticle.fromJson).toList();
      List<NewsArticle> breaking = const [];
      if (!widget.savedOnly && _category == null && _wilaya == null) {
        breaking = asMapList(await api.get('/news?breaking=1&limit=5')).map(NewsArticle.fromJson).toList();
      }
      if (!mounted) return;
      setState(() {
        _items..clear()..addAll(rows);
        _breaking = breaking;
        _more = !widget.savedOnly && rows.length >= 20;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_more || _items.isEmpty) return;
    final last = _items.last.publishedAt;
    if (last == null) return;
    setState(() => _loadingMore = true);
    try {
      final rows = asMapList(await api.get(_path(before: last.toUtc().toIso8601String()))).map(NewsArticle.fromJson).toList();
      if (mounted) setState(() { _items.addAll(rows); _more = rows.length >= 20; });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _setCategory(String? c) {
    if (_category == c) return;
    setState(() { _category = c; _items.clear(); });
    _load();
  }

  Future<void> _pickWilaya() async {
    final w = await pickWilaya(context, current: _wilaya, allowAll: true);
    if (w == null || !mounted) return;
    setState(() { _wilaya = w.isEmpty ? null : w; _items.clear(); });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final filters = widget.savedOnly
        ? const SizedBox.shrink()
        : SizedBox(
            height: 52,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ActionChip(
                  avatar: Icon(Icons.place_rounded, size: 18, color: _wilaya == null ? null : kGreen),
                  label: Text(_wilaya == null ? context.tr('all_wilayas') : wilayaDisplay(_wilaya, context.lang)),
                  onPressed: _pickWilaya,
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(label: Text(context.tr('all')), selected: _category == null, onSelected: (_) => _setCategory(null)),
              ),
              for (final c in kNewsCategories)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    avatar: Icon(newsCategoryIcon(c), size: 17),
                    label: Text(newsCategoryLabel(context, c)),
                    selected: _category == c,
                    onSelected: (_) => _setCategory(c),
                  ),
                ),
            ]),
          );

    Widget body;
    if (_loading) {
      body = const FeedSkeleton();
    } else if (_error != null && _items.isEmpty) {
      body = ErrorState(error: _error!, onRetry: _load);
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: _items.isEmpty
            ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                const SizedBox(height: 40),
                EmptyState(
                  icon: widget.savedOnly ? Icons.bookmark_border_rounded : Icons.newspaper_rounded,
                  title: context.tr(widget.savedOnly ? 'no_saved_news' : 'no_news'),
                  subtitle: widget.savedOnly ? null : context.tr('no_news_sub'),
                ),
              ])
            : ListView.separated(
                controller: _sc,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 100),
                itemCount: _items.length + (_breaking.isNotEmpty ? 1 : 0) + (_loadingMore ? 1 : 0),
                separatorBuilder: (_, i) => const SizedBox(height: 12),
                itemBuilder: (_, i) {
                  if (_breaking.isNotEmpty) {
                    if (i == 0) return BreakingTicker(items: _breaking);
                    i--;
                  }
                  if (i >= _items.length) return const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 2)));
                  final n = _items[i];
                  return i == 0 && !widget.savedOnly && n.imageUrl != null ? NewsHeroCard(article: n) : NewsCard(article: n);
                },
              ),
      );
    }
    return Column(children: [filters, Expanded(child: body)]);
  }
}

void openNews(BuildContext context, NewsArticle n) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => NewsDetailPage(article: n)));
}

class BreakingTicker extends StatelessWidget {
  final List<NewsArticle> items;
  const BreakingTicker({super.key, required this.items});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFB3121A), kRed]),
        borderRadius: BorderRadius.circular(AppTokens.radiusL),
        boxShadow: [BoxShadow(color: kRed.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _LiveDot(),
          const SizedBox(width: 8),
          Text(context.tr('breaking'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
        ]),
        const SizedBox(height: 4),
        for (final n in items)
          InkWell(
            onTap: () => openNews(context, n),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 7), child: Icon(Icons.circle, size: 6, color: Colors.white70)),
                const SizedBox(width: 8),
                Expanded(child: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.4))),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 0.3, end: 1).animate(_a),
        child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
      );
}

class _NewsMeta extends StatelessWidget {
  final NewsArticle n;
  final Color? color;
  const _NewsMeta(this.n, {this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Text(
      [n.sourceName, timeAgo(context, n.publishedAt), if (n.wilaya != null) wilayaDisplay(n.wilaya, context.lang)].join(' • '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  final String category;
  final bool breaking;
  final bool onImage;
  const _CategoryPill(this.category, {this.breaking = false, this.onImage = false});
  @override
  Widget build(BuildContext context) {
    final bg = breaking ? kRed : (onImage ? Colors.white.withValues(alpha: 0.9) : kGreen.withValues(alpha: 0.12));
    final fg = breaking ? Colors.white : kGreen;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(breaking ? Icons.bolt_rounded : newsCategoryIcon(category), size: 14, color: fg),
        const SizedBox(width: 4),
        Text(breaking ? context.tr('breaking') : newsCategoryLabel(context, category), style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class NewsHeroCard extends StatelessWidget {
  final NewsArticle article;
  const NewsHeroCard({super.key, required this.article});
  @override
  Widget build(BuildContext context) {
    final n = article;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.radiusL),
      child: InkWell(
        onTap: () => openNews(context, n),
        child: SizedBox(
          height: 240,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(n.imageUrl!, height: 240),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xDD000000)], stops: [0.35, 1]))),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                _CategoryPill(n.category, breaking: n.breaking, onImage: true),
                const SizedBox(height: 8),
                Text(n.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900, height: 1.35)),
                const SizedBox(height: 6),
                _NewsMeta(n, color: Colors.white70),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class NewsCard extends StatelessWidget {
  final NewsArticle article;
  const NewsCard({super.key, required this.article});
  @override
  Widget build(BuildContext context) {
    final n = article;
    return Card(
      child: InkWell(
        onTap: () => openNews(context, n),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _CategoryPill(n.category, breaking: n.breaking),
                const SizedBox(height: 8),
                Text(n.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, height: 1.4)),
                const SizedBox(height: 6),
                _NewsMeta(n),
              ]),
            ),
            if (n.imageUrl != null) ...[
              const SizedBox(width: 12),
              NetImage(n.imageUrl!, width: 96, height: 96, radius: 14),
            ],
          ]),
        ),
      ),
    );
  }
}

// ======================================================================== detail
class NewsDetailPage extends StatefulWidget {
  final NewsArticle? article;
  final String? articleId;
  const NewsDetailPage({super.key, this.article, this.articleId});
  @override
  State<NewsDetailPage> createState() => _NewsDetailPageState();
}

class _NewsDetailPageState extends State<NewsDetailPage> {
  NewsArticle? _n;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _n = widget.article;
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await api.getMap('/news/${widget.article?.id ?? widget.articleId}');
      if (mounted) setState(() { _n = NewsArticle.fromJson(d); _error = null; });
    } catch (e) {
      if (mounted && _n == null) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    final n = _n;
    if (n == null) return;
    final prev = n.savedByMe;
    setState(() => n.savedByMe = !prev);
    try {
      final d = await api.post('/news/${n.id}/save');
      if (mounted && d is Map) {
        setState(() => n.savedByMe = d['saved'] == true);
        toast(context, context.tr(n.savedByMe ? 'saved' : 'unsaved'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => n.savedByMe = prev);
        toast(context, errMsg(e), error: true);
      }
    }
  }

  Future<void> _flag() async {
    final reason = await promptDialog(context, title: context.tr('report_content'), hint: context.tr('reason_hint'), allowEmpty: true);
    if (reason == null || !mounted) return;
    try {
      await api.post('/flags', {'targetType': 'NEWS', 'targetId': _n!.id, 'reason': reason});
      if (mounted) toast(context, context.tr('flag_sent'));
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _n;
    final cs = Theme.of(context).colorScheme;
    if (n == null) {
      return Scaffold(appBar: AppBar(), body: _error != null ? ErrorState(error: _error!, onRetry: _load) : const LoadingView());
    }
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: n.imageUrl != null ? 280 : 0,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          flexibleSpace: n.imageUrl == null
              ? null
              : FlexibleSpaceBar(background: GestureDetector(onTap: () => openImage(context, [n.imageUrl!]), child: NetImage(n.imageUrl!, height: 280))),
          actions: [
            IconButton(tooltip: context.tr('save'), onPressed: _save, icon: Icon(n.savedByMe ? Icons.bookmark_rounded : Icons.bookmark_border_rounded)),
            IconButton(tooltip: context.tr('share'), onPressed: () => shareLink(context, '/n/${n.id}', title: n.title), icon: const Icon(Icons.ios_share_rounded)),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'copy') copyLink(context, '/n/${n.id}');
                if (v == 'flag') _flag();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'copy', child: Text(context.tr('copy_link'))),
                PopupMenuItem(value: 'flag', child: Text(context.tr('report_content'))),
              ],
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
          sliver: SliverList.list(children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              _CategoryPill(n.category, breaking: false),
              if (n.breaking) _CategoryPill(n.category, breaking: true),
            ]),
            const SizedBox(height: 12),
            Text(n.title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, height: 1.4)),
            const SizedBox(height: 12),
            // Source attribution is always visible.
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(AppTokens.radiusM)),
              child: Row(children: [
                Icon(Icons.verified_outlined, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${context.tr('news_source')}: ${n.sourceName}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      [fmtDateTime(n.publishedAt), if (n.wilaya != null) wilayaDisplay(n.wilaya, context.lang), context.tr('views_n', {'n': '${n.views}'})].join(' • '),
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ]),
                ),
                if (n.sourceUrl != null && n.sourceUrl!.isNotEmpty)
                  IconButton(
                    tooltip: context.tr('open_source'),
                    onPressed: () => launchUrl(Uri.parse(n.sourceUrl!), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded),
                  ),
              ]),
            ),
            if (n.summary != null && n.summary!.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(n.summary!, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, height: 1.6, color: cs.onSurface.withValues(alpha: 0.85))),
            ],
            if (n.videoUrl != null && n.videoUrl!.isNotEmpty) ...[
              const SizedBox(height: 16),
              ClipRRect(borderRadius: BorderRadius.circular(AppTokens.radiusM), child: VideoBox(url: n.videoUrl!)),
            ],
            const SizedBox(height: 16),
            SelectableText(n.body, style: const TextStyle(fontSize: 16, height: 1.8)),
          ]),
        ),
      ]),
    );
  }
}

class SavedNewsPage extends StatelessWidget {
  const SavedNewsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(context.tr('saved_news'))), body: const NewsFeed(savedOnly: true));
}
