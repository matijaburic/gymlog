import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/programs/program_store.dart';
import 'package:gymlog/features/programs/training_program.dart';
import 'package:gymlog/features/programs/workout_template.dart';
import 'package:gymlog/features/workout/storage/workout_store.dart';
import 'package:gymlog/features/workout/workout_repository.dart';
import 'package:gymlog/features/workout/workout_session.dart';

import 'support/memory_workout_store.dart';
import 'workout_templates_test.dart' show plan;

void main() {
  test(
    'program copies are immutable and assignments isolate trainers and clients',
    () async {
      final library = MemoryWorkoutStore();
      final clientA = MemoryWorkoutStore();
      final clientB = MemoryWorkoutStore();
      var current = true;
      final store = ProgramStore(
        library,
        clientA,
        trainerUid: 'coach',
        clientId: 'A',
        check: () {
          if (!current) throw StateError('closed');
        },
      );
      final second = ProgramStore(
        library,
        clientB,
        trainerUid: 'coach',
        clientId: 'B',
        check: () {},
      );
      final program = TrainingProgram(
        id: 'P',
        name: 'Synthetic',
        days: [
          ProgramDay(id: 'd1', name: 'Day one', plan: plan()),
          ProgramDay(
            id: 'd2',
            name: 'Day two',
            plan: plan(id: 't2'),
          ),
        ],
      );
      await store.save(program);
      final assigned = await store.assign(program);
      expect(assigned.workoutIds.values.toSet().length, 2);
      expect(await second.assignments(), isEmpty);
      final changed = TrainingProgram(
        id: program.id,
        name: 'Revised',
        days: [
          ProgramDay(
            id: 'd1',
            name: 'Changed',
            plan: plan(name: 'New plan'),
          ),
        ],
      );
      await store.save(changed, expected: program);
      await expectLater(store.assign(program), throwsA(isA<StaleWorkout>()));
      expect((await store.assignments()).single.program.days.length, 2);
      expect(
        (await store.assignments()).single.program.days.first.plan.name,
        'Synthetic A',
      );
      expect((await second.programs()).single.name, 'Revised');
      expect(
        programsKey('firebase', 'project', 'coach'),
        isNot(programsKey('firebase', 'project', 'other')),
      );
      expect(
        assignmentsKey('firebase', 'project', 'coach', 'A'),
        isNot(assignmentsKey('firebase', 'project', 'coach', 'B')),
      );
      expect(
        assignmentsKey('firebase', 'project', 'coach', 'A'),
        isNot(assignmentsKey('firebase', 'project', 'other', 'A')),
      );
      current = false;
      await expectLater(store.assignments(), throwsStateError);
    },
  );

  test('reserved IDs distinguish unavailable, actual and unused; race rejects draft', () async {
    final storage = MemoryWorkoutStore();
    final repository = LocalWorkoutRepository(store: storage);
    const marker = (
      payload: null,
      state: WorkoutSyncState.deleted,
      issue: null,
    );
    const conflict = (
      payload: null,
      state: WorkoutSyncState.conflict,
      issue: 'local-invalid',
    );
    await storage.applyRecords({
      'deleted': (expected: null, next: marker),
      'conflict': (expected: null, next: conflict),
    });
    final before = await repository.loadAssignedHistory();
    expect(before.occupiedIds, {'deleted', 'conflict'});
    expect(before.completed, isEmpty);
    for (final id in before.occupiedIds) {
      await expectLater(
        repository.startFromTemplate(
          await repository.loadDraft(),
          plan(),
          assignedWorkoutId: id,
        ),
        throwsA(isA<StaleWorkout>()),
      );
    }
    final barrier = storage.holdWrites = Completer<void>();
    final draft = await repository.loadDraft();
    final attempt = repository.startFromTemplate(
      draft,
      plan(),
      assignedWorkoutId: 'race',
    );
    final rejection = expectLater(attempt, throwsA(isA<StaleWorkout>()));
    await Future<void>.delayed(Duration.zero);
    await storage.applyRecords({'race': (expected: null, next: marker)});
    barrier.complete();
    await rejection;
    expect(await repository.loadDraft(), draft);
    expect((await storage.readRecords())['race'], marker);
  });

  test('completion derives only from matching actual workout, archived day cannot resurrect', () async {
    final storage = MemoryWorkoutStore();
    final repository = LocalWorkoutRepository(store: storage);
    final template = WorkoutTemplate(
      id: 't',
      name: 'Day',
      exercises: [
        WorkoutExercise(
          exerciseId: 'bench-press',
          exerciseName: 'Bench press',
          sets: const [
            WorkoutSet(id: 'target', repetitions: 7.5, weightKg: 50),
          ],
        ),
      ],
    );
    final day = ProgramDay(id: 'd1', name: 'Day', plan: template);
    final p = TrainingProgram(id: 'p', name: 'Program', days: [day]);
    final assigned = AssignedProgram(
      id: 'assigned',
      trainerUid: 'coach',
      clientId: 'A',
      program: p,
      workoutIds: {'d1': 'actualId'},
    );
    final started = await repository.startFromTemplate(
      await repository.loadDraft(),
      template,
      assignedWorkoutId: assigned.workoutIds[day.id],
    );
    expect(assigned.completedDays(await repository.loadHistory()), 0);
    expect(started.draft!.session.id, 'actualId');
    expect(started.draft!.canFinish, isFalse);
    final actualDraft = started.draft!.withExercises([
      WorkoutExercise(
        exerciseId: 'bench-press',
        exerciseName: 'Bench press',
        sets: const [WorkoutSet(id: 'actual', repetitions: 5.5, weightKg: 40)],
      ),
    ]);
    await repository.finish(await repository.save(started, actualDraft));
    final history = await repository.loadHistory();
    expect(assigned.completedDays(history), 1);
    expect(
      assigned
          .actualFor(day, history)!
          .exercises
          .single
          .sets
          .single
          .repetitions,
      5.5,
    );
    expect(
      assigned
          .program
          .days
          .single
          .plan
          .exercises
          .single
          .sets
          .single
          .repetitions,
      7.5,
    );
    expect(
      jsonEncode(history.single.toMap()),
      isNot(contains('plannedTemplate')),
    );
    await expectLater(
      repository.startFromTemplate(
        await repository.loadDraft(),
        template,
        assignedWorkoutId: 'actualId',
      ),
      throwsA(isA<StaleWorkout>()),
    );
    await repository.deleteCompleted(history.single, sync: false, check: () {});
    expect(assigned.completedDays(await repository.loadHistory()), 0);
    await expectLater(
      repository.startFromTemplate(
        await repository.loadDraft(),
        template,
        assignedWorkoutId: 'actualId',
      ),
      throwsA(isA<StaleWorkout>()),
    );
  });
}
