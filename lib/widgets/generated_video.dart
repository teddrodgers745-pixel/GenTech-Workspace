import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../core/models/message_part.dart';

/// One playback session across inline and full-screen presentations.
class GeneratedVideo extends StatefulWidget {
  final VideoPart part;
  GeneratedVideo(this.part) : super(key: ValueKey(part));

  @override
  State<GeneratedVideo> createState() => _GeneratedVideoState();
}

class _GeneratedVideoState extends State<GeneratedVideo> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _fullScreen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context) && !_fullScreen) _controller?.pause();
  }

  @override
  void dispose() {
    if (!_fullScreen) _controller?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final part = widget.part;
    try {
      final uri = Uri.tryParse(part.remoteUrl ?? '');
      if (!part.isLocal &&
          (uri == null ||
              !uri.hasAuthority ||
              !const ['http', 'https'].contains(uri.scheme))) {
        throw const FormatException();
      }
      final c = _controller = part.isLocal
          ? VideoPlayerController.file(File(part.localPath!.trim()))
          : VideoPlayerController.networkUrl(uri!);
      await c.initialize();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _expand() async {
    final c = _controller!;
    if (_fullScreen) return;
    setState(() => _fullScreen = true);
    final route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
            child: Center(
                child: _Playback(
          controller: c,
          fullScreen: true,
          toggle: () => Navigator.pop(context),
        ))),
      ),
    );
    await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    if (mounted) {
      setState(() => _fullScreen = false);
    } else {
      await c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_failed) {
      return const Center(child: Text('Не удалось открыть видео'));
    }
    if (c == null || !c.value.isInitialized) {
      return const SizedBox(
          height: 110, child: Center(child: CircularProgressIndicator()));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(
          color: Colors.black,
          child: _fullScreen
              ? AspectRatio(aspectRatio: c.value.aspectRatio)
              : _Playback(controller: c, fullScreen: false, toggle: _expand)),
    );
  }
}

class _Playback extends StatelessWidget {
  final VideoPlayerController controller;
  final bool fullScreen;
  final VoidCallback toggle;
  const _Playback(
      {required this.controller,
      required this.fullScreen,
      required this.toggle});

  String _clock(Duration d) =>
      '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: c,
      child: VideoPlayer(c),
      builder: (context, v, video) {
        void playPause() => v.isPlaying ? c.pause() : c.play();
        final duration = v.duration.inMilliseconds.toDouble();
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: GestureDetector(
            onTap: playPause,
            child: AspectRatio(
                aspectRatio: v.aspectRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    video!,
                    if (v.isBuffering)
                      const Center(child: CircularProgressIndicator())
                    else if (!v.isPlaying)
                      const Center(
                          child: Icon(Icons.play_circle_fill_rounded,
                              color: Colors.white70, size: 52)),
                  ],
                )),
          )),
          if (v.hasError)
            const Text('Ошибка воспроизведения',
                style: TextStyle(color: Colors.white)),
          Row(children: [
            IconButton(
              tooltip: v.isPlaying ? 'Пауза' : 'Воспроизвести',
              color: Colors.white,
              icon: Icon(
                  v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
              onPressed: playPause,
            ),
            Expanded(
                child: Column(children: [
              Slider(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                min: 0,
                max: duration > 0 ? duration : 1,
                value: v.position.inMilliseconds.toDouble().clamp(0, duration),
                onChanged: duration > 0
                    ? (ms) => c.seekTo(Duration(milliseconds: ms.round()))
                    : null,
              ),
              FittedBox(
                  child: Text('${_clock(v.position)} / ${_clock(v.duration)}',
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white))),
              const SizedBox(height: 5),
            ])),
            IconButton(
              tooltip: fullScreen ? 'Свернуть видео' : 'На весь экран',
              color: Colors.white,
              icon: Icon(fullScreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded),
              onPressed: toggle,
            ),
          ]),
        ]);
      },
    );
  }
}
