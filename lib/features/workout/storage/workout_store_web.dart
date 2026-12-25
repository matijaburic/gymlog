import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'workout_store.dart';

WorkoutStore createWorkoutStore() => _BrowserWorkoutStore();

class _BrowserWorkoutStore implements WorkoutStore {
  static const _database = 'gymlog-workouts';
  static const _drafts = 'draft';
  static const _history = 'completed';
  static final _active = 'active'.toJS;

  Future<IDBDatabase> _open() async {
    final result = Completer<IDBDatabase>();
    final open = window.indexedDB.open(_database, 1);
    open.onupgradeneeded = ((IDBVersionChangeEvent event) {
      final database = open.result as IDBDatabase;
      if (event.oldVersion != 0 || result.isCompleted) {
        open.transaction!.abort();
        return;
      }
      try {
        database
            .createObjectStore(_drafts)
            .add(_encode((revision: 0, id: null, payload: null)), _active);
        database.createObjectStore(_history);
      } catch (_) {
        open.transaction!.abort();
      }
    }).toJS;
    open.onblocked = ((Event _) {
      result.completeError(StateError('Workout database upgrade is blocked'));
    }).toJS;
    open.onerror = ((Event _) {
      if (!result.isCompleted) {
        result.completeError(StateError('Cannot open workout database'));
      }
    }).toJS;
    open.onsuccess = ((Event _) {
      final database = open.result as IDBDatabase;
      database.onversionchange = ((Event _) => database.close()).toJS;
      if (result.isCompleted) {
        database.close();
      } else {
        result.complete(database);
      }
    }).toJS;
    return result.future;
  }

  Future<T> _transaction<T>(
    List<String> stores, {
    bool writable = false,
    required IDBRequest Function(IDBTransaction) read,
    required T Function(IDBTransaction, JSAny?) useResult,
  }) async {
    final database = await _open();
    try {
      final names = stores.map((name) => name.toJS).toList().toJS;
      final transaction = writable
          ? database.transaction(
              names,
              'readwrite',
              IDBTransactionOptions(durability: 'strict'),
            )
          : database.transaction(names, 'readonly');
      if (writable && transaction.durability != 'strict') {
        transaction.abort();
        throw UnsupportedError('Strict IndexedDB transactions are unavailable');
      }
      final committed = Completer<T>();
      late T value;
      Object? failure;
      transaction.onabort = ((Event _) {
        committed.completeError(
          failure ?? StateError('Workout database transaction aborted'),
        );
      }).toJS;
      transaction.oncomplete = ((Event _) {
        committed.complete(value);
      }).toJS;
      try {
        final request = read(transaction);
        request.onsuccess = ((Event _) {
          // Enqueue dependent writes inside the request's active callback.
          try {
            value = useResult(transaction, request.result);
          } catch (error) {
            failure = error;
            transaction.abort();
          }
        }).toJS;
      } catch (error) {
        failure = error;
        transaction.abort();
      }
      return await committed.future;
    } finally {
      database.close();
    }
  }

  @override
  Future<StoredDraft> readDraft() => _transaction(
    [_drafts],
    // Probe strict write support before the screen enables a new draft.
    writable: true,
    read: (transaction) => transaction.objectStore(_drafts).get(_active),
    useResult: (_, data) => _decode(data),
  );

  @override
  Future<List<String>> readHistory() => _transaction(
    [_history],
    read: (transaction) => transaction.objectStore(_history).getAll(),
    useResult: (_, data) => (data as JSArray<JSString>).toDart
        .map((value) => value.toDart)
        .toList(),
  );

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
  }) => _transaction<void>(
    [_drafts, if (completed != null) _history],
    writable: true,
    read: (transaction) => transaction.objectStore(_drafts).get(_active),
    useResult: (transaction, data) {
      final current = _decode(data);
      if (current.revision != expected.revision || current.id != expected.id) {
        throw const StaleWorkout();
      }
      if (completed != null) {
        transaction
            .objectStore(_history)
            .add(completed.toJS, expected.id!.toJS);
      }
      transaction
          .objectStore(_drafts)
          .put(
            _encode((revision: current.revision + 1, id: id, payload: draft)),
            _active,
          );
    },
  );

  static JSString _encode(StoredDraft draft) => jsonEncode({
    'revision': draft.revision,
    'id': draft.id,
    'payload': draft.payload,
  }).toJS;

  static StoredDraft _decode(JSAny? data) {
    final map = jsonDecode((data as JSString).toDart) as Map<String, Object?>;
    return (
      revision: map['revision'] as int,
      id: map['id'] as String?,
      payload: map['payload'] as String?,
    );
  }
}
