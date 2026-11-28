import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/config.dart';

/// Profile cover: still image, GIF (animates natively) or short muted looping video.
/// Falls back to a branded gradient when there is no cover.
class ProfileCover extends StatelessWidget {
  final String? url;
  final String? type; // IMAGE | GIF | VIDEO
  final double posY; // 0..1 vertical focal point
  final double height;
  final String? localPath; // preview of a not-yet-uploaded file
  final bool localIsVideo;
  const ProfileCover({super.key, this.url, this.type, this.posY = 0.5, this.height = 150, this.localPath, this.localIsVideo = false});

  @override
  Widget build(BuildContext context) {
    final align = Alignment(0, (posY.clamp(0.0, 1.0)) * 2 - 1);
    Widget child;
    if (localPath != null) {
      child = localIsVideo
          ? _CoverVideo(file: File(localPath!))
          : Image.file(File(localPath!), fit: BoxFit.cover, alignment: align, width: double.infinity, errorBuilder: (c, e, s) => _fallback());
    } else if (url == null || url!.isEmpty) {
      child = _fallback();
    } else if (type == 'VIDEO') {
      child = _CoverVideo(url: Api.url(url!));
    } else {
      child = Image.network(Api.url(url!), fit: BoxFit.cover, alignment: align, width: double.infinity, errorBuilder: (c, e, s) => _fallback());
    }
    return SizedBox(height: height, width: double.infinity, child: ClipRect(child: child));
  }

  Widget _fallback() => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [kDeepGreen, kGreen], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: const Align(alignment: Alignment.centerRight, child: Padding(padding: EdgeInsets.all(18), child: Icon(Icons.flag_rounded, color: Colors.white24, size: 64))),
      );
}

class _CoverVideo extends StatefulWidget {
  final String? url;
  final File? file;
  const _CoverVideo({this.url, this.file});
  @override
  State<_CoverVideo> createState() => _CoverVideoState();
}

class _CoverVideoState extends State<_CoverVideo> {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _playing = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final c = widget.file != null ? VideoPlayerController.file(widget.file!) : VideoPlayerController.networkUrl(Uri.parse(widget.url!));
    _c = c;
    try {
      await c.initialize();
      await c.setVolume(0); // never autoplay with sound
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null || !c.value.isInitialized) {
      return Container(color: Colors.black12, child: Center(child: _failed ? const Icon(Icons.videocam_off_rounded) : const CircularProgressIndicator(strokeWidth: 2)));
    }
    return Stack(fit: StackFit.expand, children: [
      FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c))),
      PositionedDirectional(
        bottom: 6,
        end: 6,
        child: InkWell(
          onTap: () {
            setState(() => _playing = !_playing);
            _playing ? c.play() : c.pause();
          },
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
            child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 18),
          ),
        ),
      ),
    ]);
  }
}
