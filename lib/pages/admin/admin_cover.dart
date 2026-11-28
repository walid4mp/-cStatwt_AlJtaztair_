import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';

const _durations = <String, int?>{'7': 7, '30': 30, '90': 90, '365': 365, 'never': null};

Future<int?> _pickDuration(BuildContext context) async {
  final k = await pickFromList<String>(context, title: context.tr('cover_duration'), items: _durations.keys.toList(), label: (x) => x == 'never' ? context.tr('no_expiry') : '$x ${context.tr('days')}');
  return k == null ? -1 : _durations[k]; // -1 = cancelled
}

/// Manual grant of GIF/video cover permission for one account (admin only; audited server-side).
Future<void> grantMediaPermission(BuildContext context, String userId) async {
  final kind = await pickFromList<String>(context, title: context.tr('cover_allowed_types'), items: const ['BOTH', 'GIF', 'VIDEO'], label: (x) => context.tr('cover_kind_$x'));
  if (kind == null || !context.mounted) return;
  final days = await _pickDuration(context);
  if (days == -1 || !context.mounted) return;
  try {
    await api.put('/admin/media-permissions/$userId', {
      'allowGif': kind != 'VIDEO',
      'allowVideo': kind != 'GIF',
      if (days != null) 'durationDays': days,
    });
    if (context.mounted) toast(context, context.tr('done'));
  } catch (e) {
    if (context.mounted) toast(context, errMsg(e), error: true);
  }
}

class AdminCoverTab extends StatefulWidget {
  const AdminCoverTab({super.key});
  @override
  State<AdminCoverTab> createState() => _AdminCoverTabState();
}

class _AdminCoverTabState extends State<AdminCoverTab> {
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _perms = [];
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
      final r = asMapList(await api.get('/admin/cover-requests?status=PENDING'));
      final p = asMapList(await api.get('/admin/media-permissions'));
      if (mounted) setState(() { _requests = r; _perms = p; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _approve(Map<String, dynamic> r) async {
    final days = await _pickDuration(context);
    if (days == -1 || !mounted) return;
    await _decide(r, 'APPROVED', extra: {if (days != null) 'durationDays': days});
  }

  Future<void> _reject(Map<String, dynamic> r) async {
    final note = await promptDialog(context, title: context.tr('rejection_note'), allowEmpty: true);
    if (note == null || !mounted) return;
    await _decide(r, 'REJECTED', extra: {'note': note});
  }

  Future<void> _decide(Map<String, dynamic> r, String status, {Map<String, dynamic> extra = const {}}) async {
    try {
      await api.patch('/admin/cover-requests/${r['id']}', {'status': status, ...extra});
      _load();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  Future<void> _revoke(Map<String, dynamic> p) async {
    final ok = await confirmDialog(context, title: context.tr('revoke'), message: context.tr('delete_confirm'), confirmLabel: context.tr('revoke'), danger: true);
    if (!ok) return;
    try {
      await api.delete('/admin/media-permissions/${p['userId']}');
      _load();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        SectionTitle(context.tr('cover_requests')),
        if (_requests.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(context.tr('no_results'))),
        for (final r in _requests)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  AppAvatar(url: AppUser.maybe(r['user'])?.avatarUrl, name: AppUser.maybe(r['user'])?.name ?? '?'),
                  const SizedBox(width: 10),
                  Expanded(child: Text(AppUser.maybe(r['user'])?.name ?? '', style: const TextStyle(fontWeight: FontWeight.w800))),
                  Chip(label: Text(context.tr('cover_kind_${r['kind']}')), visualDensity: VisualDensity.compact),
                ]),
                if ((r['reason'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${r['reason']}')),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: FilledButton.icon(onPressed: () => _approve(r), icon: const Icon(Icons.check_rounded), label: Text(context.tr('approve')))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: kRed), onPressed: () => _reject(r), icon: const Icon(Icons.close_rounded), label: Text(context.tr('reject')))),
                ]),
              ]),
            ),
          ),
        SectionTitle(context.tr('cover_permissions')),
        if (_perms.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(context.tr('no_results'))),
        for (final p in _perms)
          Card(
            child: ListTile(
              leading: AppAvatar(url: AppUser.maybe(p['user'])?.avatarUrl, name: AppUser.maybe(p['user'])?.name ?? '?'),
              title: Text(AppUser.maybe(p['user'])?.name ?? ''),
              subtitle: Text('${p['allowGif'] == true ? 'GIF ' : ''}${p['allowVideo'] == true ? 'VIDEO ' : ''}• ${p['expiresAt'] == null ? context.tr('no_expiry') : '${context.tr('cover_allowed_until')} ${p['expiresAt'].toString().split('T').first}'}${p['active'] == false ? ' • ${context.tr('expired')}' : ''}'),
              trailing: IconButton(tooltip: context.tr('revoke'), icon: const Icon(Icons.block_rounded, color: kRed), onPressed: () => _revoke(p)),
            ),
          ),
      ]),
    );
  }
}
