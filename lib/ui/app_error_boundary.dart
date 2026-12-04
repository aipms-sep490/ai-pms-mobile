import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Installs release-safe global Flutter & async error handlers and replaces
/// Flutter's blank grey box in release builds with a clean Vietnamese recovery card.
void installReleaseErrorBoundary() {
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kReleaseMode) {
      debugPrint('[AI-PMS] Unhandled UI error: ${details.exceptionAsString()}');
      return;
    }
    previousFlutterError?.call(details);
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (kReleaseMode) {
      debugPrint('[AI-PMS] Unhandled async error: $error');
      return true;
    }
    return false;
  };

  if (kReleaseMode) {
    ErrorWidget.builder = (FlutterErrorDetails _) =>
        const ReleaseErrorFallbackCard();
  }
}

/// Clean WCAG-compliant fallback card rendered instead of an empty grey error box in release builds.
class ReleaseErrorFallbackCard extends StatelessWidget {
  const ReleaseErrorFallbackCard({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.dangerSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.dangerBorder),
        ),
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: AppColors.danger,
              ),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Đã xảy ra sự cố hiển thị nhỏ. Vui lòng kéo làm mới hoặc quay lại màn hình trước.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: AppColors.danger,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
