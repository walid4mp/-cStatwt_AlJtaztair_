import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../widgets/common.dart';
import '../widgets/media_picker.dart';
import 'profile.dart';

// ======================================================================== bar
/// Horizontal list of stories (own + followed accounts) shown above the feed.
class StoriesBar extends StatefulWidget {
  const StoriesBar({super.key});
  @override
  State<StoriesBar> createState() => _StoriesBarState();
}

class _StoriesBarState extends State<StoriesBar> {
  List<StoryGroup> _groups = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    contentRefresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    contentRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = asMapList(await api.get('/stories')).map(StoryGroup.maybe).whereType<StoryGroup>().toList();
      if (mounted) setState(() { _groups = rows; _loaded = true; });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _open(int index) async {
    await Navigator.push(context, PageRouteBuilder(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, a, b) => StoryViewerPage(groups: _groups, initialGroup: index),
      transitionsBuilder: (_, a, b, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child)),
    ));
    if (mounted) setState(() {}); // refresh "seen" rings
    _load();
  }

  Future<void> _create() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const CreateStoryPage()));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.I.user;
    final myIndex = _groups.indexWhere((g) => g.user.id == me?.id);
    final others = [for (var i = 0; i < _groups.length; i++) if (i != myIndex) i];
    return SizedBox(
      height: 104,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          // own bubble: open own stories or add one
          _Bubble(
            label: context.tr('your_story'),
            onTap: myIndex >= 0 ? () => _open(myIndex) : _create,
            onLongPress: _create,
            child: Stack(clipBehavior: Clip.none, children: [
              if (me != null)
                myIndex >= 0
                    ? StoryAvatar(user: me, unseen: false, radius: 29)
                    : Padding(padding: const EdgeInsets.all(5), child: AppAvatar(url: me.avatarUrl, name: me.name, radius: 29)),
              PositionedDirectional(
                end: 0,
                bottom: 0,
                child: GestureDetector(
                  onTap: _create,
                  child: Container(
                    decoration: BoxDecoration(color: kGreen, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2.5)),
                    padding: const EdgeInsets.all(2),
                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ]),
          ),
          for (final i in others)
            _Bubble(
              label: _groups[i].user.name,
              onTap: () => _open(i),
              child: StoryAvatar(user: _groups[i].user, unseen: !_groups[i].allViewed, radius: 29),
            ),
          if (_loaded && others.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(context.tr('stories_empty_hint'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Widget child;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _Bubble({required this.child, required this.label, required this.onTap, this.onLongPress});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(
            width: 74,
            child: Column(children: [
              child,
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

// ======================================================================== viewer
class StoryViewerPage extends StatefulWidget {
  final List<StoryGroup> groups;
  final int initialGroup;
  const StoryViewerPage({super.key, required this.groups, this.initialGroup = 0});
  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage> with SingleTickerProviderStateMixin {
  static const _imageDuration = Duration(seconds: 6);
  late int _g = widget.initialGroup;
  int _s = 0;
  late final AnimationController _progress = AnimationController(vsync: this, duration: _imageDuration)
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) _next();
    });
  VideoPlayerController? _video;
  bool _paused = false;

  StoryGroup get _group => widget.groups[_g];
  Story get _story => _group.stories[_s];

  @override
  void initState() {
    super.initState();
    // start at the first unseen story of the group
    final firstUnseen = _group.stories.indexWhere((s) => !s.viewed && !s.mine);
    _s = firstUnseen < 0 ? 0 : firstUnseen;
    _show();
  }

  @override
  void dispose() {
    _progress.dispose();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _show() async {
    _progress.stop();
    _progress.value = 0;
    final old = _video;
    _video = null;
    old?.dispose();
    final st = _story;
    if (!st.mine && !st.viewed) {
      st.viewed = true;
      unawaitedSafe(api.post('/stories/${st.id}/view'));
    }
    if (st.isVideo) {
      final c = VideoPlayerController.networkUrl(Uri.parse(Api.url(st.mediaUrl)));
      _video = c;
      setState(() {});
      try {
        await c.initialize();
        if (!mounted || _video != c) return;
        final d = c.value.duration;
        _progress.duration = d > Duration.zero && d < const Duration(seconds: 60) ? d : const Duration(seconds: 15);
        await c.play();
        if (!_paused) _progress.forward(from: 0);
        setState(() {});
      } catch (_) {
        _progress.duration = const Duration(seconds: 3);
        if (mounted) _progress.forward(from: 0);
      }
    } else {
      _progress.duration = _imageDuration;
      setState(() {});
      _progress.forward(from: 0);
    }
  }

  void _next() {
    if (_s < _group.stories.length - 1) {
      setState(() => _s++);
      _show();
    } else if (_g < widget.groups.length - 1) {
      setState(() { _g++; _s = 0; });
      _show();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _prev() {
    if (_s > 0) {
      setState(() => _s--);
      _show();
    } else if (_g > 0) {
      setState(() { _g--; _s = 0; });
      _show();
    } else {
      _progress.forward(from: 0);
    }
  }

  void _pause(bool p) {
    _paused = p;
    if (p) {
      _progress.stop();
      _video?.pause();
    } else {
      _progress.forward();
      _video?.play();
    }
  }

  Future<void> _delete() async {
    _pause(true);
    final ok = await confirmDialog(context, title: context.tr('delete_story'), confirmLabel: context.tr('delete'), danger: true);
    if (!ok || !mounted) return _pause(false);
    try {
      await api.delete('/stories/${_story.id}');
      if (!mounted) return;
      _group.stories.removeAt(_s);
      if (_group.stories.isEmpty) {
        Navigator.pop(context);
        return;
      }
      if (_s >= _group.stories.length) _s = _group.stories.length - 1;
      _paused = false;
      _show();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
      _pause(false);
    }
  }

  Future<void> _viewers() async {
    _pause(true);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ViewersSheet(storyId: _story.id),
    );
    if (mounted) _pause(false);
  }

  Future<void> _flag() async {
    _pause(true);
    final reason = await promptDialog(context, title: context.tr('report_content'), hint: context.tr('reason_hint'), allowEmpty: true);
    if (reason != null && mounted) {
      try {
        await api.post('/flags', {'targetType': 'STORY', 'targetId': _story.id, 'reason': reason});
        if (mounted) toast(context, context.tr('flag_sent'));
      } catch (e) {
        if (mounted) toast(context, errMsg(e), error: true);
      }
    }
    if (mounted) _pause(false);
  }

  @override
  Widget build(BuildContext context) {
    final st = _story;
    final user = _group.user;
    final staff = Session.I.user?.isStaff == true;
    final v = _video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) => _pause(true),
        onLongPressEnd: (_) => _pause(false),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 300) Navigator.maybePop(context);
        },
        onTapUp: (d) {
          final w = MediaQuery.of(context).size.width;
          final leftSide = d.globalPosition.dx < w / 3;
          final rightSide = d.globalPosition.dx > w * 2 / 3;
          // "back" is on the reading-start side: right in RTL, left in LTR
          final rtl = Directionality.of(context) == TextDirection.rtl;
          if ((rtl && rightSide) || (!rtl && leftSide)) {
            _prev();
          } else {
            _next();
          }
        },
        child: Stack(fit: StackFit.expand, children: [
          Center(
            child: st.isVideo
                ? (v != null && v.value.isInitialized
                    ? AspectRatio(aspectRatio: v.value.aspectRatio <= 0 ? 9 / 16 : v.value.aspectRatio, child: VideoPlayer(v))
                    : const CircularProgressIndicator(color: Colors.white))
                : Image.network(
                    Api.url(st.mediaUrl),
                    fit: BoxFit.contain,
                    loadingBuilder: (c, child, p) => p == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
                    errorBuilder: (c, e, s) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 60),
                  ),
          ),
          // top gradient + progress + author
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black54, Colors.transparent])),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 4, 18),
                  child: Column(children: [
                    Row(children: [
                      for (var i = 0; i < _group.stories.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: AnimatedBuilder(
                                animation: _progress,
                                builder: (_, child) => LinearProgressIndicator(
                                  minHeight: 2.6,
                                  value: i < _s ? 1 : (i == _s ? _progress.value : 0),
                                  backgroundColor: Colors.white24,
                                  valueColor: const AlwaysStoppedAnimation(Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      GestureDetector(
                        onTap: () {
                          _pause(true);
                          Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(userId: user.id))).then((_) => _pause(false));
                        },
                        child: AppAvatar(url: user.avatarUrl, name: user.name, radius: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          UserNameRow(user, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                          Text(timeAgo(context, st.createdAt), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ]),
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                        onOpened: () => _pause(true),
                        onCanceled: () => _pause(false),
                        onSelected: (k) {
                          if (k == 'delete') _delete();
                          if (k == 'flag') _flag();
                        },
                        itemBuilder: (_) => [
                          if (st.mine || staff) PopupMenuItem(value: 'delete', child: Text(context.tr('delete'))),
                          if (!st.mine) PopupMenuItem(value: 'flag', child: Text(context.tr('report_content'))),
                        ],
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(context)),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
          // caption + viewers
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 28, 18, 14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (st.caption != null && st.caption!.isNotEmpty)
                      Text(st.caption!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, height: 1.4)),
                    if (st.mine)
                      TextButton.icon(
                        onPressed: _viewers,
                        icon: const Icon(Icons.visibility_rounded, color: Colors.white),
                        label: Text(context.tr('story_views', {'n': '${st.viewsCount ?? 0}'}), style: const TextStyle(color: Colors.white)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _ViewersSheet extends StatelessWidget {
  final String storyId;
  const _ViewersSheet({required this.storyId});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: FutureBuilder<dynamic>(
        future: api.get('/stories/$storyId/viewers'),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingView();
          if (snap.hasError) return Center(child: Text(errMsg(snap.error!)));
          final rows = asMapList(snap.data);
          if (rows.isEmpty) return EmptyState(icon: Icons.visibility_off_rounded, title: context.tr('no_views_yet'));
          return ListView(children: [
            for (final r in rows)
              if (AppUser.maybe(r['user']) case final u?)
                ListTile(
                  leading: AppAvatar(url: u.avatarUrl, name: u.name),
                  title: UserNameRow(u),
                  subtitle: Text('@${u.username}'),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(userId: u.id))),
                ),
          ]);
        },
      ),
    );
  }
}

// ======================================================================== create
class CreateStoryPage extends StatefulWidget {
  const CreateStoryPage({super.key});
  @override
  State<CreateStoryPage> createState() => _CreateStoryPageState();
}

class _CreateStoryPageState extends State<CreateStoryPage> {
  PickedMedia? _media;
  final _caption = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final m = await pickMediaSheet(context);
    if (m != null && mounted) setState(() => _media = m);
  }

  Future<void> _publish() async {
    final m = _media;
    if (m == null) return _pick();
    setState(() => _busy = true);
    try {
      await api.multipart('POST', '/stories', fields: {'caption': _caption.text.trim()}, files: [UploadFile('media', m.path)]);
      if (!mounted) return;
      toast(context, context.tr('story_published'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, errMsg(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _media;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(context.tr('new_story'), style: const TextStyle(color: Colors.white)),
        actions: [IconButton(tooltip: context.tr('add_media'), onPressed: _busy ? null : _pick, icon: const Icon(Icons.photo_library_rounded))],
      ),
      body: Column(children: [
        Expanded(
          child: Center(
            child: m == null
                ? TextButton.icon(onPressed: _pick, icon: const Icon(Icons.add_photo_alternate_rounded, color: Colors.white), label: Text(context.tr('add_media'), style: const TextStyle(color: Colors.white)))
                : m.isVideo
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.movie_rounded, color: Colors.white, size: 72),
                        const SizedBox(height: 8),
                        Text(context.tr('video'), style: const TextStyle(color: Colors.white70)),
                      ])
                    : Image.file(File(m.path), fit: BoxFit.contain),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _caption,
                  maxLength: 300,
                  style: const TextStyle(color: Colors.white),
                  buildCounter: (c, {required currentLength, required isFocused, maxLength}) => null,
                  decoration: InputDecoration(
                    hintText: context.tr('story_caption'),
                    hintStyle: const TextStyle(color: Colors.white54),
                    fillColor: Colors.white12,
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: Colors.white38)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FloatingActionButton(
                heroTag: 'story_send',
                onPressed: _busy ? null : _publish,
                child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
