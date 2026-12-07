import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import '../../models/llm_model_option.dart';
import '../model_service/widgets/add_provider_dialog.dart' show ProviderIcon;

Widget? conversationModelPlatform(BuildContext context, LlmModelOption model) {
  if (model.providerName.isEmpty) return null;
  return Tooltip(
    message: '模型平台：${model.providerName}',
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 105),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        ProviderIcon(
            iconAssetPath: model.providerIconAssetPath,
            name: model.providerName,
            size: 20),
        const SizedBox(width: 8),
        Flexible(
            child: Text(model.providerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurface))),
      ]),
    ),
  );
}

Widget conversationModelIcon(BuildContext context, String id,
    {double size = 24}) {
  final name = id.toLowerCase().split('/').last;
  final provider = name.startsWith('claude')
      ? 'anthropic'
      : name.startsWith('gemini')
          ? 'google'
          : name.startsWith('deepseek')
              ? 'deepseek'
              : name.startsWith('qwen')
                  ? 'qwen'
                  : name.startsWith('kimi') || name.startsWith('moonshot')
                      ? 'moonshot'
                      : name.startsWith('gpt-') ||
                              RegExp(r'^o[1-9](?:-|$)').hasMatch(name)
                          ? 'openai'
                          : null;
  return provider == null
      ? Icon(CupertinoIcons.sparkles,
          size: size, color: Theme.of(context).colorScheme.primary)
      : ProviderIcon(
          iconAssetPath: 'assets/icons/providers/$provider.svg',
          name: id,
          size: size);
}

class AgentMenuRow extends StatelessWidget {
  const AgentMenuRow(
      {super.key,
      required this.title,
      this.subtitle,
      this.icon,
      this.leading,
      this.trailing,
      this.selected = false,
      this.badge,
      this.color});
  final String title;
  final String? subtitle, badge;
  final IconData? icon;
  final Widget? leading, trailing;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: BoxDecoration(
            color: selected ? scheme.primary.withValues(alpha: .08) : null,
            borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          if (leading != null || icon != null) ...[
            leading ?? Icon(icon, size: 22, color: color ?? scheme.primary),
            const SizedBox(width: 10)
          ],
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                Wrap(
                    spacing: 7,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: color ??
                                  (selected
                                      ? scheme.primary
                                      : scheme.onSurface))),
                      if (badge != null)
                        Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: .1),
                                borderRadius: BorderRadius.circular(4)),
                            child: Text(badge!,
                                style: TextStyle(
                                    fontSize: 10, color: scheme.primary))),
                    ]),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: scheme.onSurfaceVariant))
                ],
              ])),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!
          ],
          if (selected) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.checkmark, size: 16, color: scheme.primary)
          ],
        ]));
  }
}

class AgentControlButton extends StatelessWidget {
  const AgentControlButton(
      {super.key,
      required this.label,
      required this.icon,
      required this.onPressed,
      this.leading,
      this.height,
      this.color,
      this.expanded = false,
      this.compact = false});
  final bool expanded;
  final bool compact;
  final String label;
  final IconData icon;
  final Widget? leading;
  final VoidCallback? onPressed;
  final Color? color;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
            foregroundColor:
                color ?? (expanded ? scheme.primary : scheme.onSurface),
            backgroundColor: (expanded || compact)
                ? accent.withValues(alpha: .08)
                : scheme.surface,
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : height == null ? 14 : 10),
            minimumSize: Size(0, height ?? (compact ? 26 : 42)),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            side: BorderSide(
                width: expanded ? 1.2 : 1,
                color: expanded
                    ? accent.withValues(alpha: .65)
                    : compact
                        ? accent.withValues(alpha: .3)
                        : color?.withValues(alpha: .4) ??
                            UiFieldStyle.enabledBorderColor(scheme)),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(compact ? 999 : 9))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Opacity(
              opacity: onPressed == null ? .45 : 1,
              child: leading ??
                  Icon(icon,
                      size: compact || height != null ? 16 : 22,
                      color: accent)),
          SizedBox(width: compact ? 5 : 10),
          Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: compact ? 12 : 13,
                      fontWeight: FontWeight.w500))),
          SizedBox(width: compact ? 5 : 8),
          Icon(
              expanded
                  ? CupertinoIcons.chevron_up
                  : CupertinoIcons.chevron_down,
              size: 12),
        ]));
  }
}
