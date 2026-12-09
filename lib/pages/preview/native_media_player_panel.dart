import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';

import 'attachment_preview_header.dart';
import 'attachment_preview_target.dart';
import 'chat_artifact_download.dart';

/// Native video/audio player backed by libmpv (`media_kit`), supporting
/// arbitrary file sizes via streaming decode without loading media into memory.
class NativeMediaPlayerPanel extends StatefulWidget {
  const NativeMediaPlayerPanel({
    super.key,
    required this.target,
    required this.onClose,
    this.audio = false,
    this.onExpand,
    this.onOpenExternal,
    this.expanded = false,
    this.showHeader = true,
    this.showIdentity = true,
    this.showFooterActions = false,
    this.footerLeading,
    this.mediaBorderRadius,
    this.useStandardCloseButton = false,
    this.trailingInset,
  });

  /// Optional test hook to avoid loading native libmpv libraries in widget tests.
  @visibleForTesting
  static Widget Function(
    BuildContext context,
    AttachmentPreviewTarget target,
    bool audio,
  )? debugPlayerBuilder;

  final AttachmentPreviewTarget target;
  final bool audio;
  final VoidCallback onClose;
  final VoidCallback? onExpand;
  final VoidCallback? onOpenExternal;
  final bool expanded;
  final bool showHeader;
  final bool showIdentity;
  final bool showFooterActions;
  final Widget? footerLeading;
  final BorderRadius? mediaBorderRadius;
  final bool useStandardCloseButton;
  final double? trailingInset;

  @override
  State<NativeMediaPlayerPanel> createState() => _NativeMediaPlayerPanelState();
}

class _NativeMediaPlayerPanelState extends State<NativeMediaPlayerPanel> {
  static const _rates = <double>[0.75, 1.0, 1.25, 1.5, 2.0];

  Player? _player;
  VideoController? _videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  int _generation = 0;
  int? _byteLength;
  String? _localPath;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  bool _playing = false;
  bool _buffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 100.0;
  double _rate = 1.0;
  double? _scrubSeconds;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NativeMediaPlayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target || oldWidget.audio != widget.audio) {
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    _disposePlayer();
    super.dispose();
  }

  void _disposePlayer() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) {
      unawaited(player.dispose());
    }
  }

  ({String source, String? localPath, int? byteLength}) _resolveSource() {
    final raw = widget.target.url.trim();
    if (raw.isEmpty) throw const FormatException('媒体地址为空');

    final directFile = File(raw);
    if (directFile.existsSync()) {
      return (
        source: directFile.path,
        localPath: directFile.path,
        byteLength: directFile.lengthSync(),
      );
    }

    final uri = tryParsePreviewUri(raw);
    if (uri == null) throw const FormatException('媒体地址格式无效');

    if (uri.scheme == 'file') {
      final file = File.fromUri(uri);
      if (!file.existsSync()) {
        throw StateError('本机媒体文件不存在');
      }
      return (
        source: file.path,
        localPath: file.path,
        byteLength: file.lengthSync(),
      );
    }

    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return (source: raw, localPath: null, byteLength: null);
    }

    throw const FormatException('不支持的媒体地址');
  }

  Future<void> _load() async {
    final generation = ++_generation;
    _disposePlayer();
    setState(() {
      _loading = true;
      _error = null;
      _byteLength = null;
      _localPath = null;
      _playing = false;
      _buffering = false;
      _position = Duration.zero;
      _duration = Duration.zero;
      _rate = 1.0;
      _scrubSeconds = null;
    });

    try {
      final resolved = _resolveSource();
      if (!mounted || generation != _generation) return;

      if (NativeMediaPlayerPanel.debugPlayerBuilder != null) {
        setState(() {
          _byteLength = resolved.byteLength;
          _localPath = resolved.localPath;
          _loading = false;
        });
        return;
      }

      final player = Player(
        configuration: const PlayerConfiguration(
          title: 'Creator Roundtable Media',
        ),
      );
      final videoController = widget.audio ? null : VideoController(player);
      _player = player;
      _videoController = videoController;

      _subscriptions.addAll([
        player.stream.playing.listen((playing) {
          if (mounted && generation == _generation) {
            setState(() => _playing = playing);
          }
        }),
        player.stream.buffering.listen((buffering) {
          if (mounted && generation == _generation) {
            setState(() => _buffering = buffering);
          }
        }),
        player.stream.position.listen((position) {
          if (mounted && generation == _generation) {
            setState(() => _position = position);
          }
        }),
        player.stream.duration.listen((duration) {
          if (mounted && generation == _generation) {
            setState(() => _duration = duration);
          }
        }),
        player.stream.volume.listen((volume) {
          if (mounted && generation == _generation) {
            setState(() => _volume = volume);
          }
        }),
        player.stream.rate.listen((rate) {
          if (mounted && generation == _generation) {
            setState(() => _rate = rate);
          }
        }),
        player.stream.error.listen((message) {
          if (mounted && generation == _generation && message.trim().isNotEmpty) {
            setState(() {
              _error = '媒体播放失败：$message';
              _loading = false;
            });
          }
        }),
      ]);

      await player.open(Media(resolved.source), play: false);
      if (!mounted || generation != _generation) return;

      setState(() {
        _byteLength = resolved.byteLength;
        _localPath = resolved.localPath;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _disposePlayer();
      setState(() {
        _error = error is StateError
            ? error.message.toString()
            : error is FormatException
                ? error.message
                : '本机播放器初始化失败，请重试或在外部打开。';
        _loading = false;
      });
    }
  }

  Future<void> _download({bool external = false}) async {
    if (_saving) return;
    if (external) {
      if (widget.onOpenExternal != null) {
        widget.onOpenExternal!();
        return;
      }
      final localPath = _localPath;
      if (localPath != null) {
        final opened = Platform.isMacOS
            ? (await Process.run('open', [localPath])).exitCode == 0
            : await launchUrl(
                Uri.file(localPath),
                mode: LaunchMode.externalApplication,
              );
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('无法在外部应用中打开该媒体文件。')),
          );
        }
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final localPath = _localPath;
      if (localPath != null && !external) {
        final name = widget.target.name.isEmpty ? 'media.mp4' : widget.target.name;
        final location = await getSaveLocation(suggestedName: name);
        if (location != null) {
          await File(localPath).copy(location.path);
        }
      } else {
        await downloadChatArtifact(
          context,
          widget.target,
          openAfterSave: external,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message.toString()
                  : '保存媒体文件失败，请稍后重试。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cycleRate() {
    final player = _player;
    if (player == null) return;
    final currentIndex = _rates.indexWhere((r) => (r - _rate).abs() < 0.05);
    final nextRate = _rates[(currentIndex + 1) % _rates.length];
    unawaited(player.setRate(nextRate));
  }

  String _formatRate(double rate) {
    final text = rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2);
    return '${text.replaceFirst(RegExp(r'0$'), '')}x';
  }

  String _formatDuration(Duration value) {
    final totalSeconds = value.inSeconds.clamp(0, 359999);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  Widget _buildVideoStage(BuildContext context) {
    final controller = _videoController;
    if (controller == null) {
      return const Center(child: CupertinoActivityIndicator());
    }

    final rateButton = Tooltip(
      message: '切换播放倍速',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('native-video-rate-button'),
          onTap: _cycleRate,
          borderRadius: BorderRadius.circular(6),
          hoverColor: Colors.white.withValues(alpha: 0.14),
          splashColor: Colors.white.withValues(alpha: 0.2),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            child: Text(
              _formatRate(_rate),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );

    final themeData = MaterialDesktopVideoControlsThemeData(
      bottomButtonBar: [
        const MaterialDesktopPlayOrPauseButton(),
        const MaterialDesktopVolumeButton(),
        const MaterialDesktopPositionIndicator(),
        const Spacer(),
        rateButton,
        const MaterialDesktopFullscreenButton(),
      ],
      seekBarThumbColor: Theme.of(context).colorScheme.primary,
      seekBarPositionColor: Theme.of(context).colorScheme.primary,
    );

    return MaterialDesktopVideoControlsTheme(
      normal: themeData,
      fullscreen: themeData,
      child: ColoredBox(
        color: Colors.black,
        child: Video(
          controller: controller,
          controls: MaterialDesktopVideoControls,
        ),
      ),
    );
  }

  Widget _buildAudioStage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalSeconds =
        _duration.inMilliseconds > 0 ? _duration.inMilliseconds / 1000.0 : 0.0;
    final currentSeconds = _scrubSeconds ??
        (_position.inMilliseconds / 1000.0).clamp(0.0, totalSeconds > 0 ? totalSeconds : 0.0);

    return Container(
      color: scheme.surfaceContainerLowest,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  FilledButton(
                    onPressed: _player == null
                        ? null
                        : () => unawaited(_player!.playOrPause()),
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(42, 42),
                    ),
                    child: _buffering
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _playing
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            size: 18,
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            value: totalSeconds > 0
                                ? currentSeconds.clamp(0.0, totalSeconds)
                                : 0.0,
                            max: totalSeconds > 0 ? totalSeconds : 1.0,
                            onChanged: totalSeconds > 0
                                ? (value) => setState(() => _scrubSeconds = value)
                                : null,
                            onChangeEnd: totalSeconds > 0
                                ? (value) {
                                    setState(() => _scrubSeconds = null);
                                    unawaited(
                                      _player?.seek(
                                        Duration(
                                          milliseconds: (value * 1000).round(),
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _formatDuration(
                                  Duration(
                                    milliseconds: (currentSeconds * 1000).round(),
                                  ),
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                _formatDuration(_duration),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _cycleRate,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: Text(_formatRate(_rate)),
                  ),
                  IconButton(
                    tooltip: _volume > 0 ? '静音' : '取消静音',
                    onPressed: _player == null
                        ? null
                        : () => unawaited(
                              _player!.setVolume(_volume > 0 ? 0.0 : 100.0),
                            ),
                    icon: Icon(
                      _volume > 0
                          ? CupertinoIcons.volume_up
                          : CupertinoIcons.volume_off,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_error != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.audio
                    ? CupertinoIcons.music_note_2
                    : CupertinoIcons.play_rectangle,
                size: 36,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                  FilledButton(
                    onPressed: () => _download(external: true),
                    child: const Text('外部打开'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_loading) {
      return const Center(child: CupertinoActivityIndicator());
    }

    final debugBuilder = NativeMediaPlayerPanel.debugPlayerBuilder;
    if (debugBuilder != null) {
      return debugBuilder(context, widget.target, widget.audio);
    }

    return widget.audio ? _buildAudioStage(context) : _buildVideoStage(context);
  }

  String get _formattedSize {
    final bytes = _byteLength;
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _buildFooterBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, VoidCallback? callback) =>
        IconButton(
          tooltip: label,
          onPressed: callback,
          icon: Icon(icon, size: 15),
          color: colors.onSurfaceVariant,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 26, height: 26),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            hoverColor: colors.onSurfaceVariant.withValues(alpha: .08),
          ),
        );
    final sizeText = _formattedSize;
    return Padding(
      key: const ValueKey('native-media-footer-actions'),
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (widget.footerLeading != null)
            Expanded(child: widget.footerLeading!)
          else
            const Spacer(),
          const SizedBox(width: 8),
          if (sizeText.isNotEmpty) ...[
            Text(
              sizeText,
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 6),
          ],
          action(CupertinoIcons.refresh, '重新加载', _load),
          action(CupertinoIcons.arrow_down_to_line, '下载', _download),
          action(CupertinoIcons.xmark, '关闭预览', widget.onClose),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget stage = _buildBody(context);
    if (widget.mediaBorderRadius != null) {
      stage = ClipRRect(
        borderRadius: widget.mediaBorderRadius!,
        child: stage,
      );
    }
    return Material(
      color: widget.showFooterActions ? Colors.transparent : scheme.surface,
      child: Column(
        children: [
          if (widget.showHeader)
            AttachmentPreviewHeader(
              target: widget.target,
              byteLength: _byteLength,
              onReload: _load,
              onDownload: _download,
              onExpand: widget.onExpand,
              onOpenExternal: widget.onOpenExternal,
              onClose: widget.onClose,
              showIdentity: widget.showIdentity,
              useStandardCloseButton: widget.useStandardCloseButton,
              expanded: widget.expanded,
              trailingInset: widget.trailingInset ?? 0,
            ),
          Expanded(child: stage),
          if (widget.showFooterActions) _buildFooterBar(context),
        ],
      ),
    );
  }
}
