import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'creator_component_installer.dart';
import 'creator_expert_workflow.dart';
import 'creator_runtime_sources.dart';

typedef DouyinRuntimePaths = ({String python, String runner, String directory});

enum DouyinReadStep { checking, preparing, installationTool, localEnvironment, dependencies, reading }

typedef DouyinReadProgress = void Function(DouyinReadStep step, String message);

class DouyinCreatorRuntime {
  DouyinCreatorRuntime({Directory? supportDirectory})
      : _supportDirectory = supportDirectory;

  static final _installing = <String, Future<void>>{};

  final Directory? _supportDirectory;

  Future<DouyinRuntimePaths> prepare(
      String adapter, DouyinReadProgress progress) async {
    final support = _supportDirectory ?? await getApplicationSupportDirectory();
    final root = Directory('${support.path}/community-douyin');
    final tools = Directory(
        '${root.path}/managed-uv${CreatorRuntimeSources.uvVersion}-py${CreatorRuntimeSources.pythonVersion}-${CreatorRuntimeSources.f2Commit}');
    final python = Platform.isWindows
        ? '${tools.path}/env/Scripts/python.exe'
        : '${tools.path}/env/bin/python';
    final marker = File('${tools.path}/ready');
    var setup = _installing[tools.path];
    if (setup == null) {
      setup = _ensureInstalled(support, tools, python, marker, progress);
      _installing[tools.path] = setup;
      try {
        await setup;
      } finally {
        _installing.remove(tools.path);
      }
    } else {
      progress(DouyinReadStep.preparing, '正在等待组件准备完成…');
      await setup;
    }
    final digest = sha256.convert(utf8.encode(adapter));
    final runner = File('${tools.path}/douyin_creator-$digest.py');
    if (!await runner.exists()) {
      final staging = await tools.createTemp('adapter-');
      try {
        final file = File('${staging.path}/adapter.py');
        await file.writeAsString(adapter, flush: true);
        try {
          await file.rename(runner.path);
        } on FileSystemException {
          if (!await runner.exists()) rethrow;
        }
      } finally {
        await staging.delete(recursive: true);
      }
    }
    return (python: python, runner: runner.path, directory: tools.path);
  }

  Future<void> _ensureInstalled(Directory support, Directory tools,
      String python, File marker, DouyinReadProgress progress) async {
    if (await marker.exists() && await File(python).exists()) return;
    if (await marker.exists()) await marker.delete();
    progress(DouyinReadStep.installationTool, '正在准备安装工具…');
    final uv = await _uv(support,
        (message) => progress(DouyinReadStep.installationTool, message));
    await tools.create(recursive: true);
    final environment = {
      'UV_PYTHON_INSTALL_DIR': '${tools.path}/python',
      'UV_CACHE_DIR': '${tools.path}/cache',
      'UV_PYTHON_DOWNLOADS': 'automatic',
      'UV_NO_MODIFY_PATH': '1',
      'UV_HTTP_TIMEOUT': '30',
    };
    progress(DouyinReadStep.localEnvironment, '正在准备本机环境…');
    await _runWithMirrors(
      CreatorRuntimeSources.pythonInstallMirrors,
      DouyinReadStep.localEnvironment,
      '正在切换本机环境下载源…',
      progress,
      (mirror) => _configure(
        uv,
        [
          '--no-config',
          'venv',
          '--no-project',
          '--clear',
          '--managed-python',
          '--python',
          CreatorRuntimeSources.pythonVersion,
          '${tools.path}/env',
        ],
        tools,
        {
          ...environment,
          if (mirror != null) 'UV_PYTHON_INSTALL_MIRROR': mirror,
        },
        const Duration(minutes: 4),
        onOutput: _forwardUvProgress(DouyinReadStep.localEnvironment, progress),
      ),
    );
    progress(DouyinReadStep.dependencies, '正在下载抖音解析源码…');
    final f2Archive = await _f2Archive(
      support,
      (message) => progress(DouyinReadStep.dependencies, message),
    );
    progress(DouyinReadStep.dependencies, '正在解析并安装抖音解析依赖…');
    await _runWithMirrors(
      CreatorRuntimeSources.douyinPypiIndexes,
      DouyinReadStep.dependencies,
      '正在切换抖音解析依赖下载源…',
      progress,
      (pypiIndex) => _configure(
        uv,
        [
          '--no-config',
          'pip',
          'install',
          '--python',
          python,
          '--default-index',
          pypiIndex,
          'f2 @ ${Uri.file(f2Archive)}',
        ],
        tools,
        environment,
        const Duration(minutes: 4),
        onOutput: _forwardUvProgress(DouyinReadStep.dependencies, progress),
      ),
    );
    progress(DouyinReadStep.dependencies, '正在验证抖音解析依赖…');
    await _configure(
        python,
        [
          '-I',
          '-X',
          'utf8',
          '-c',
          'from f2.apps.douyin.handler import DouyinHandler; '
              'from f2.apps.douyin.utils import AwemeIdFetcher',
        ],
        tools,
        environment,
        const Duration(seconds: 30));
    await marker.writeAsString(CreatorRuntimeSources.f2Commit, flush: true);
  }

  static final _ansiEscapePattern = RegExp(r'\x1B\[[0-9;]*[A-Za-z]');
  static final _resolvedPattern = RegExp(r'Resolved (\d+) packages?');
  static final _downloadingPattern = RegExp(r'Downloading ([^\s(]+)');
  static final _buildingPattern = RegExp(r'Building ([^\s(]+)');
  static final _preparedPattern = RegExp(r'Prepared (\d+) packages?');
  static final _installedPattern = RegExp(r'Installed (\d+) packages?');

  static String? parseUvProgress(String line) {
    final text = line.replaceAll(_ansiEscapePattern, '').trim();
    if (text.isEmpty) return null;
    if (text.startsWith('Downloading cpython-')) {
      return '正在下载本机 Python 运行环境…';
    }
    if (text.contains('Creating virtual environment')) {
      return '正在创建本机 Python 虚拟环境…';
    }
    if (_resolvedPattern.firstMatch(text) case final m?) {
      return '已解析 ${m.group(1)} 个依赖包，准备下载…';
    }
    if (_downloadingPattern.firstMatch(text) case final m?) {
      return '正在下载依赖：${m.group(1)}…';
    }
    if (_buildingPattern.firstMatch(text) case final m?) {
      return '正在构建依赖：${m.group(1)}…';
    }
    if (_preparedPattern.firstMatch(text) case final m?) {
      return '已准备 ${m.group(1)} 个依赖包，正在安装…';
    }
    if (_installedPattern.firstMatch(text) case final m?) {
      return '已安装 ${m.group(1)} 个依赖包，正在验证…';
    }
    return null;
  }

  void Function(String line) _forwardUvProgress(
      DouyinReadStep step, DouyinReadProgress progress) {
    String? lastMessage;
    return (line) {
      final parsed = parseUvProgress(line);
      if (parsed != null && parsed != lastMessage) {
        lastMessage = parsed;
        progress(step, parsed);
      }
    };
  }

  Future<void> _runWithMirrors<T>(
    List<T> sources,
    DouyinReadStep step,
    String switchMessage,
    DouyinReadProgress progress,
    Future<void> Function(T source) run,
  ) async {
    for (var i = 0; i < sources.length; i++) {
      if (i > 0) progress(step, switchMessage);
      try {
        await run(sources[i]);
        return;
      } on CreatorWorkflowException {
        if (i == sources.length - 1) rethrow;
      }
    }
  }

  Future<String> _f2Archive(
      Directory support, void Function(String) progress) {
    return CreatorComponentInstaller('community-douyin/components',
            supportDirectory: support)
        .prepare(
      label: '抖音解析源码',
      url: CreatorRuntimeSources.f2ArchiveUrls.first,
      fallbackUrls: CreatorRuntimeSources.f2ArchiveUrls.sublist(1),
      digest: CreatorRuntimeSources.f2Digest,
      output: 'f2-${CreatorRuntimeSources.f2Commit}.zip',
      progress: progress,
    );
  }

  Future<String> _uv(Directory support, void Function(String) progress) {
    final spec = CreatorRuntimeSources.uvWheelFor(Abi.current());
    if (spec == null) {
      throw const CreatorWorkflowException('当前系统暂不支持抖音作品解析。');
    }
    final executable = Platform.isWindows ? 'uv.exe' : 'uv';
    return CreatorComponentInstaller('community-douyin/components',
            supportDirectory: support)
        .prepare(
      label: '安装工具',
      url: spec.urls.first,
      fallbackUrls: spec.urls.sublist(1),
      digest: spec.digest,
      output: executable,
      archiveEntry:
          'uv-${CreatorRuntimeSources.uvVersion}.data/scripts/$executable',
      progress: progress,
    );
  }

  Future<void> _configure(
    String executable,
    List<String> arguments,
    Directory tools,
    Map<String, String> environment,
    Duration timeout, {
    void Function(String line)? onOutput,
  }) async {
    final Process process;
    try {
      process = await Process.start(executable, arguments,
          workingDirectory: tools.path, environment: environment);
    } on ProcessException {
      throw const CreatorWorkflowException('抖音解析组件无法启动，请检查本机权限后重试。');
    }
    final buffer = StringBuffer();
    final stderrSub = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((chunk) {
      if (onOutput == null) return;
      buffer.write(chunk);
      final text = buffer.toString();
      var start = 0;
      for (var i = 0; i < text.length; i++) {
        final code = text.codeUnitAt(i);
        if (code == 10 || code == 13) {
          if (i > start) onOutput(text.substring(start, i));
          start = i + 1;
        }
      }
      if (start > 0) {
        buffer
          ..clear()
          ..write(text.substring(start));
      }
    });
    final stderrDone = stderrSub.asFuture<void>();
    try {
      final stdout = process.stdout.drain<void>();
      await process.stdin.close();
      final exitCode = await process.exitCode.timeout(timeout);
      await Future.wait([stdout, stderrDone]);
      if (onOutput != null && buffer.isNotEmpty) {
        onOutput(buffer.toString());
      }
      if (exitCode != 0) {
        throw const CreatorWorkflowException('抖音解析组件准备失败，请检查网络和磁盘空间后重试。');
      }
    } on TimeoutException {
      process.kill();
      unawaited(stderrSub.cancel());
      throw const CreatorWorkflowException('抖音解析组件准备超时，请重试。');
    }
  }
}
