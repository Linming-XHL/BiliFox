import 'package:flutter/widgets.dart';

class LaunchSplash extends StatelessWidget {
  const LaunchSplash({required this.onReady, super.key});

  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xffe9dcaa),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth == 0 || constraints.maxHeight == 0) {
            return const SizedBox.shrink();
          }
          final ratio = constraints.maxWidth / constraints.maxHeight;
          final (name, artworkRatio) = switch (ratio) {
            < 0.50 => ('portrait_9x20', 9 / 20),
            < 0.65 => ('portrait_9x16', 9 / 16),
            < 1 => ('portrait_3x4', 3 / 4),
            < 1.46 => ('landscape_4x3', 4 / 3),
            < 1.69 => ('landscape_16x10', 16 / 10),
            _ => ('landscape_16x9', 16 / 9),
          };
          // Preserve the composition in unusually tall or wide windows.
          final fit = (ratio / artworkRatio - 1).abs() <= 0.08
              ? BoxFit.cover
              : BoxFit.contain;
          return SizedBox.expand(
            child: Image.asset(
              'assets/images/splash/$name.webp',
              fit: fit,
              excludeFromSemantics: true,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (frame != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onReady(),
                  );
                }
                return child;
              },
              errorBuilder: (context, error, stackTrace) {
                onReady();
                return const SizedBox.shrink();
              },
            ),
          );
        },
      ),
    );
  }
}
