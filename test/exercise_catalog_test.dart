import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';

void main() {
  test('catalog preserves exactly the specified names and unique IDs', () {
    const expectedNames = {
      'Air bike',
      'Bench press',
      'Biceps sajla EZ',
      'Bočni plank',
      'Bugarski čučanj',
      'Dijagnostika',
      'Disanje',
      'Dizanje nogu ležeći',
      'EZ biceps pregib',
      'Ekstenzija nogu',
      'Face pull',
      "Farmer's carry",
      'Hammer biceps',
      'Hiperekstenzija',
      'Iskoraci',
      'Jednoručno veslanje',
      'KF1 test',
      'Kosi bench',
      'Kosi potisak bučicama',
      'Lat mašina – srednji hvat',
      'Leg curl na lopti',
      'Leg curl na lopti – jednonožni',
      'Leg press',
      'Ležeća fleksija',
      'Marinci',
      'Military press',
      'Nabačaj-potisak girjom',
      'Odručenja',
      'Penjači',
      'Plank na lopti',
      'Pliometrija – doskok / bočno',
      'Pliometrija – vertikalni/horizontalni skokovi',
      'Propadanja',
      'Razvlačenje',
      'Razvlačenje na spravi',
      'Rumunjsko mrtvo dizanje',
      'Russian twist',
      'Sjedeća fleksija',
      'Sjedeće veslanje',
      'Slam ball',
      'Slam ball u stranu',
      'Swing girjom',
      'T-bar veslanje',
      'Triceps ekstenzija',
      'Triceps pushdown',
      'Trčanje',
      'Wall sit',
      'Zamah medicinke u iskoraku',
      'Zgibovi',
      'Čučanj',
    };
    expect(predefinedExercises, hasLength(50));
    expect(
      predefinedExercises.map((exercise) => exercise.name),
      unorderedEquals(expectedNames),
    );
    expect(
      predefinedExercises.map((exercise) => exercise.id).toSet(),
      hasLength(50),
    );
    expect(
      predefinedExercises.map((exercise) => exercise.isCustom),
      everyElement(isFalse),
    );
    expect(
      predefinedExercises
          .singleWhere((exercise) => exercise.name == 'Čučanj')
          .id,
      'cucanj',
    );
  });

  test('catalog sorts names in Croatian alphabetical order', () {
    final names = findExercises(predefinedExercises)
        .map((exercise) => exercise.name)
        .toList();
    expect(names.take(6), [
      'Air bike',
      'Bench press',
      'Biceps sajla EZ',
      'Bočni plank',
      'Bugarski čučanj',
      'Čučanj',
    ]);
    expect(
      names.indexOf('Ekstenzija nogu'),
      lessThan(names.indexOf('EZ biceps pregib')),
    );
    expect(
      names.indexOf('Trčanje'),
      lessThan(names.indexOf('Triceps pushdown')),
    );
  });

  test('search ignores case, diacritics and punctuation between terms', () {
    expect(
      findExercises(
        predefinedExercises,
        query: '  CUCANJ  ',
      ).map((exercise) => exercise.name),
      ['Bugarski čučanj', 'Čučanj'],
    );
    expect(
      findExercises(
        predefinedExercises,
        query: 'LAT MAS\u030cINA - SREDNJI',
      ).single.name,
      'Lat mašina – srednji hvat',
    );
    expect(
      findExercises(predefinedExercises, query: "FARMER’S CARRY").single.name,
      "Farmer's carry",
    );
  });

  test('muscle group and type intersect with the search query', () {
    final matches = findExercises(
      predefinedExercises,
      query: 'tr',
      muscleGroup: MuscleGroup.legs,
      type: ExerciseType.cardio,
    );
    expect(matches.map((exercise) => exercise.name), ['Trčanje']);
    expect(
      findExercises(
        predefinedExercises,
        type: ExerciseType.assessment,
      ).map((exercise) => exercise.name),
      ['Dijagnostika', 'KF1 test'],
    );
  });

  test(
    'a custom exercise can be serialized and searched alongside presets',
    () {
      const custom = Exercise(
        id: 'custom-fixture',
        name: 'Vježba s trakom',
        muscleGroup: MuscleGroup.shoulders,
        type: ExerciseType.strength,
        isCustom: true,
      );
      final restored = Exercise.fromMap(custom.toMap());
      expect(restored.toMap(), custom.toMap());
      expect(
        findExercises([
          ...predefinedExercises,
          restored,
        ], query: 'vjezba trakom').single,
        same(restored),
      );
    },
  );
}
