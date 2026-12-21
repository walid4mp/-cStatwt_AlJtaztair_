import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/wilayas.dart';
import '../../widgets/common.dart';
import '../../widgets/media_picker.dart';
import '../news.dart';
import '../posts.dart';

// ======================================================================== news
/// Staff news desk: every article must name its real source (enforced server-side too).
class AdminNewsTab extends StatefulWidget {
  const AdminNewsTab({super.key});
  @override
  State<AdminNewsTab> createState() => _AdminNewsTabState();
}

class _AdminNewsTabState extends State<AdminNewsTab> {
  List<NewsArticle> _rows = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = asMapList(await api.get('/admin/news?limit=100')).map(NewsArticle.fromJson).toList();
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _edit([NewsArticle? a]) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewsEditorPage(article: a)));
    if (changed == true) _load();
  }

  Future<void> _togglePublished(NewsArticle a) async {
    try {
      await api.multipart('PATCH', '/admin/news/${a.id}', fields: {'published': '${!a.published}'});
      _load();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  Future<void> _delete(NewsArticle a) async {
    final ok = await confirmDialog(context, title: context.tr('delete'), message: a.title, confirmLabel: context.tr('delete'), danger: true);
    if (!ok) return;
    try {
      await api.delete('/admin/news/${a.id}');
      if (mounted) setState(() => _rows.removeWhere((x) => x.id == a.id));
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: Text(context.tr('adm_new_article'))),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : _rows.isEmpty
                  ? EmptyState(icon: Icons.newspaper_rounded, title: context.tr('no_news'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                        itemCount: _rows.length,
                        itemBuilder: (_, i) {
                          final a = _rows[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: a.imageUrl != null
                                  ? NetImage(a.imageUrl!, width: 56, height: 56, radius: 10)
                                  : CircleAvatar(child: Icon(newsCategoryIcon(a.category))),
                              title: Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                [
                                  newsCategoryLabel(context, a.category),
                                  a.sourceName,
                                  if (a.breaking) context.tr('breaking'),
                                  if (!a.published) context.tr('adm_draft'),
                                  context.tr('views_n', {'n': '${a.views}'}),
                                ].join(' • '),
                                style: TextStyle(color: a.published ? cs.onSurfaceVariant : kRed, fontSize: 12),
                              ),
                              onTap: () => _edit(a),
                              trailing: PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'view') Navigator.push(context, MaterialPageRoute(builder: (_) => NewsDetailPage(article: a)));
                                  if (v == 'pub') _togglePublished(a);
                                  if (v == 'del') _delete(a);
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(value: 'view', child: Text(context.tr('adm_preview'))),
                                  PopupMenuItem(value: 'pub', child: Text(context.tr(a.published ? 'adm_unpublish' : 'adm_publish'))),
                                  PopupMenuItem(value: 'del', child: Text(context.tr('delete'), style: const TextStyle(color: kRed))),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

class NewsEditorPage extends StatefulWidget {
  final NewsArticle? article;
  const NewsEditorPage({super.key, this.article});
  @override
  State<NewsEditorPage> createState() => _NewsEditorPageState();
}

class _NewsEditorPageState extends State<NewsEditorPage> {
  late final _title = TextEditingController(text: widget.article?.title ?? '');
  late final _summary = TextEditingController(text: widget.article?.summary ?? '');
  late final _body = TextEditingController(text: widget.article?.body ?? '');
  late final _source = TextEditingController(text: widget.article?.sourceName ?? '');
  late final _sourceUrl = TextEditingController(text: widget.article?.sourceUrl ?? '');
  late String _category = widget.article?.category ?? 'NATIONAL';
  late String? _wilaya = widget.article?.wilaya;
  late bool _breaking = widget.article?.breaking ?? false;
  late bool _published = widget.article?.published ?? true;
  bool _notify = false;
  PickedMedia? _media;
  bool _removeImage = false;
  bool _removeVideo = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _summary, _body, _source, _sourceUrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      toast(context, context.tr('err_MISSING_FIELDS'), error: true);
      return;
    }
    if (_source.text.trim().isEmpty) {
      toast(context, context.tr('err_SOURCE_REQUIRED'), error: true);
      return;
    }
    if (_category == 'WILAYA' && (_wilaya ?? '').isEmpty) {
      toast(context, context.tr('adm_wilaya_required'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final a = widget.article;
      final fields = <String, String>{
        'title': _title.text.trim(),
        'summary': _summary.text.trim(),
        'body': _body.text.trim(),
        'sourceName': _source.text.trim(),
        'sourceUrl': _sourceUrl.text.trim(),
        'category': _category,
        'wilaya': _wilaya ?? '',
        'breaking': '$_breaking',
        'published': '$_published',
        if (_notify) 'notify': 'true',
        if (_removeImage) 'removeImage': 'true',
        if (_removeVideo) 'removeVideo': 'true',
      };
      final files = [if (_media != null) UploadFile(_media!.isVideo ? 'video' : 'image', _media!.path)];
      final d = a == null
          ? await api.multipart('POST', '/admin/news', fields: fields, files: files)
          : await api.multipart('PATCH', '/admin/news/${a.id}', fields: fields, files: files);
      if (!mounted) return;
      final notified = d is Map ? (d['notified'] as num?)?.toInt() ?? 0 : 0;
      toast(context, notified > 0 ? context.tr('adm_news_notified', {'n': '$notified'}) : context.tr('saved_changes'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.article;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(a == null ? 'adm_new_article' : 'adm_edit_article')),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton(onPressed: _busy ? null : _save, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(context.tr('save'))),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _title, maxLength: 200, decoration: InputDecoration(labelText: context.tr('adm_news_title'))),
        const SizedBox(height: 8),
        TextField(controller: _summary, maxLength: 600, maxLines: 3, minLines: 1, decoration: InputDecoration(labelText: context.tr('adm_news_summary'))),
        const SizedBox(height: 8),
        TextField(controller: _body, maxLines: 12, minLines: 5, decoration: InputDecoration(labelText: context.tr('adm_news_body'), alignLabelWithHint: true)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.verified_rounded, color: cs.primary, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(context.tr('adm_source_note'), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant))),
            ]),
            const SizedBox(height: 10),
            TextField(controller: _source, maxLength: 120, decoration: InputDecoration(labelText: '${context.tr('news_source')} *')),
            TextField(controller: _sourceUrl, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: context.tr('adm_source_url'), hintText: 'https://')),
          ]),
        ),
        const SizedBox(height: 16),
        Text(context.tr('adm_category'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in kNewsCategories)
            ChoiceChip(
              avatar: Icon(newsCategoryIcon(c), size: 18),
              label: Text(newsCategoryLabel(context, c)),
              selected: _category == c,
              onSelected: (_) => setState(() => _category = c),
            ),
        ]),
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.place_rounded),
          title: Text(context.tr('wilaya')),
          subtitle: Text((_wilaya ?? '').isEmpty ? context.tr('all_wilayas') : wilayaDisplay(_wilaya, context.lang)),
          trailing: const Icon(Icons.expand_more_rounded),
          onTap: () async {
            final w = await pickWilaya(context, current: _wilaya, allowAll: true);
            if (w != null) setState(() => _wilaya = w.isEmpty ? null : w);
          },
        ),
        const Divider(),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _breaking, title: Text(context.tr('breaking')), secondary: const Icon(Icons.bolt_rounded, color: kRed), onChanged: (v) => setState(() => _breaking = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _published, title: Text(context.tr('adm_publish')), secondary: const Icon(Icons.public_rounded), onChanged: (v) => setState(() => _published = v)),
        if (_breaking && _published)
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _notify, title: Text(context.tr('adm_notify_all')), subtitle: Text(context.tr('adm_notify_all_sub')), onChanged: (v) => setState(() => _notify = v == true)),
        const Divider(),
        Text(context.tr('adm_media'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (_media != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(_media!.isVideo ? Icons.videocam_rounded : Icons.image_rounded),
            title: Text(_media!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _media = null)),
          )
        else ...[
          if (a?.imageUrl != null && !_removeImage)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: NetImage(a!.imageUrl!, width: 48, height: 48, radius: 8),
              title: Text(context.tr('photo')),
              trailing: IconButton(tooltip: context.tr('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => _removeImage = true)),
            ),
          if (a?.videoUrl != null && !_removeVideo)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.videocam_rounded),
              title: Text(context.tr('video')),
              trailing: IconButton(tooltip: context.tr('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => _removeVideo = true)),
            ),
        ],
        OutlinedButton.icon(
          onPressed: () async {
            final m = await pickMediaSheet(context);
            if (m != null) setState(() => _media = m);
          },
          icon: const Icon(Icons.add_photo_alternate_rounded),
          label: Text(context.tr('add_media')),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }
}

// ======================================================================== ads
class AdminAdsTab extends StatefulWidget {
  const AdminAdsTab({super.key});
  @override
  State<AdminAdsTab> createState() => _AdminAdsTabState();
}

class _AdminAdsTabState extends State<AdminAdsTab> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Object? _error;

  bool get _canEdit => Session.I.user?.isAdmin == true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = asMapList(await api.get('/admin/ads'));
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _edit([Map<String, dynamic>? ad]) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => AdEditorPage(ad: ad)));
    if (changed == true) _load();
  }

  Future<void> _toggle(Map<String, dynamic> ad) async {
    try {
      await api.multipart('PATCH', '/admin/ads/${ad['id']}', fields: {'active': '${ad['active'] != true}'});
      _load();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> ad) async {
    final ok = await confirmDialog(context, title: context.tr('delete'), message: '${ad['title']}', confirmLabel: context.tr('delete'), danger: true);
    if (!ok) return;
    try {
      await api.delete('/admin/ads/${ad['id']}');
      _load();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: _canEdit ? FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: Text(context.tr('adm_new_ad'))) : null,
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : _rows.isEmpty
                  ? EmptyState(icon: Icons.campaign_rounded, title: context.tr('adm_no_ads'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                        itemCount: _rows.length,
                        itemBuilder: (_, i) {
                          final ad = _rows[i];
                          final active = ad['active'] == true;
                          final img = ad['imageUrl']?.toString();
                          final imp = (ad['impressions'] as num?)?.toInt() ?? 0;
                          final clk = (ad['clicks'] as num?)?.toInt() ?? 0;
                          final ctr = imp == 0 ? '0' : (clk * 100 / imp).toStringAsFixed(1);
                          final w = ad['wilaya']?.toString();
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: img != null ? NetImage(img, width: 56, height: 56, radius: 10) : const CircleAvatar(child: Icon(Icons.campaign_rounded)),
                              title: Text('${ad['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                [
                                  context.tr('adm_placement_${(ad['placement'] ?? 'FEED').toString().toLowerCase()}'),
                                  (w ?? '').isEmpty ? context.tr('all_wilayas') : wilayaDisplay(w, context.lang),
                                  context.tr('adm_ad_stats', {'i': '$imp', 'c': '$clk', 'r': ctr}),
                                ].join(' • '),
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                              ),
                              onTap: _canEdit ? () => _edit(ad) : null,
                              trailing: _canEdit
                                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                                      Switch(value: active, onChanged: (_) => _toggle(ad)),
                                      IconButton(tooltip: context.tr('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(ad)),
                                    ])
                                  : Icon(active ? Icons.check_circle_rounded : Icons.pause_circle_rounded, color: active ? kGreen : cs.outline),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

class AdEditorPage extends StatefulWidget {
  final Map<String, dynamic>? ad;
  const AdEditorPage({super.key, this.ad});
  @override
  State<AdEditorPage> createState() => _AdEditorPageState();
}

class _AdEditorPageState extends State<AdEditorPage> {
  late final _title = TextEditingController(text: widget.ad?['title']?.toString() ?? '');
  late final _body = TextEditingController(text: widget.ad?['body']?.toString() ?? '');
  late final _advertiser = TextEditingController(text: widget.ad?['advertiser']?.toString() ?? '');
  late final _link = TextEditingController(text: widget.ad?['linkUrl']?.toString() ?? '');
  late String _placement = widget.ad?['placement']?.toString() ?? 'FEED';
  late String? _wilaya = widget.ad?['wilaya']?.toString();
  late bool _active = widget.ad?['active'] != false;
  late DateTime? _startsAt = DateTime.tryParse(widget.ad?['startsAt']?.toString() ?? '')?.toLocal();
  late DateTime? _endsAt = DateTime.tryParse(widget.ad?['endsAt']?.toString() ?? '')?.toLocal();
  PickedMedia? _image;
  bool _removeImage = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _body, _advertiser, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pickDate(DateTime? current) async {
    final now = DateTime.now();
    return showDatePicker(context: context, initialDate: current ?? now, firstDate: now.subtract(const Duration(days: 365)), lastDate: now.add(const Duration(days: 730)));
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      toast(context, context.tr('err_MISSING_FIELDS'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final fields = <String, String>{
        'title': _title.text.trim(),
        'body': _body.text.trim(),
        'advertiser': _advertiser.text.trim(),
        'linkUrl': _link.text.trim(),
        'placement': _placement,
        'wilaya': _wilaya ?? '',
        'active': '$_active',
        'startsAt': _startsAt?.toUtc().toIso8601String() ?? '',
        'endsAt': _endsAt?.toUtc().toIso8601String() ?? '',
        if (_removeImage) 'removeImage': 'true',
      };
      final files = [if (_image != null) UploadFile('image', _image!.path)];
      final id = widget.ad?['id'];
      if (id == null) {
        await api.multipart('POST', '/admin/ads', fields: fields, files: files);
      } else {
        await api.multipart('PATCH', '/admin/ads/$id', fields: fields, files: files);
      }
      if (!mounted) return;
      toast(context, context.tr('saved_changes'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingImg = widget.ad?['imageUrl']?.toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(widget.ad == null ? 'adm_new_ad' : 'adm_edit_ad')),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton(onPressed: _busy ? null : _save, child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(context.tr('save'))),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _title, maxLength: 120, decoration: InputDecoration(labelText: context.tr('adm_ad_title'))),
        TextField(controller: _body, maxLength: 500, maxLines: 3, minLines: 1, decoration: InputDecoration(labelText: context.tr('adm_ad_body'))),
        TextField(controller: _advertiser, maxLength: 120, decoration: InputDecoration(labelText: context.tr('adm_advertiser'))),
        TextField(controller: _link, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: context.tr('adm_ad_link'), hintText: 'https://')),
        const SizedBox(height: 16),
        Text(context.tr('adm_placement'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final p in const ['FEED', 'NEWS', 'BANNER'])
            ChoiceChip(label: Text(context.tr('adm_placement_${p.toLowerCase()}')), selected: _placement == p, onSelected: (_) => setState(() => _placement = p)),
        ]),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.place_rounded),
          title: Text(context.tr('adm_target_wilaya')),
          subtitle: Text((_wilaya ?? '').isEmpty ? context.tr('all_wilayas') : wilayaDisplay(_wilaya, context.lang)),
          onTap: () async {
            final w = await pickWilaya(context, current: _wilaya, allowAll: true);
            if (w != null) setState(() => _wilaya = w.isEmpty ? null : w);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_available_rounded),
          title: Text(context.tr('adm_starts_at')),
          subtitle: Text(_startsAt == null ? context.tr('adm_now') : fmtDateTime(_startsAt)),
          trailing: _startsAt == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _startsAt = null)),
          onTap: () async {
            final d = await _pickDate(_startsAt);
            if (d != null) setState(() => _startsAt = d);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_busy_rounded),
          title: Text(context.tr('adm_ends_at')),
          subtitle: Text(_endsAt == null ? context.tr('adm_no_end') : fmtDateTime(_endsAt)),
          trailing: _endsAt == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _endsAt = null)),
          onTap: () async {
            final d = await _pickDate(_endsAt);
            if (d != null) setState(() => _endsAt = DateTime(d.year, d.month, d.day, 23, 59));
          },
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _active, title: Text(context.tr('adm_active')), onChanged: (v) => setState(() => _active = v)),
        const Divider(),
        if (_image != null)
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.image_rounded), title: Text(_image!.name), trailing: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _image = null)))
        else if (existingImg != null && !_removeImage)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: NetImage(existingImg, width: 48, height: 48, radius: 8),
            title: Text(context.tr('photo')),
            trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => _removeImage = true)),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            final m = await pickMediaSheet(context, allowVideo: false);
            if (m != null) setState(() => _image = m);
          },
          icon: const Icon(Icons.add_photo_alternate_rounded),
          label: Text(context.tr('choose_photo')),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }
}

// ======================================================================== comments moderation
class AdminCommentsTab extends StatefulWidget {
  const AdminCommentsTab({super.key});
  @override
  State<AdminCommentsTab> createState() => _AdminCommentsTabState();
}

class _AdminCommentsTabState extends State<AdminCommentsTab> {
  final _q = TextEditingController();
  final _deb = Debouncer();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _deb.dispose();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final q = _q.text.trim();
      final rows = asMapList(await api.get('/admin/comments?limit=80${q.isEmpty ? '' : '&q=${Uri.encodeComponent(q)}'}'));
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    final ok = await confirmDialog(context, title: context.tr('delete_comment'), message: '${c['body'] ?? ''}', confirmLabel: context.tr('delete'), danger: true);
    if (!ok) return;
    try {
      await api.delete('/comments/${c['id']}');
      if (mounted) setState(() => _rows.removeWhere((x) => x['id'] == c['id']));
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: TextField(
          controller: _q,
          onChanged: (_) => _deb.run(_load),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('adm_search_comments'), isDense: true),
        ),
      ),
      Expanded(
        child: _loading
            ? const LoadingView()
            : _error != null
                ? ErrorState(error: _error!, onRetry: _load)
                : _rows.isEmpty
                    ? EmptyState(icon: Icons.mode_comment_outlined, title: context.tr('no_comments'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                          itemCount: _rows.length,
                          itemBuilder: (_, i) {
                            final c = _rows[i];
                            final u = AppUser.maybe(c['user']);
                            final post = c['post'] is Map ? Map<String, dynamic>.from(c['post'] as Map) : null;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: AppAvatar(url: u?.avatarUrl, name: u?.name ?? '?'),
                                title: Text('${c['body'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  '${u?.name ?? ''} • ${timeAgo(context, DateTime.tryParse('${c['createdAt']}')?.toLocal())}${post == null ? '' : '\n↳ ${post['text'] ?? ''}'}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                ),
                                isThreeLine: post != null,
                                onTap: post == null ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PostDetailPage(postId: '${post['id']}'))),
                                trailing: IconButton(tooltip: context.tr('delete'), icon: const Icon(Icons.delete_outline_rounded, color: kRed), onPressed: () => _delete(c)),
                              ),
                            );
                          },
                        ),
                      ),
      ),
    ]);
  }
}
