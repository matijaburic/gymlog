import 'dart:convert';

import '../workout/workout_repository.dart' show newWorkoutId;

/// Materialized, immutable validation nodes for Firestore's bounded Rules.
/// The final v6 commit must match the root's entire actual exercise list.
/// These are never workout rows and can be discarded after confirmation.
typedef LinkedProofNode = ({String id, int level, Map<String, Object?> fields});

class LinkedResultProof {
  LinkedResultProof._(this.nodes, this.rootId);
  final List<LinkedProofNode> nodes;
  final String rootId;

  factory LinkedResultProof.build(Map<String, Object?> content) {
    final actual = content['actual'] as Map<String, Object?>;
    final actor = content['recordedByUid'] as String;
    final version = actual['schemaVersion'] as int;
    final nodes = <LinkedProofNode>[];
    int textCost(Object? value) =>
        value == null ? 0 : utf8.encode(value as String).length * 6;
    int cost(Map<String, Object?> set) =>
        1024 +
        textCost(set['id']) +
        textCost(set['resistanceBand']) +
        textCost(set['notes']);
    const advancedKeys = {
      'restSeconds',
      'carryKettlebellCount',
      'cadenceRpm',
      'jumpHeightCm',
      'boxHeightCm',
      'carryLaterality',
      'carryPosition',
      'notes',
    };
    bool fraction(Map<String, Object?> set) {
      final reps = set['repetitions'] as num?;
      return reps != null && reps != reps.truncate();
    }

    LinkedProofNode create({
      required String kind,
      required List<Object?> values,
      required List<String> setIds,
      required List<String> exerciseIds,
      required bool advanced,
      required bool fractional,
      required int cost,
      LinkedProofNode? left,
      LinkedProofNode? right,
    }) {
      if (cost > 500000) {
        throw const FormatException('Linked result exceeds validation budget');
      }
      final node = (
        id: newWorkoutId(),
        level:
            1 +
            [
              left?.level ?? -1,
              right?.level ?? -1,
            ].reduce((a, b) => a > b ? a : b),
        fields: <String, Object?>{
          'actorUid': actor,
          'version': version,
          'node': kind,
          'left': left?.id,
          'right': right?.id,
          'values': values,
          'setIds': setIds,
          'exerciseIds': exerciseIds,
          'advanced': advanced,
          'fraction': fractional,
          'cost': cost,
        },
      );
      nodes.add(node);
      return node;
    }

    List<String> strings(LinkedProofNode node, String key) =>
        List<String>.from(node.fields[key] as List);
    List<Object?> values(LinkedProofNode node) =>
        List<Object?>.from(node.fields['values'] as List);
    LinkedProofNode join(LinkedProofNode a, LinkedProofNode b) => create(
      kind: a.fields['node'] as String,
      values: [...values(a), ...values(b)],
      setIds: [...strings(a, 'setIds'), ...strings(b, 'setIds')],
      exerciseIds: [...strings(a, 'exerciseIds'), ...strings(b, 'exerciseIds')],
      advanced: a.fields['advanced'] == true || b.fields['advanced'] == true,
      fractional: a.fields['fraction'] == true || b.fields['fraction'] == true,
      cost: (a.fields['cost'] as int) + (b.fields['cost'] as int),
      left: a,
      right: b,
    );
    LinkedProofNode combine(List<LinkedProofNode> rows) {
      while (rows.length > 1) {
        rows = [
          for (var i = 0; i < rows.length; i += 2)
            if (i + 1 < rows.length) join(rows[i], rows[i + 1]) else rows[i],
        ];
      }
      return rows.single;
    }

    final exercises = <LinkedProofNode>[];
    for (final entry in actual['exercises'] as List) {
      final e = Map<String, Object?>.from(entry as Map);
      final leaves = <LinkedProofNode>[];
      for (final v in e['sets'] as List) {
        final set = Map<String, Object?>.from(v as Map);
        leaves.add(
          create(
            kind: 'sets',
            values: [set],
            setIds: [set['id'] as String],
            exerciseIds: [],
            advanced: set.keys.any(advancedKeys.contains),
            fractional: fraction(set),
            cost: cost(set),
          ),
        );
      }
      final sets = combine(leaves);
      exercises.add(
        create(
          kind: 'exercises',
          values: [e],
          setIds: strings(sets, 'setIds'),
          exerciseIds: [e['exerciseId'] as String],
          advanced: sets.fields['advanced'] as bool,
          fractional: sets.fields['fraction'] as bool,
          cost:
              (sets.fields['cost'] as int) +
              256 +
              textCost(e['exerciseId']) +
              textCost(e['exerciseName']) +
              textCost(e['notes']),
          left: sets,
        ),
      );
    }
    final root = combine(exercises);
    if ((root.fields['cost'] as int) + textCost(actual['notes']) + 4096 >
        524288) {
      throw const FormatException('Linked result exceeds validation budget');
    }
    return LinkedResultProof._(List.unmodifiable(nodes), root.id);
  }
}
