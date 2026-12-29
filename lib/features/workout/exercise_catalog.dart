import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/account_controller.dart';
import 'custom_catalog_service.dart';
import 'exercise.dart';

/// The actor's private catalog never follows the selected client's identity.
final customExercisesProvider = Provider<List<Exercise>>((ref) {
  final personal = ref.watch(personalWorkoutAccessProvider);
  return ref
          .watch(customCatalogSnapshotProvider(personal))
          .asData
          ?.value
          .exercises ??
      const [];
});

final exerciseCatalogProvider = Provider<List<Exercise>>(
  (ref) => List.unmodifiable([
    ...predefinedExercises,
    ...ref.watch(customExercisesProvider),
  ]),
);

const predefinedExercises = [
  Exercise(
    id: 'air-bike',
    name: 'Air bike',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.cardio,
    aliases: ['assault bike', 'airbike', 'sobni bicikl'],
  ),
  Exercise(
    id: 'bench-press',
    name: 'Bench press',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
    aliases: ['ravni bench', 'potisak s klupe'],
  ),
  Exercise(
    id: 'biceps-sajla-ez',
    name: 'Biceps sajla EZ',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'bocni-plank',
    name: 'Bočni plank',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.isometric,
    aliases: ['side plank', 'bočni izdržaj'],
  ),
  Exercise(
    id: 'bugarski-cucanj',
    name: 'Bugarski čučanj',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'dijagnostika',
    name: 'Dijagnostika',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.assessment,
    selectable: false,
  ),
  Exercise(
    id: 'disanje',
    name: 'Disanje',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.mobility,
    selectable: false,
    aliases: ['breathing'],
  ),
  Exercise(
    id: 'dizanje-nogu-lezeci',
    name: 'Dizanje nogu ležeći',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
  ),
  Exercise(
    id: 'ez-biceps-pregib',
    name: 'EZ biceps pregib',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'ekstenzija-nogu',
    name: 'Ekstenzija nogu',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'face-pull',
    name: 'Face pull',
    muscleGroup: MuscleGroup.shoulders,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'farmers-carry',
    name: "Farmer's carry",
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.loadedCarry,
    aliases: ['farmer carry', 'hodanje s utezima'],
  ),
  Exercise(
    id: 'hammer-biceps',
    name: 'Hammer biceps',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'hiperekstenzija',
    name: 'Hiperekstenzija',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'iskoraci',
    name: 'Iskoraci',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'jednorucno-veslanje',
    name: 'Jednoručno veslanje',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'kf1-test',
    name: 'KF1 test',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.assessment,
    selectable: false,
  ),
  Exercise(
    id: 'kosi-bench',
    name: 'Kosi bench',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'kosi-potisak-bucicama',
    name: 'Kosi potisak bučicama',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'lat-masina-srednji-hvat',
    name: 'Lat mašina – srednji hvat',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'leg-curl-na-lopti',
    name: 'Leg curl na lopti',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
  ),
  Exercise(
    id: 'leg-curl-na-lopti-jednonozni',
    name: 'Leg curl na lopti – jednonožni',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
  ),
  Exercise(
    id: 'leg-press',
    name: 'Leg press',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'lezeca-fleksija',
    name: 'Ležeća fleksija',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'marinci',
    name: 'Marinci',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.cardio,
    aliases: ['burpee', 'burpees'],
  ),
  Exercise(
    id: 'military-press',
    name: 'Military press',
    muscleGroup: MuscleGroup.shoulders,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'nabacaj-potisak-girjom',
    name: 'Nabačaj-potisak girjom',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
  ),
  Exercise(
    id: 'odrucenja',
    name: 'Odručenja',
    muscleGroup: MuscleGroup.shoulders,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'penjaci',
    name: 'Penjači',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.cardio,
    aliases: ['mountain climbers', 'mountain climber'],
  ),
  Exercise(
    id: 'plank-na-lopti',
    name: 'Plank na lopti',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.isometric,
    aliases: ['plank na pilates lopti'],
  ),
  Exercise(
    id: 'pliometrija-doskok-bocno',
    name: 'Pliometrija – doskok / bočno',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.plyometrics,
  ),
  Exercise(
    id: 'pliometrija-vertikalni-horizontalni-skokovi',
    name: 'Pliometrija – vertikalni/horizontalni skokovi',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.plyometrics,
  ),
  Exercise(
    id: 'propadanja',
    name: 'Propadanja',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
    aliases: ['dips'],
  ),
  Exercise(
    id: 'razvlacenje',
    name: 'Razvlačenje',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'razvlacenje-na-spravi',
    name: 'Razvlačenje na spravi',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'rumunjsko-mrtvo-dizanje',
    name: 'Rumunjsko mrtvo dizanje',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'russian-twist',
    name: 'Russian twist',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
    aliases: ['ruski twist'],
  ),
  Exercise(
    id: 'sjedeca-fleksija',
    name: 'Sjedeća fleksija',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'sjedece-veslanje',
    name: 'Sjedeće veslanje',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'slam-ball',
    name: 'Slam ball',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
  ),
  Exercise(
    id: 'slam-ball-u-stranu',
    name: 'Slam ball u stranu',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
  ),
  Exercise(
    id: 'swing-girjom',
    name: 'Swing girjom',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
    aliases: ['kettlebell swing', 'swing'],
  ),
  Exercise(
    id: 't-bar-veslanje',
    name: 'T-bar veslanje',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'triceps-ekstenzija',
    name: 'Triceps ekstenzija',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'triceps-pushdown',
    name: 'Triceps pushdown',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'trcanje',
    name: 'Trčanje',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.cardio,
    aliases: ['running', 'traka za trčanje'],
  ),
  Exercise(
    id: 'wall-sit',
    name: 'Wall sit',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.isometric,
    aliases: ['izdržaj uza zid', 'sjedenje uza zid'],
  ),
  Exercise(
    id: 'zamah-medicinke-u-iskoraku',
    name: 'Zamah medicinke u iskoraku',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
  ),
  Exercise(
    id: 'zgibovi',
    name: 'Zgibovi',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
    aliases: ['pull ups', 'pull-up', 'pullups'],
  ),
  Exercise(
    id: 'cucanj',
    name: 'Čučanj',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
  ),
  Exercise(
    id: 'kosi-potisak-na-spravi',
    name: 'Kosi potisak na spravi',
    muscleGroup: MuscleGroup.chest,
    type: ExerciseType.strength,
    aliases: ['Incline chest press', 'incline press na spravi'],
  ),
  Exercise(
    id: 'lat-pulover',
    name: 'Lat pulover',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
    aliases: ['lat pullover', 'pulover na sajli'],
  ),
  Exercise(
    id: 'hammer-biceps-sajla-konop',
    name: 'Hammer biceps na sajli s konopom',
    muscleGroup: MuscleGroup.arms,
    type: ExerciseType.strength,
    aliases: ['hammer curl rope', 'biceps konop'],
  ),
  Exercise(
    id: 'sjedeca-fleksija-jednonozna',
    name: 'Sjedeća fleksija – jednonožna',
    muscleGroup: MuscleGroup.legs,
    type: ExerciseType.strength,
    aliases: ['single leg seated leg curl'],
  ),
  Exercise(
    id: 'farmers-carry-iznad-glave',
    name: "Farmer's carry iznad glave",
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.loadedCarry,
    aliases: ['overhead carry', 'farmer carry overhead'],
  ),
  Exercise(
    id: 'prijenos-girje-u-skleku',
    name: 'Prijenos girje u skleku',
    muscleGroup: MuscleGroup.core,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
    aliases: ['kettlebell drag', 'plank kettlebell drag'],
  ),
  Exercise(
    id: 'bacanje-medicinke-u-zid',
    name: 'Bacanje medicinke u zid',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.conditioning,
    aliases: ['medicine ball wall throw', 'medicine ball throw to wall'],
  ),
  Exercise(
    id: 'zgibovi-neutralni-hvat',
    name: 'Zgibovi – neutralni hvat',
    muscleGroup: MuscleGroup.back,
    type: ExerciseType.strength,
    profileOverride: MeasurementProfile.bodyweight,
    aliases: ['neutral grip pull ups', 'zgibovi neutralno'],
  ),
  Exercise(
    id: 'marinci-sa-sklekom',
    name: 'Marinci sa sklekom',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.cardio,
    aliases: ['burpees with push up', 'burpee sa sklekom'],
  ),
  Exercise(
    id: 'marinci-bez-skleka',
    name: 'Marinci bez skleka',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.cardio,
    aliases: ['burpees without push up', 'burpee bez skleka'],
  ),
  Exercise(
    id: 'marinci-bez-skoka',
    name: 'Marinci bez skoka',
    muscleGroup: MuscleGroup.fullBody,
    type: ExerciseType.cardio,
    aliases: ['burpees without jump', 'burpee bez skoka'],
  ),
];

/// Keep the archived assessment IDs in the full catalog for existing
/// records and progress search, but not for new workout selection.
Iterable<Exercise> selectableWorkoutExercises(Iterable<Exercise> catalog) =>
    catalog.where((exercise) => exercise.selectable);

List<Exercise> findExercises(
  Iterable<Exercise> catalog, {
  String query = '',
  MuscleGroup? muscleGroup,
  ExerciseType? type,
}) {
  final terms = normalizeExerciseName(query)
      .split(' ')
      .where((term) => term.isNotEmpty);
  final matches = catalog.where((exercise) {
    final names = [
      exercise.name,
      ...exercise.aliases,
    ].map(normalizeExerciseName);
    return (muscleGroup == null || exercise.muscleGroup == muscleGroup) &&
        (type == null || exercise.type == type) &&
        names.any((name) => terms.every(name.contains));
  }).toList();

  return matches..sort((first, second) {
    final byName = _sortKey(first.name).compareTo(_sortKey(second.name));
    return byName == 0 ? first.id.compareTo(second.id) : byName;
  });
}

// Preserve Croatian collation (including digraphs) while ordering foreign names
// such as Wall sit and EZ biceps pregib by their usual Latin letters.
const _alphabet = [
  'a',
  'b',
  'c',
  'č',
  'ć',
  'd',
  'dž',
  'đ',
  'e',
  'f',
  'g',
  'h',
  'i',
  'j',
  'k',
  'l',
  'lj',
  'm',
  'n',
  'nj',
  'o',
  'p',
  'q',
  'r',
  's',
  'š',
  't',
  'u',
  'v',
  'w',
  'x',
  'y',
  'z',
  'ž',
];
final _sortTokens = RegExp(r'dž|lj|nj|.', unicode: true);

String _sortKey(String name) => String.fromCharCodes(
  _sortTokens.allMatches(name.toLowerCase()).map((match) {
    final letter = match[0]!;
    final index = _alphabet.indexOf(letter);
    return index < 0 ? letter.runes.first : 128 + index;
  }),
);

const _accentGroups = {
  'a': 'àáâãäåāăą',
  'c': 'çćč',
  'd': 'đďð',
  'e': 'èéêëēėęě',
  'i': 'ìíîïī',
  'l': 'ł',
  'n': 'ñńň',
  'o': 'òóôõöøōő',
  'r': 'ř',
  's': 'śšş',
  't': 'ť',
  'u': 'ùúûüūůű',
  'y': 'ýÿ',
  'z': 'źżž',
};
final _foldedLetters = {
  for (final entry in _accentGroups.entries)
    for (final letter in entry.value.split('')) letter: entry.key,
};
final _combiningMarks = RegExp(r'[\u0300-\u036f]');
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

String normalizeExerciseName(String value) => value
    .toLowerCase()
    .replaceAll(_combiningMarks, '')
    .split('')
    .map((letter) => _foldedLetters[letter] ?? letter)
    .join()
    .replaceAll(_separators, ' ')
    .trim();
