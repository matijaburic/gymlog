import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'workout_store.dart';
import 'workout_store_codec.dart';

SyncWorkoutStore createWorkoutStore([String scope = 'local-only']) =>
    _BrowserWorkoutStore(scope);

class _BrowserWorkoutStore extends SyncWorkoutStore {
  _BrowserWorkoutStore(this._scope);

  static const _database = 'gymlog-workouts';
  static const _drafts = 'scoped-draft';
  static const _history = 'scoped-completed';
  static const _admission = 'admission';
  static const _local = 'local-only';
  static const StoredDraft _empty = (revision: 0, id: null, payload: null);

  final String _scope;

  Future<IDBDatabase> _open() async {
    final result = Completer<IDBDatabase>();
    final open = window.indexedDB.open(_database, 6);
    open.onupgradeneeded = ((IDBVersionChangeEvent event) {
      final database = open.result as IDBDatabase;
      final transaction = open.transaction!;
      if (event.oldVersion > 5 || result.isCompleted) {
        transaction.abort();
        return;
      }
      // Versions 3–6 block older readers; scoped rows and stores stay intact.
      if (event.oldVersion >= 2) return;
      try {
        final drafts = database.createObjectStore(_drafts);
        final history = database.createObjectStore(_history);
        database.createObjectStore(_admission);
        if (event.oldVersion == 1) {
          final draft = transaction.objectStore('draft').get('active'.toJS);
          draft.onsuccess = ((Event _) {
            try {
              if (draft.result == null) {
                throw StateError('Missing legacy workout draft slot');
              }
              drafts.add(draft.result, _local.toJS);
              database.deleteObjectStore('draft');
            } catch (_) {
              transaction.abort();
            }
          }).toJS;
          final completed = transaction.objectStore('completed').openCursor();
          completed.onsuccess = ((Event _) {
            try {
              final cursor = completed.result as IDBCursorWithValue?;
              if (cursor == null) {
                database.deleteObjectStore('completed');
                return;
              }
              final id = (cursor.key as JSString).toDart;
              final payload = (cursor.value as JSString).toDart;
              history.add(
                _encodeRow(id, (
                  payload: payload,
                  state: WorkoutSyncState.local,
                  issue: null,
                )),
                _recordKey(_local, id),
              );
              cursor.continue_();
            } catch (_) {
              transaction.abort();
            }
          }).toJS;
        }
      } catch (_) {
        transaction.abort();
      }
    }).toJS;
    open.onblocked = ((Event _) {
      if (!result.isCompleted) {
        result.completeError(const BlockedWorkoutUpgrade());
      }
    }).toJS;
    open.onerror = ((Event _) {
      if (!result.isCompleted) {
        result.completeError(
          open.error?.name == 'VersionError'
              ? const OutdatedWorkoutStorage()
              : StateError('Cannot open workout database'),
        );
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

  static JSArray<JSString> _recordKey(String scope, String id) =>
      [scope.toJS, id.toJS].toJS;

  IDBKeyRange get _recordsInScope => IDBKeyRange.bound(
    [_scope.toJS].toJS,
    <JSAny>[_scope.toJS, <JSAny>[].toJS].toJS,
  );

  static JSString _encodeRow(String id, StoredWorkout record) =>
      jsonEncode([id, encodeStoredWorkout(record)]).toJS;

  Map<String, StoredWorkout> _decodeRows(JSAny? data) {
    final records = <String, StoredWorkout>{};
    for (final value in (data as JSArray<JSString>).toDart) {
      final fields = jsonDecode(value.toDart) as List<Object?>;
      records[fields.first as String] = decodeStoredWorkout(
        fields.last as String,
      );
    }
    return records;
  }

  Future<T> _transaction<T>(
    List<String> stores, {
    bool writable = false,
    IDBRequest Function(IDBTransaction)? requireAbsent,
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
        void readAndWrite() {
          final request = read(transaction);
          request.onsuccess = ((Event _) {
            try {
              value = useResult(transaction, request.result);
            } catch (error) {
              failure = error;
              transaction.abort();
            }
          }).toJS;
        }

        if (requireAbsent == null) {
          readAndWrite();
        } else {
          final guard = requireAbsent(transaction);
          guard.onsuccess = ((Event _) {
            try {
              if (guard.result != null) throw const StaleWorkout();
              readAndWrite();
            } catch (error) {
              failure = error;
              transaction.abort();
            }
          }).toJS;
        }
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
    read: (transaction) => transaction.objectStore(_drafts).get(_scope.toJS),
    useResult: (_, data) => _decode(data),
  );

  @override
  Future<Map<String, StoredWorkout>> readRecords() => _transaction(
    [_history],
    read: (transaction) =>
        transaction.objectStore(_history).getAll(_recordsInScope),
    useResult: (_, data) => _decodeRows(data),
  );

  @override
  Future<bool> applyRecords(
    Map<String, WorkoutChange> changes, {
    Map<String, StoredWorkout>? expectedSnapshot,
  }) => _transaction(
    [_history],
    writable: true,
    read: (transaction) =>
        transaction.objectStore(_history).getAll(_recordsInScope),
    useResult: (transaction, data) {
      final records = _decodeRows(data);
      if (expectedSnapshot != null &&
          !matchesWorkoutSnapshot(records, expectedSnapshot)) {
        return false;
      }
      for (final change in changes.entries) {
        if (records[change.key] != change.value.expected) return false;
      }
      final history = transaction.objectStore(_history);
      for (final change in changes.entries) {
        history.put(
          _encodeRow(change.key, change.value.next),
          _recordKey(_scope, change.key),
        );
      }
      return true;
    },
  );

  @override
  Future<bool> readAdmission() => _transaction(
    [_admission],
    read: (transaction) => transaction.objectStore(_admission).get(_scope.toJS),
    useResult: (_, data) => (data as JSBoolean?)?.toDart ?? false,
  );

  @override
  Future<void> writeAdmission(bool admitted) => _transaction<void>(
    [_admission],
    writable: true,
    read: (transaction) =>
        transaction.objectStore(_admission).put(admitted.toJS, _scope.toJS),
    useResult: (_, _) {},
  );

  @override
  Future<void> write({
    required StoredDraft expected,
    required String? id,
    required String? draft,
    String? completed,
    String? requireUnusedRecordId,
  }) => _transaction<void>(
    [_drafts, if (completed != null || requireUnusedRecordId != null) _history],
    requireAbsent: requireUnusedRecordId == null
        ? null
        : (transaction) => transaction
              .objectStore(_history)
              .get(_recordKey(_scope, requireUnusedRecordId)),
    writable: true,
    read: (transaction) => transaction.objectStore(_drafts).get(_scope.toJS),
    useResult: (transaction, data) {
      final current = _decode(data);
      if (current.revision != expected.revision || current.id != expected.id) {
        throw const StaleWorkout();
      }
      if (completed != null) {
        final sessionId = expected.id!;
        transaction
            .objectStore(_history)
            .add(
              _encodeRow(sessionId, (
                payload: completed,
                state: _scope == _local
                    ? WorkoutSyncState.local
                    : WorkoutSyncState.pending,
                issue: null,
              )),
              _recordKey(_scope, sessionId),
            );
      }
      transaction
          .objectStore(_drafts)
          .put(
            _encode((revision: current.revision + 1, id: id, payload: draft)),
            _scope.toJS,
          );
    },
  );

  static JSString _encode(StoredDraft draft) => jsonEncode({
    'revision': draft.revision,
    'id': draft.id,
    'payload': draft.payload,
  }).toJS;

  static StoredDraft _decode(JSAny? data) {
    if (data == null) return _empty;
    final map = jsonDecode((data as JSString).toDart) as Map<String, Object?>;
    return (
      revision: map['revision'] as int,
      id: map['id'] as String?,
      payload: map['payload'] as String?,
    );
  }
}
