import 'package:material_ui/material_ui.dart';

enum Destination {
  home('/', 'Početna', Icons.home_outlined, Icons.home_rounded),
  workout(
    '/trening',
    'Trening',
    Icons.fitness_center_rounded,
    Icons.fitness_center_rounded,
  ),
  progress(
    '/napredak',
    'Napredak',
    Icons.insights_rounded,
    Icons.insights_rounded,
  ),
  history(
    '/povijest',
    'Povijest',
    Icons.history_rounded,
    Icons.history_rounded,
  ),
  profile(
    '/profil',
    'Profil',
    Icons.person_outline_rounded,
    Icons.person_rounded,
  );

  const Destination(this.path, this.label, this.icon, this.selectedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
