import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_runtime_sources.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/douyin_creator_runtime.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/douyin_creator_service.dart';

void main() {
  testWidgets('抖音读取串行，429 后退避并可取消等待中的任务', (tester) async {
    final queue = DouyinReadQueue(now: tester.binding.clock.now);
    final firstRead = Completer<void>();
    final cancelFirst = Completer<void>();
    final cancelSecond = Completer<void>();
    final cancelThird = Completer<void>();
    final messages = <String>[];
    final events = <String>[];
    var attempts = 0;

    final first = queue.read(() async {
      events.add('读取 A');
      if (++attempts == 1) {
        await firstRead.future;
        throw const DouyinCreatorException('限流',
            code: 'rate_limited', retryAfter: Duration(seconds: 12));
      }
      return 'A';
    }, cancelled: cancelFirst.future, onWait: messages.add);
    final second = queue.read(() async {
      events.add('读取 B');
      return 'B';
    }, cancelled: cancelSecond.future, onWait: messages.add);
    final cancelled =
        expectLater(second, throwsA(isA<DouyinCreatorException>()));
    final third = queue.read(() async {
      events.add('读取 C');
      return 'C';
    }, cancelled: cancelThird.future, onWait: messages.add);

    await tester.pump();
    expect(events, ['读取 A']);
    cancelSecond.complete();
    firstRead.complete();
    await tester.pump();
    await cancelled;
    expect(messages, contains('抖音暂时限流，正在退避后重试…'));
    await tester.pump(const Duration(seconds: 11));
    expect(events, ['读取 A']);
    await tester.pump(const Duration(seconds: 1));
    expect(await first, 'A');
    expect(events, ['读取 A', '读取 A']);
    await tester.pump(const Duration(milliseconds: 999));
    expect(events, ['读取 A', '读取 A']);
    await tester.pump(const Duration(milliseconds: 1001));
    expect(await third, 'C');
    expect(events, ['读取 A', '读取 A', '读取 C']);
    cancelFirst.complete();
    cancelThird.complete();
    await tester.pump();
  });

  testWidgets('同一请求连续两次限流后停止，下一任务继续等待', (tester) async {
    final queue = DouyinReadQueue(now: tester.binding.clock.now);
    final cancel = Completer<void>();
    var attempts = 0;
    var following = 0;
    final failed = expectLater(
      queue.read(() async {
        attempts++;
        throw const DouyinCreatorException('限流', code: 'rate_limited');
      }, cancelled: cancel.future, onWait: (_) {}),
      throwsA(isA<DouyinCreatorException>()),
    );
    final next = queue.read(() async => ++following,
        cancelled: cancel.future, onWait: (_) {});

    await tester.pump();
    expect(attempts, 1);
    await tester.pump(const Duration(seconds: 10));
    await failed;
    expect(attempts, 2);
    await tester.pump(const Duration(seconds: 17));
    expect(following, 0);
    await tester.pump(const Duration(seconds: 8));
    expect(await next, 1);
    expect(attempts, 2);
    cancel.complete();
    await tester.pump();
  });

  testWidgets('超过一分钟的 Retry-After 停止运行并拒绝立即重发', (tester) async {
    final queue = DouyinReadQueue(now: tester.binding.clock.now);
    final cancel = Completer<void>();
    var attempts = 0;
    Future<void> read() => queue.read(() async {
          attempts++;
          throw const DouyinCreatorException('限流',
              code: 'rate_limited', retryAfter: Duration(minutes: 5));
        }, cancelled: cancel.future, onWait: (_) {});

    final first = expectLater(read(), throwsA(isA<DouyinCreatorException>()));
    await tester.pump();
    await first;
    final second = expectLater(read(), throwsA(isA<DouyinCreatorException>()));
    await tester.pump();
    await second;
    expect(attempts, 1);
    cancel.complete();
    await tester.pump();
  });

  test('首次使用自动准备抖音环境，并发请求和重开复用同一安装', () async {
    final directory = await Directory.systemTemp.createTemp('douyin-runtime-');
    addTearDown(() => directory.delete(recursive: true));
    final adapter = await File('assets/tools/douyin_creator.py').readAsString();
    final progress = <String>[];
    void record(DouyinReadStep step, String message) => progress.add(message);
    final results = await Future.wait([
      DouyinCreatorRuntime(supportDirectory: directory)
          .prepare(adapter, record),
      DouyinCreatorRuntime(supportDirectory: directory)
          .prepare(adapter, record),
    ]);
    final runtime = results.first;
    expect(results.last, runtime);
    expect(runtime.python, startsWith(directory.path));
    expect(progress.where((status) => status == '正在安装抖音解析依赖…'), hasLength(1));
    expect(progress.any((status) => status.startsWith('正在下载安装工具')), isTrue);

    final process = await Process.start(
        runtime.python, ['-I', '-X', 'utf8', runtime.runner],
        workingDirectory: runtime.directory);
    final stdout = utf8.decoder.bind(process.stdout).join();
    final stderr = utf8.decoder.bind(process.stderr).join();
    process.stdin.write('{}');
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await stderr);
    expect(jsonDecode(await stdout), containsPair('code', 'auth_required'));

    progress.clear();
    final cached = await DouyinCreatorRuntime(supportDirectory: directory)
        .prepare(adapter, record);
    expect(cached, runtime);
    expect(progress, isEmpty);
    final updated = await DouyinCreatorRuntime(supportDirectory: directory)
        .prepare('$adapter\n# Updated adapter\n', record);
    expect(updated.python, runtime.python);
    expect(updated.runner, isNot(runtime.runner));
    expect(progress, isEmpty);
  },
      skip: Platform.environment['ROUNDTABLE_TEST_DOUYIN_RUNTIME'] != '1',
      timeout: const Timeout(Duration(minutes: 9)));

  test('CreatorRuntimeSources 集中配置全平台国内镜像优先、官方源兜底与 SHA-256 摘要', () {
    final sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
    final pypiPrefixes = ['https://mirrors.aliyun.com/', 'https://mirrors.tuna.tsinghua.edu.cn/', 'https://files.pythonhosted.org/'];

    expect(CreatorRuntimeSources.pythonInstallMirrors.map((e) => e?.split('/').take(3).join('/')),
        ['https://mirror.nju.edu.cn', 'https://gh-proxy.org', 'https://gh-proxy.com', null]);
    expect(CreatorRuntimeSources.douyinPypiIndexes,
        ['https://mirrors.aliyun.com/pypi/simple', 'https://pypi.tuna.tsinghua.edu.cn/simple', 'https://pypi.org/simple']);
    expect(CreatorRuntimeSources.f2ArchiveUrls,
        [startsWith('https://gh-proxy.org/'), startsWith('https://gh-proxy.com/'), startsWith('https://github.com/')]);

    for (final abi in const [Abi.macosArm64, Abi.macosX64, Abi.windowsX64]) {
      final uv = CreatorRuntimeSources.uvWheelFor(abi)!;
      final ffmpeg = CreatorRuntimeSources.ffmpegWheelFor(abi)!;
      for (final (urls, digest) in [(uv.urls, uv.digest), (ffmpeg.urls, ffmpeg.digest)]) {
        for (var i = 0; i < pypiPrefixes.length; i++) {
          expect(urls[i], startsWith(pypiPrefixes[i]));
        }
        expect(digest, matches(sha256Pattern));
      }
      final whisper = CreatorRuntimeSources.whisperCliFor(abi)!;
      expect(whisper.urls, [startsWith('https://gh-proxy.org/'), startsWith('https://gh-proxy.com/'), startsWith('https://github.com/')]);
      expect(whisper.digest, matches(sha256Pattern));
    }

    expect(CreatorRuntimeSources.whisperModel.urls,
        [startsWith('https://hf-mirror.com/'), startsWith('https://huggingface.co/')]);
    expect(CreatorRuntimeSources.whisperModel.digest, matches(sha256Pattern));
  });

  test('DouyinCreatorRuntime.parseUvProgress 解析实时阶段进度', () {
    expect(DouyinCreatorRuntime.parseUvProgress('Downloading cpython-3.12.12-macos-aarch64-none (download) (21.5MiB)'),
        '正在下载本机 Python 运行环境…');
    expect(DouyinCreatorRuntime.parseUvProgress('Creating virtual environment at: env'),
        '正在创建本机 Python 虚拟环境…');
    expect(DouyinCreatorRuntime.parseUvProgress('Resolved 42 packages in 1.25s'),
        '已解析 42 个依赖包，准备下载…');
    expect(DouyinCreatorRuntime.parseUvProgress('Downloading httpx (78.2KiB)'),
        '正在下载依赖：httpx…');
    expect(DouyinCreatorRuntime.parseUvProgress('Building f2 @ file:///tmp/f2.zip'),
        '正在构建依赖：f2…');
    expect(DouyinCreatorRuntime.parseUvProgress('Prepared 42 packages in 2.10s'),
        '已准备 42 个依赖包，正在安装…');
    expect(DouyinCreatorRuntime.parseUvProgress('Installed 42 packages in 0.45s'),
        '已安装 42 个依赖包，正在验证…');
    expect(DouyinCreatorRuntime.parseUvProgress('unrelated log line'), isNull);
  });
}
