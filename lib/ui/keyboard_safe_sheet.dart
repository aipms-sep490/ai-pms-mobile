import 'preferences.dart';

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Owns [TextEditingController] instances for a modal bottom sheet or dialog
/// and disposes them strictly in [State.dispose] after route exit animations
/// complete, preventing `TextEditingController was used after being disposed`.
class TextControllerScope extends StatefulWidget {
  const TextControllerScope({
    super.key,
    required this.initialValues,
    required this.builder,
  });

  final List<String> initialValues;
  final Widget Function(
    BuildContext context,
    List<TextEditingController> controllers,
  )
  builder;

  @override
  State<TextControllerScope> createState() => _TextControllerScopeState();
}

class _TextControllerScopeState extends State<TextControllerScope> {
  late final List<TextEditingController> _controllers = [
    for (final text in widget.initialValues) TextEditingController(text: text),
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controllers);
}

/// Shared keyboard-safe bottom sheet scaffold guaranteeing zero overflow on
/// 320dp viewports, landscape orientation, and 2.0x text scaling with open IME.
class KeyboardSafeSheet extends StatelessWidget {
  const KeyboardSafeSheet({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.leadingIcon,
    this.maxHeightFraction = 0.90,
    this.showCloseButton = true,
    this.onClose,
    this.footer,
    this.contentPadding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final IconData? leadingIcon;
  final double maxHeightFraction;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final Widget? footer;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final insetBottom = media.viewInsets.bottom;
    final maxHeight = media.size.height * maxHeightFraction;
    return Padding(
      padding: EdgeInsets.only(bottom: insetBottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final headerWidget = title == null
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 6, 12, 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (leadingIcon != null) ...[
                                Icon(
                                  leadingIcon,
                                  size: 20,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        title!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge,
                                      ),
                                    ),
                                    if (subtitle != null &&
                                        subtitle!.trim().isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (showCloseButton)
                                IconButton(
                                  tooltip: context.tr('Đóng'),
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  onPressed:
                                      onClose ?? () => Navigator.pop(context),
                                  icon: const Icon(Icons.close),
                                ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                    );
              final footerWidget = footer == null
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(height: 1),
                        Container(
                          color: context.pmsSurface,
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                          child: footer!,
                        ),
                      ],
                    );
              // Under cramped landscape + IME viewports or tall multi-action footers,
              // let header & footer scroll together with content so RenderFlex never overflows.
              if (constraints.maxHeight < 360) {
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?headerWidget,
                      Padding(padding: contentPadding, child: child),
                      ?footerWidget,
                    ],
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?headerWidget,
                  Flexible(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: contentPadding,
                      child: child,
                    ),
                  ),
                  ?footerWidget,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Propagates offline read-only state down the widget subtree so write controls
/// (create/edit/submit buttons) can gracefully disable while showing cached data.
class OfflineReadOnlyScope extends InheritedWidget {
  const OfflineReadOnlyScope({
    super.key,
    required this.isOffline,
    required super.child,
  });

  final bool isOffline;

  static bool isOfflineOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<OfflineReadOnlyScope>()
          ?.isOffline ??
      false;

  @override
  bool updateShouldNotify(covariant OfflineReadOnlyScope oldWidget) =>
      oldWidget.isOffline != isOffline;
}
