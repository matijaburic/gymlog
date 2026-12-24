import 'package:material_ui/material_ui.dart';

import '../../app/destination.dart';
import '../../shared/empty_panel.dart';

class WorkoutScreen extends StatelessWidget {
  const WorkoutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return EmptyPanel(
      icon: Destination.workout.icon,
      title: 'Tvoj prostor za trening',
      message: 'Uskoro ćeš ovdje moći bilježiti vježbe, serije i ponavljanja.',
    );
  }
}
