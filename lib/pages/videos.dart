import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'posts.dart';
import 'profile.dart';

/// Full-screen vertical feed of video posts. Only the visible page holds a video player.
class VideosPage extends StatefulWidget {
  /// When embedded in a tab there is no back button.
  final bool embedded;
  const VideosPage({super.key, this.embedded = false});
  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> {
  final List<Post> _items = [];
  final PageController _pc = PageController();
  int _index = 0;
  bool _loading = true;
  bool _more = true;
  bool _loadingMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = asMapList(await api.get('/videos?limit=10')).map(Post.fromJson).toList();
      if (mounted) setState(() { _items..clear()..addAll(rows); _more = rows.length >= 10; _loading = false; _index = 0; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_more || _items.isEmpty) return;
    final last = _items.last.createdAt;
    if (last == null) return;
    _loadingMore = true;
    try {
      final rows = asMapList(await api.get('/videos?limit=10&before=${Uri.encodeComponent(last.toUtc().toIso8601String())}')).map(Post.fromJson).toList();
      if (mounted) setState(() { _items.addAll(rows); _more = rows.length >= 10; });
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator(color: Colors.white));
    } else if (_error != null) {
      body = Theme(data: ThemeData.dark(), child: ErrorState(error: _error!, onRetry: _load));
    } else if (_items.isEmpty) {
      body = Theme(
        data: ThemeData.dark(),
        child: EmptyState(icon: Icons.video_library_rounded, title: context.tr('no_videos'), subtitle: context.tr('no_videos_sub')),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: PageView.builder(
          controller: _pc,
          scrollDirection: Axis.vertical,
          itemCount: _items.length,
          onPageChanged: (i) {
            setState(() => _index = i);
            if (i >= _items.length - 3) _loadMore();
          },
          itemBuilder: (_, i) => _Reel(key: ValueKey(_items[i].id), post: _items[i], active: i == _index),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: !widget.embedded,
        title: Text(context.tr('videos'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
      ),
      body: body,
    );
  }
}

class _Reel extends StatefulWidget {
  final Post post;
  final bool active;
  const _Reel({super.key, required this.post, required this.active});
  @override
  State<_Reel> createState() => _ReelState();
}

class _ReelState extends State<_Reel> {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _userPaused = false;

  Post get p => widget.post;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant _Reel old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop();
  }

  Future<void> _start() async {
    if (_c != null) {
      if (!_userPaused) _c!.play();
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(Api.url(p.mediaUrl)));
    _c = c;
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted || _c != c) return;
      if (widget.active) await c.play();
      setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _stop() {
    // Release the decoder when the reel leaves the screen.
    final c = _c;
    _c = null;
    c?.dispose();
    _userPaused = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _like() async {
    final prev = p.likedByMe;
    setState(() { p.likedByMe = !prev; p.likesCount += prev ? -1 : 1; });
    try {
      final d = await api.post('/posts/${p.id}/like');
      if (d is Map && mounted) setState(() { p.likedByMe = d['liked'] == true; p.likesCount = (d['likesCount'] as num?)?.toInt() ?? p.likesCount; });
    } catch (e) {
      if (mounted) {
        setState(() { p.likedByMe = prev; p.likesCount += prev ? 1 : -1; });
        toast(context, errMsg(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final author = p.author;
    return GestureDetector(
      onTap: () {
        if (c == null || !c.value.isInitialized) return;
        setState(() {
          if (c.value.isPlaying) {
            c.pause();
            _userPaused = true;
          } else {
            c.play();
            _userPaused = false;
          }
        });
      },
      onDoubleTap: () { if (!p.likedByMe) _like(); },
      child: Stack(fit: StackFit.expand, children: [
        Container(color: Colors.black),
        if (_failed)
          Center(child: Text(context.tr('video_failed'), style: const TextStyle(color: Colors.white70)))
        else if (c != null && c.value.isInitialized)
          Center(child: AspectRatio(aspectRatio: c.value.aspectRatio <= 0 ? 9 / 16 : c.value.aspectRatio, child: VideoPlayer(c)))
        else
          const Center(child: CircularProgressIndicator(color: Colors.white)),
        if (c != null && c.value.isInitialized && !c.value.isPlaying)
          const Center(child: Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 84)),
        // bottom info
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
            padding: const EdgeInsets.fromLTRB(16, 60, 16, 24),
            child: SafeArea(
              top: false,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    if (author != null)
                      InkWell(
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfilePage(userId: author.id))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          AppAvatar(url: author.avatarUrl, name: author.name, radius: 17),
                          const SizedBox(width: 8),
                          Flexible(child: UserNameRow(author, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                        ]),
                      ),
                    if (p.title.isNotEmpty || p.body.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(p.title.isNotEmpty ? p.title : p.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, height: 1.45)),
                    ],
                    if (c != null && c.value.isInitialized)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white24, backgroundColor: Colors.white10)),
                      ),
                  ]),
                ),
                const SizedBox(width: 12),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  _ReelAction(icon: p.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: p.likedByMe ? kRed : Colors.white, label: '${p.likesCount}', onTap: _like),
                  _ReelAction(
                    icon: Icons.mode_comment_outlined,
                    label: '${p.commentsCount}',
                    onTap: () {
                      _c?.pause();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => PostDetailPage(post: p))).then((_) { if (mounted) setState(() {}); });
                    },
                  ),
                  _ReelAction(icon: Icons.ios_share_rounded, label: context.tr('share'), onTap: () => shareLink(context, '/p/${p.id}', title: p.title.isNotEmpty ? p.title : null)),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _ReelAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  const _ReelAction({required this.icon, required this.label, required this.onTap, this.color = Colors.white});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Column(children: [
            Icon(icon, color: color, size: 32, shadows: const [Shadow(color: Colors.black54, blurRadius: 8)]),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}
