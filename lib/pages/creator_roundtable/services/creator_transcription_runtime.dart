import 'dart:ffi';
import 'dart:io';

import 'creator_component_installer.dart';
import 'creator_expert_workflow.dart';
import 'creator_runtime_sources.dart';

class CreatorTranscriptionRuntime {
  CreatorTranscriptionRuntime({Directory? supportDirectory})
      : _installer = CreatorComponentInstaller('creator-transcription',
            supportDirectory: supportDirectory);

  final CreatorComponentInstaller _installer;

  Future<String> ffmpeg(void Function(String) progress) {
    final spec = CreatorRuntimeSources.ffmpegWheelFor(Abi.current());
    if (spec == null) throw _unsupportedPlatform;
    return _installer.prepare(
      label: '媒体处理组件',
      url: spec.urls.first,
      fallbackUrls: spec.urls.sublist(1),
      digest: spec.digest,
      output: Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg',
      archiveEntry: 'imageio_ffmpeg/binaries/ffmpeg-${spec.platformName}',
      progress: progress,
    );
  }

  Future<String> whisper(void Function(String) progress) {
    final spec = CreatorRuntimeSources.whisperCliFor(Abi.current());
    if (spec == null) throw _unsupportedPlatform;
    final executable = Platform.isWindows ? 'whisper-cli.exe' : 'whisper-cli';
    return _installer.prepare(
      label: '语音识别组件',
      url: spec.urls.first,
      fallbackUrls: spec.urls.sublist(1),
      digest: spec.digest,
      output: executable,
      archiveEntry: Platform.isWindows ? 'Release/$executable' : executable,
      windowsWhisperLibraries: Platform.isWindows,
      progress: progress,
    );
  }

  Future<String> model(void Function(String) progress) {
    final spec = CreatorRuntimeSources.whisperModel;
    return _installer.prepare(
      label: '本机多语种模型',
      url: spec.urls.first,
      fallbackUrls: spec.urls.sublist(1),
      digest: spec.digest,
      output: 'ggml-base.bin',
      progress: progress,
    );
  }

  static const _unsupportedPlatform =
      CreatorWorkflowException('当前系统暂不支持本机语音转写，可导入字幕。');
}
