import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/models/artifact.dart';
import 'package:gentech_workspace/core/models/message_part.dart';
import 'package:gentech_workspace/features/gallery/artifact_viewer.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/widgets/message_view.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _VideoPlatform extends VideoPlayerPlatform {
  int sessions = 0;
  Duration position = Duration.zero;
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async =>
      ++sessions;
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> seekTo(int playerId, Duration value) async => position = value;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 8),
      size: const Size(1280, 720)));
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

void main() {
  for (final gallery in [false, true]) {
    testWidgets(
        'Seek and toggle full screen from ${gallery ? "gallery" : "chat"}',
        (t) async {
      final original = VideoPlayerPlatform.instance;
      final fake = _VideoPlatform();
      VideoPlayerPlatform.instance = fake;
      addTearDown(() => VideoPlayerPlatform.instance = original);
      await t.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
        body: gallery
            ? ArtifactViewer(
                artifact: Artifact(
                    id: 'sample',
                    kind: Artifact.kindVideo,
                    localPath: '/video.mp4'))
            : ListView(children: [
                MessageView(
                    message: ChatMessage(id: 'a', role: 'assistant', parts: [
                  const VideoPart.fromUrl('https://example.org/clip.mp4')
                ])),
              ]),
      )));
      await t.pumpAndSettle();
      expect(find.byTooltip('Воспроизвести'), findsOneWidget);
      await t.tap(find.byType(Slider));
      await t.pumpAndSettle();
      expect(fake.position.inMilliseconds, closeTo(4000, 50));
      await t.tap(find.byTooltip('На весь экран'));
      await t.pumpAndSettle();
      expect(find.text('0:04 / 0:08'), findsOneWidget);
      await t.tap(find.byTooltip('Свернуть видео'));
      await t.pumpAndSettle();
      expect(fake.sessions, 1);
      expect(find.byTooltip('На весь экран'), findsOneWidget);
      expect(find.text('0:04 / 0:08'), findsOneWidget);
    });
  }
}
