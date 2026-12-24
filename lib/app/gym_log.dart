import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'router.dart';
import 'theme.dart';

class GymLog extends ConsumerWidget {
  const GymLog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'GymLog',
      debugShowCheckedModeBanner: false,
      locale: const Locale('hr'),
      supportedLocales: const [Locale('hr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: gymTheme(Brightness.light),
      darkTheme: gymTheme(Brightness.dark),
      themeMode: ref.watch(themeProvider),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
