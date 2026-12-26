import 'package:flutter_test/flutter_test.dart';
import 'package:gymlog/features/workout/exercise.dart';
import 'package:gymlog/features/workout/exercise_catalog.dart';

void main() {
  test('catalog preserves original names and adds the approved variants', () {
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
      'Kosi potisak na spravi',
      'Lat pulover',
      'Hammer biceps na sajli s konopom',
      'Sjedeća fleksija – jednonožna',
      "Farmer's carry iznad glave",
      'Prijenos girje u skleku',
      'Bacanje medicinke u zid',
      'Zgibovi – neutralni hvat',
      'Marinci sa sklekom',
      'Marinci bez skleka',
      'Marinci bez skoka',
    };
    expect(predefinedExercises, hasLength(61));
    expect(
      predefinedExercises.map((exercise) => exercise.name),
      unorderedEquals(expectedNames),
    );
    expect(
      predefinedExercises.map((exercise) => exercise.id).toSet(),
      hasLength(61),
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

  test('all fifty legacy display names retain their exact IDs', () {
    const legacy = {
      'Air bike': 'air-bike',
      'Bench press': 'bench-press',
      'Biceps sajla EZ': 'biceps-sajla-ez',
      'Bočni plank': 'bocni-plank',
      'Bugarski čučanj': 'bugarski-cucanj',
      'Dijagnostika': 'dijagnostika',
      'Disanje': 'disanje',
      'Dizanje nogu ležeći': 'dizanje-nogu-lezeci',
      'EZ biceps pregib': 'ez-biceps-pregib',
      'Ekstenzija nogu': 'ekstenzija-nogu',
      'Face pull': 'face-pull',
      "Farmer's carry": 'farmers-carry',
      'Hammer biceps': 'hammer-biceps',
      'Hiperekstenzija': 'hiperekstenzija',
      'Iskoraci': 'iskoraci',
      'Jednoručno veslanje': 'jednorucno-veslanje',
      'KF1 test': 'kf1-test',
      'Kosi bench': 'kosi-bench',
      'Kosi potisak bučicama': 'kosi-potisak-bucicama',
      'Lat mašina – srednji hvat': 'lat-masina-srednji-hvat',
      'Leg curl na lopti': 'leg-curl-na-lopti',
      'Leg curl na lopti – jednonožni': 'leg-curl-na-lopti-jednonozni',
      'Leg press': 'leg-press',
      'Ležeća fleksija': 'lezeca-fleksija',
      'Marinci': 'marinci',
      'Military press': 'military-press',
      'Nabačaj-potisak girjom': 'nabacaj-potisak-girjom',
      'Odručenja': 'odrucenja',
      'Penjači': 'penjaci',
      'Plank na lopti': 'plank-na-lopti',
      'Pliometrija – doskok / bočno': 'pliometrija-doskok-bocno',
      'Pliometrija – vertikalni/horizontalni skokovi':
          'pliometrija-vertikalni-horizontalni-skokovi',
      'Propadanja': 'propadanja',
      'Razvlačenje': 'razvlacenje',
      'Razvlačenje na spravi': 'razvlacenje-na-spravi',
      'Rumunjsko mrtvo dizanje': 'rumunjsko-mrtvo-dizanje',
      'Russian twist': 'russian-twist',
      'Sjedeća fleksija': 'sjedeca-fleksija',
      'Sjedeće veslanje': 'sjedece-veslanje',
      'Slam ball': 'slam-ball',
      'Slam ball u stranu': 'slam-ball-u-stranu',
      'Swing girjom': 'swing-girjom',
      'T-bar veslanje': 't-bar-veslanje',
      'Triceps ekstenzija': 'triceps-ekstenzija',
      'Triceps pushdown': 'triceps-pushdown',
      'Trčanje': 'trcanje',
      'Wall sit': 'wall-sit',
      'Zamah medicinke u iskoraku': 'zamah-medicinke-u-iskoraku',
      'Zgibovi': 'zgibovi',
      'Čučanj': 'cucanj',
    };
    final byName = {for (final e in predefinedExercises) e.name: e.id};
    for (final entry in legacy.entries) {
      expect(byName[entry.key], entry.value);
    }
  });

  test('profiles, alias search and archived assessments stay distinct', () {
    Exercise lookup(String id) =>
        predefinedExercises.singleWhere((exercise) => exercise.id == id);
    expect(
      lookup('bench-press').measurementProfile,
      MeasurementProfile.strength,
    );
    expect(
      lookup('zgibovi-neutralni-hvat').measurementProfile,
      MeasurementProfile.bodyweight,
    );
    expect(lookup('air-bike').measurementProfile, MeasurementProfile.cardio);
    expect(
      lookup('marinci-bez-skoka').measurementProfile,
      MeasurementProfile.cardio,
    );
    expect(lookup('wall-sit').measurementProfile, MeasurementProfile.isometric);
    expect(
      lookup('swing-girjom').measurementProfile,
      MeasurementProfile.conditioning,
    );
    expect(
      lookup('farmers-carry-iznad-glave').measurementProfile,
      MeasurementProfile.loadedCarry,
    );
    expect(
      lookup('pliometrija-doskok-bocno').measurementProfile,
      MeasurementProfile.plyometrics,
    );
    expect(lookup('disanje').measurementProfile, MeasurementProfile.mobility);
    expect(
      lookup('dijagnostika').measurementProfile,
      MeasurementProfile.assessment,
    );
    expect(
      findExercises(
        predefinedExercises,
        query: 'Incline chest press',
      ).single.id,
      'kosi-potisak-na-spravi',
    );
    expect(
      findExercises(predefinedExercises, query: 'overhead carry').single.id,
      'farmers-carry-iznad-glave',
    );
    expect(
      findExercises(predefinedExercises, query: 'Dijagnostika').single.id,
      'dijagnostika',
    );
    final selectable = selectableWorkoutExercises(predefinedExercises);
    expect(findExercises(selectable, query: 'Dijagnostika'), isEmpty);
    expect(findExercises(selectable, query: 'KF1 test'), isEmpty);
    expect(findExercises(selectable, query: 'Disanje'), isEmpty);
    expect(
      findExercises(predefinedExercises, query: 'Disanje').single.id,
      'disanje',
    );
    expect(
      findExercises(predefinedExercises, query: 'KF1 test').single.id,
      'kf1-test',
    );
    expect(selectable, hasLength(58));
  });

  test('catalog sorts names in Croatian alphabetical order', () {
    final names = findExercises(predefinedExercises)
        .map((exercise) => exercise.name)
        .toList();
    expect(names.take(7), [
      'Air bike',
      'Bacanje medicinke u zid',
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
      findExercises(
        predefinedExercises,
        query: "FARMER’S CARRY",
      ).map((exercise) => exercise.name),
      ["Farmer's carry", "Farmer's carry iznad glave"],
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
      expect(restored.measurementProfile, MeasurementProfile.strength);
      expect(restored.selectable, isTrue);
      const specialized = Exercise(
        id: 'custom-cardio',
        name: 'Test kardio',
        muscleGroup: MuscleGroup.fullBody,
        type: ExerciseType.cardio,
        profileOverride: MeasurementProfile.conditioning,
        aliases: ['Synthetic alias'],
        selectable: false,
        isCustom: true,
      );
      final specializedCopy = Exercise.fromMap(specialized.toMap());
      expect(specializedCopy.toMap(), specialized.toMap());
      expect(
        specializedCopy.measurementProfile,
        MeasurementProfile.conditioning,
      );
      expect(
        findExercises([specializedCopy], query: 'synthetic alias').single.id,
        'custom-cardio',
      );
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
