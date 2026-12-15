import 'package:flutter/material.dart';

ThemeData instrumentTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xff006968),
    brightness: brightness,
    primary: dark ? const Color(0xff80ddd0) : const Color(0xff006961),
    primaryContainer: dark ? const Color(0xff214e49) : const Color(0xffd8efeb),
    onPrimaryContainer: dark
        ? const Color(0xffaff4eb)
        : const Color(0xff004f49),
    surface: dark ? const Color(0xff15232c) : Colors.white,
  );
  final base = ThemeData(colorScheme: colors, useMaterial3: true);
  final text = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  final inputBorder = UnderlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide.none,
  );
  final button = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
    shape: WidgetStatePropertyAll(shape),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    ),
  );
  return base.copyWith(
    scaffoldBackgroundColor: dark
        ? const Color(0xff0c171f)
        : const Color(0xfff2f5f7),
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 50,
      titleSpacing: 14,
      centerTitle: false,
      titleTextStyle: text.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 17,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 66,
      backgroundColor: colors.surface,
      elevation: 0,
      indicatorColor: dark ? const Color(0xff204942) : const Color(0xffd8efeb),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: shape,
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 12),
      horizontalTitleGap: 10,
      minVerticalPadding: 6,
      minTileHeight: 48,
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    inputDecorationTheme: InputDecorationTheme(
      errorMaxLines: 3,
      helperMaxLines: 3,
      filled: true,
      fillColor: colors.surface,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    ),
    dialogTheme: DialogThemeData(
      shape: shape,
      backgroundColor: dark ? const Color(0xff0c171f) : const Color(0xfff2f5f7),
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: shape,
      color: colors.surface,
      elevation: 4,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

const instrumentInk = Color(0xff102c3c);
const instrumentMint = Color(0xff8ce6d2);
const numericStyle = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
  fontWeight: FontWeight.w700,
);

class MeasureBar extends StatelessWidget {
  const MeasureBar({
    super.key,
    required this.ready,
    required this.busy,
    required this.measure,
    required this.connect,
    this.cancel,
    this.message = '',
    this.retry,
    this.retryLabel = 'Retry save',
    this.locked = false,
    this.error = false,
  });
  final bool ready, busy, locked, error;
  final VoidCallback measure, connect;
  final VoidCallback? cancel, retry;
  final String message, retryLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 640;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (message.isNotEmpty && !wide)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: error || retry != null
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              Row(
                children: [
                  if (wide && message.isNotEmpty)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: error || retry != null
                                    ? colors.error
                                    : colors.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: locked || busy
                          ? null
                          : ready
                          ? measure
                          : connect,
                      icon: Icon(ready ? Icons.my_location : Icons.bluetooth),
                      label: Text(
                        busy
                            ? 'Measuring…'
                            : ready
                            ? 'Capture new reading'
                            : 'Connect laser measure',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  if (cancel != null)
                    TextButton(onPressed: cancel, child: const Text('Cancel')),
                  if (retry != null)
                    TextButton(onPressed: retry, child: Text(retryLabel)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
