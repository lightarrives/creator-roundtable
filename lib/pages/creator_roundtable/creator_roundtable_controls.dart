import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:zhiban_ui/widgets/ui_icon_button.dart';

import '../local_workspace/services/local_workspace_store.dart';
import '../../widgets/ui/ui_network_image.dart';

const roundtableControlHeight = 36.0;
const roundtableActionHeight = 32.0;
const roundtableControlRadius = 10.0;
const roundtableCreatorActionRadius = BorderRadius.all(Radius.circular(7));
const roundtableComposerGap = 8.0;
const roundtableQuestionHint = '向圆桌专家提问…';

const _roundtableControlShape = WidgetStatePropertyAll<OutlinedBorder>(
  RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(roundtableControlRadius)),
  ),
);

const roundtableTextControlStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, roundtableActionHeight)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 13)),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
  shape: _roundtableControlShape,
);

const roundtableCreatorActionShape = WidgetStatePropertyAll<OutlinedBorder>(
  RoundedRectangleBorder(borderRadius: roundtableCreatorActionRadius),
);

final roundtableCreatorActionStyle = roundtableTextControlStyle.copyWith(
  shape: roundtableCreatorActionShape,
);

const roundtableIconControlStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size.square(roundtableActionHeight)),
  fixedSize: WidgetStatePropertyAll(Size.square(roundtableActionHeight)),
  padding: WidgetStatePropertyAll(EdgeInsets.zero),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
  iconSize: WidgetStatePropertyAll(16),
  shape: _roundtableControlShape,
);

Widget roundtableCreatorAvatar(LocalRow creator, double size) {
  final url = '${creator['avatar_url'] ?? ''}'.trim();
  final fallback = CircleAvatar(
    radius: size / 2,
    child: Text('${creator['name']}'.trim().characters.firstOrNull ?? '博'),
  );
  if (url.isEmpty) return fallback;
  return UiNetworkImage(
    imageUrl: url,
    width: size,
    height: size,
    borderRadius: size / 2,
    httpHeaders: const {},
    placeholderBuilder: (_, __) => fallback,
    errorBuilder: (_, __, ___) => fallback,
  );
}

class RoundtableCitationExcerpt extends StatelessWidget {
  const RoundtableCitationExcerpt({
    super.key,
    required this.excerpt,
    required this.archived,
    required this.onOpen,
  });

  final Widget excerpt;
  final bool archived;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFF007287);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: excerpt),
        const SizedBox(width: 3),
        UiIconButton(
          icon: CupertinoIcons.arrow_up_right,
          iconSize: 12,
          size: 24,
          tooltip: archived ? '查看归档作品' : '打开原作品',
          color: color,
          hoverColor: color.withValues(alpha: .08),
          onTap: onOpen,
        ),
      ],
    );
  }
}

class RoundtableExpertControl extends StatelessWidget {
  const RoundtableExpertControl({
    super.key,
    required this.experts,
    required this.onPressed,
    this.avatarBuilder,
  });

  final List<LocalRow> experts;
  final VoidCallback? onPressed;
  final Widget Function(LocalRow, double)? avatarBuilder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const avatarSize = 20.0;
    return TextButton(
      onPressed: onPressed,
      style: roundtableTextControlStyle.copyWith(
        minimumSize: const WidgetStatePropertyAll(
          Size(0, roundtableControlHeight),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return const Color(0xFFF1F5F8);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed)) {
            return const Color(0xFFE2F2F6);
          }
          return const Color(0xFFEEF7F9);
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? scheme.onSurface.withValues(alpha: .38)
                : const Color(0xFF193A46)),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: states.contains(WidgetState.disabled)
                  ? const Color(0xFFE2EAF0)
                  : states.contains(WidgetState.hovered)
                      ? const Color(0xFFBFE0E9)
                      : const Color(0xFFD7EAEF),
            )),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final expert in experts.take(3))
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child: ExcludeSemantics(
                child: avatarBuilder?.call(expert, avatarSize) ??
                    CircleAvatar(
                      radius: avatarSize / 2,
                      child: Text(
                        '${expert['name'] ?? ''}'
                                .trim()
                                .characters
                                .firstOrNull ??
                            '博',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
              ),
            ),
          if (experts.isNotEmpty) const SizedBox(width: 4),
          Text(experts.isEmpty ? '选择专家' : '${experts.length} 位专家'),
        ],
      ),
    );
  }
}
