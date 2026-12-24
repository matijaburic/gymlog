import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const lime = Color(0xFFC3F75A);
const ink = Color(0xFF101113);
const _darkKey = 'darkMode';

Future<SharedPreferencesWithCache?> loadThemePreferences() async {
  try {
    return await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: {_darkKey},
      ),
    );
  } on Exception {
    // Browsers may block access to local storage.
    return null;
  }
}

final preferencesProvider = Provider<SharedPreferencesWithCache?>(
  (ref) => null,
);
final themeProvider = NotifierProvider<ThemeController, ThemeMode>(
  ThemeController.new,
);

class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final dark = ref.watch(preferencesProvider)?.getBool(_darkKey) ?? true;
    return dark ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> setDark(bool dark) async {
    state = dark ? ThemeMode.dark : ThemeMode.light;
    try {
      await ref.read(preferencesProvider)?.setBool(_darkKey, dark);
    } on Exception {
      // The selected theme remains usable for this session.
    }
  }
}

ThemeData gymTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: lime, brightness: brightness)
      .copyWith(
        primary: dark ? lime : const Color(0xFF416500),
        onPrimary: dark ? ink : Colors.white,
        secondary: dark ? const Color(0xFFBCABFF) : const Color(0xFF6745BD),
        surface: dark ? ink : const Color(0xFFF5F6F2),
        surfaceContainer: dark ? const Color(0xFF1D1F22) : Colors.white,
        onSurface: dark ? const Color(0xFFF6F7F9) : ink,
        onSurfaceVariant: dark
            ? const Color(0xFFB2B4BC)
            : const Color(0xFF555861),
        outlineVariant: dark
            ? const Color(0xFF303238)
            : const Color(0xFFE0E2DE),
      );
  return ThemeData(
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: scheme.surface,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.primary.withValues(alpha: .13),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 25,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Manrope',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}
