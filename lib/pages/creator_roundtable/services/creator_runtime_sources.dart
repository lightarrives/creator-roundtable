import 'dart:ffi';

/// Centralized registry of runtime download mirrors, versions, artifacts, and SHA-256 digests.
abstract final class CreatorRuntimeSources {
  static const List<String> pypiPackageBases = [
    'https://mirrors.aliyun.com/pypi/packages/',
    'https://mirrors.tuna.tsinghua.edu.cn/pypi/web/packages/',
    'https://files.pythonhosted.org/packages/',
  ];

  static const List<String> githubProxyPrefixes = [
    'https://gh-proxy.org/',
    'https://gh-proxy.com/',
  ];

  static const List<String?> pythonInstallMirrors = [
    'https://mirror.nju.edu.cn/github-release/astral-sh/python-build-standalone',
    'https://gh-proxy.org/https://github.com/astral-sh/python-build-standalone/releases/download',
    'https://gh-proxy.com/https://github.com/astral-sh/python-build-standalone/releases/download',
    null,
  ];

  static List<String> _pypi(String path) => [for (final base in pypiPackageBases) '$base$path'];
  static List<String> _github(String url) => [for (final prefix in githubProxyPrefixes) '$prefix$url', url];

  // Douyin runtime (uv + Python + f2)
  static const String uvVersion = '0.9.26';
  static const String pythonVersion = '3.12.12';
  static const String f2Commit = 'f6be8c0ffba9a127075bbeafe4838716650b6325';
  static const String f2Digest = 'aa670401de6960824db69e70c17292d9bd3124afa579ec2f16cd974943115ab2';
  static const String f2OfficialUrl = 'https://github.com/Johnserf-Seed/f2/archive/$f2Commit.zip';

  static List<String> get f2ArchiveUrls => _github(f2OfficialUrl);

  static const List<String> douyinPypiIndexes = [
    'https://mirrors.aliyun.com/pypi/simple',
    'https://pypi.tuna.tsinghua.edu.cn/simple',
    'https://pypi.org/simple',
  ];

  static ({List<String> urls, String digest})? uvWheelFor(Abi abi) {
    final spec = switch (abi) {
      Abi.macosArm64 => (
          dir: '0d/a2/664a338aefe009f6e38e47455ee2f64a21da7ad431dbcaf8b45d8b1a2b7a',
          digest: '1b012e6c4dfe767f818cbb6f47d02c207c9b0c82fee69a5de6d26ffb26a3ef3c',
          platform: 'macosx_11_0_arm64',
        ),
      Abi.macosX64 => (
          dir: 'a5/8b/68ac5825a615a8697e324f52ac0b92feb47a0ec36a63759c5f2931f0c3a0',
          digest: 'b815e3b26eeed00e00f831343daba7a9d99c1506883c189453bb4d215f54faac',
          platform: 'macosx_10_12_x86_64',
        ),
      Abi.windowsX64 => (
          dir: '07/5d/eb80c6eff2a9f7d5cf35ec84fda323b74aa0054145db28baf72d35a7a301',
          digest: '0315fc321f5644b12118f9928086513363ed9b29d74d99f1539fda1b6b5478ab',
          platform: 'win_amd64',
        ),
      _ => null,
    };
    if (spec == null) return null;
    return (urls: _pypi('${spec.dir}/uv-$uvVersion-py3-none-${spec.platform}.whl'), digest: spec.digest);
  }

  // Transcription runtime (FFmpeg + whisper.cpp + ggml-base.bin)
  static ({List<String> urls, String digest, String platformName})? ffmpegWheelFor(Abi abi) {
    final spec = switch (abi) {
      Abi.macosArm64 => (
          path: '40/5c/f3d8a657d362cc93b81aab8feda487317da5b5d31c0e1fdfd5e986e55d17/imageio_ffmpeg-0.6.0-py3-none-macosx_11_0_arm64.whl',
          digest: 'b1ae3173414b5fc5f538a726c4e48ea97edc0d2cdc11f103afee655c463fa742',
          platformName: 'macos-aarch64-v7.1',
        ),
      Abi.macosX64 => (
          path: 'da/58/87ef68ac83f4c7690961bce288fd8e382bc5f1513860fc7f90a9c1c1c6bf/imageio_ffmpeg-0.6.0-py3-none-macosx_10_9_intel.macosx_10_9_x86_64.whl',
          digest: '9d2baaf867088508d4a3458e61eeb30e945c4ad8016025545f66c4b5aaef0a61',
          platformName: 'macos-x86_64-v7.1',
        ),
      Abi.windowsX64 => (
          path: '2c/c6/fa760e12a2483469e2bf5058c5faff664acf66cadb4df2ad6205b016a73d/imageio_ffmpeg-0.6.0-py3-none-win_amd64.whl',
          digest: '02fa47c83703c37df6bfe4896aab339013f62bf02c5ebf2dce6da56af04ffc0a',
          platformName: 'win-x86_64-v7.1.exe',
        ),
      _ => null,
    };
    if (spec == null) return null;
    return (urls: _pypi(spec.path), digest: spec.digest, platformName: spec.platformName);
  }

  static ({List<String> urls, String digest})? whisperCliFor(Abi abi) {
    const macBase = 'https://github.com/derektu/whisper-cpp-macos-bin/releases/download/v1.8.2';
    final spec = switch (abi) {
      Abi.macosArm64 => (
          url: '$macBase/whisper-cpp-v1.8.2-macos-arm64-metal.zip',
          digest: 'a13ab869ae25c8d1c30c52c5581d3f441bc9000520303bab9e58349ee28b466c',
        ),
      Abi.macosX64 => (
          url: '$macBase/whisper-cpp-v1.8.2-macos-x86_64-accelerate.zip',
          digest: '97876fa94571324da6afdb30897caa3a739e4f7f0bd8744dfdb9f4edc911446f',
        ),
      Abi.windowsX64 => (
          url: 'https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.2/whisper-bin-x64.zip',
          digest: '49dcc16de826f20bd53d44f947a1ae49dfa81f86cad67a64d80820cb192d674a',
        ),
      _ => null,
    };
    if (spec == null) return null;
    return (urls: _github(spec.url), digest: spec.digest);
  }

  static const String _whisperModelPath =
      '/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.bin';

  static const ({List<String> urls, String digest}) whisperModel = (
    urls: ['https://hf-mirror.com$_whisperModelPath', 'https://huggingface.co$_whisperModelPath'],
    digest: '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe',
  );
}
