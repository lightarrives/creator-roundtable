import 'dart:io';

import 'package:creator_roundtable/pages/preview/attachment_preview_panel.dart';
import 'package:creator_roundtable/pages/preview/attachment_preview_target.dart';
import 'package:creator_roundtable/pages/preview/native_media_player_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    NativeMediaPlayerPanel.debugPlayerBuilder = null;
  });

  testWidgets('超过 25 MiB 的本地视频直接走原生播放器而不是报错或退回外部打开', (tester) async {
    late Directory tempDir;
    late File videoFile;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('native_media_test_');
      // Create a 30 MiB sparse local video file (exceeding the legacy 25 MiB limit).
      videoFile = File('${tempDir.path}/large_demo.mp4');
      final raf = await videoFile.open(mode: FileMode.write);
      await raf.truncate(30 * 1024 * 1024);
      await raf.close();
    });
    addTearDown(() async {
      await tempDir.delete(recursive: true);
    });

    bool? capturedAudio;
    NativeMediaPlayerPanel.debugPlayerBuilder = (context, target, audio) {
      capturedAudio = audio;
      return Center(
        key: const ValueKey('mock-native-video'),
        child: Text('native:${target.name}'),
      );
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPreviewPanel(
            target: AttachmentPreviewTarget(
              url: videoFile.uri.toString(),
              name: '大型演示原片.mp4',
              mime: 'video/mp4',
            ),
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.byType(NativeMediaPlayerPanel), findsOneWidget);
    expect(find.byKey(const ValueKey('mock-native-video')), findsOneWidget);
    expect(find.text('用本机播放器打开原片'), findsNothing);
    expect(find.textContaining('超过 25 MiB'), findsNothing);
    expect(capturedAudio, isFalse);
  });

  testWidgets('本地音频自动以音频模式交给原生播放器', (tester) async {
    late Directory tempDir;
    late File audioFile;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('native_audio_test_');
      audioFile = File('${tempDir.path}/sample.m4a');
      await audioFile.writeAsBytes(const [0, 1, 2, 3]);
    });
    addTearDown(() async {
      await tempDir.delete(recursive: true);
    });

    bool? capturedAudio;
    NativeMediaPlayerPanel.debugPlayerBuilder = (context, target, audio) {
      capturedAudio = audio;
      return const SizedBox(key: ValueKey('mock-native-audio'));
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPreviewPanel(
            target: AttachmentPreviewTarget(
              url: audioFile.uri.toString(),
              name: '播客原片.m4a',
              mime: 'audio/mp4',
            ),
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.byType(NativeMediaPlayerPanel), findsOneWidget);
    expect(find.byKey(const ValueKey('mock-native-audio')), findsOneWidget);
    expect(capturedAudio, isTrue);
  });

  testWidgets('本机媒体文件缺失时展示明确错误与重试入口', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NativeMediaPlayerPanel(
            target: AttachmentPreviewTarget(
              url: Uri.file('/tmp/definitely_missing_roundtable_video.mp4')
                  .toString(),
              name: '缺失原片.mp4',
              mime: 'video/mp4',
            ),
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.text('本机媒体文件不存在'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('外部打开'), findsOneWidget);
  });

  testWidgets('showIdentity 为 false 时隐藏重复的文件图标和标题，保留大小与操作按钮',
      (tester) async {
    late Directory tempDir;
    late File videoFile;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('native_header_test_');
      videoFile = File('${tempDir.path}/clip.mp4');
      await videoFile.writeAsBytes(List<int>.filled(2048, 0));
    });
    addTearDown(() async {
      await tempDir.delete(recursive: true);
    });

    NativeMediaPlayerPanel.debugPlayerBuilder =
        (context, target, audio) => const SizedBox();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NativeMediaPlayerPanel(
            target: AttachmentPreviewTarget(
              url: videoFile.uri.toString(),
              name: '重复标题不应显示.mp4',
              mime: 'video/mp4',
            ),
            showIdentity: false,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('重复标题不应显示.mp4'), findsNothing);
    expect(find.text('2.0 KB'), findsOneWidget);
    expect(find.byTooltip('重新加载'), findsOneWidget);
    expect(find.byTooltip('下载'), findsOneWidget);
  });

  testWidgets('showFooterActions 为 true 时将大小与操作按钮放到视频下方与统计信息同行',
      (tester) async {
    late Directory tempDir;
    late File videoFile;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('native_footer_test_');
      videoFile = File('${tempDir.path}/clip.mp4');
      await videoFile.writeAsBytes(List<int>.filled(4096, 0));
    });
    addTearDown(() async {
      await tempDir.delete(recursive: true);
    });

    NativeMediaPlayerPanel.debugPlayerBuilder = (context, target, audio) =>
        const SizedBox.expand(key: ValueKey('mock-video-stage'));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 380,
            child: NativeMediaPlayerPanel(
              target: AttachmentPreviewTarget(
                url: videoFile.uri.toString(),
                name: '测试视频.mp4',
                mime: 'video/mp4',
              ),
              showHeader: false,
              showFooterActions: true,
              footerLeading: const Text('270 赞'),
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('attachment-preview-header')), findsNothing);
    final stageRect = tester.getRect(find.byKey(const ValueKey('mock-video-stage')));
    final footerRect =
        tester.getRect(find.byKey(const ValueKey('native-media-footer-actions')));
    expect(footerRect.top, greaterThanOrEqualTo(stageRect.bottom));
    expect(find.text('270 赞'), findsOneWidget);
    expect(find.text('4.0 KB'), findsOneWidget);
    expect(find.byTooltip('重新加载'), findsOneWidget);
    expect(find.byTooltip('下载'), findsOneWidget);
    expect(find.byTooltip('关闭预览'), findsOneWidget);
  });
}
