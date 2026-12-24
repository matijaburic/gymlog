import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return EmptyPanel(
      icon: Destination.progress.icon,
      title: 'Još nema podataka',
      message: 'Nakon prvih treninga ovdje ćeš moći pratiti svoj napredak.',
    );
  }
}
