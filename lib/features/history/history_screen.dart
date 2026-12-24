import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return EmptyPanel(
      icon: Destination.history.icon,
      title: 'Još nema treninga',
      message: 'Ovdje ćeš moći pregledati sve završene treninge.',
    );
  }
}
