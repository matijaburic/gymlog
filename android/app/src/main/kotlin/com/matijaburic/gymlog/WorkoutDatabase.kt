package com.matijaburic.gymlog

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.database.sqlite.SQLiteOpenHelper
import org.json.JSONObject
import java.io.File

internal class WorkoutDatabase(context: Context) : SQLiteOpenHelper(
    context,
    // Android also excludes rollback journals and any future sidecar files here.
    File(context.noBackupFilesDir, "workouts.db").absolutePath,
    null,
    6,
    // Preserve the files on corruption and report the failure to the app.
    { _ -> },
) {
    override fun onConfigure(db: SQLiteDatabase) {
        db.execSQL("PRAGMA synchronous = FULL")
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE scoped_draft (
                scope TEXT PRIMARY KEY NOT NULL,
                revision INTEGER NOT NULL,
                session_id TEXT,
                payload TEXT,
                CHECK ((session_id IS NULL) = (payload IS NULL))
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE scoped_completed (
                scope TEXT NOT NULL,
                session_id TEXT NOT NULL,
                record TEXT NOT NULL,
                PRIMARY KEY (scope, session_id)
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE TABLE admission (scope TEXT PRIMARY KEY NOT NULL, enabled INTEGER NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (newVersion != 6 || oldVersion !in 1..5) throw SQLiteException("Unsupported workout database upgrade")
        // Versions 3–6 are reader barriers, not row migrations.
        // Old readers must fail before encountering unsupported measurements, deletion or edit state.
        if (oldVersion >= 2) return
        // SQLiteOpenHelper commits the migration and version together.
        onCreate(db)
        db.execSQL(
            """
            INSERT INTO scoped_draft (scope, revision, session_id, payload)
            SELECT 'local-only', revision, session_id, payload FROM draft WHERE singleton = 1
            """.trimIndent(),
        )
        db.rawQuery("SELECT changes()", null).use {
            if (!it.moveToFirst() || it.getInt(0) != 1) throw SQLiteException("Missing legacy workout draft")
        }
        db.rawQuery("SELECT session_id, payload FROM completed", null).use { rows ->
            while (rows.moveToNext()) {
                val record = JSONObject()
                    .put("payload", rows.getString(1))
                    .put("state", "local")
                    .put("issue", JSONObject.NULL)
                putRecord(db, "local-only", rows.getString(0), record.toString(), SQLiteDatabase.CONFLICT_ABORT)
            }
        }
        db.execSQL("DROP TABLE draft")
        db.execSQL("DROP TABLE completed")
    }

    // SQLiteOpenHelper's downgrade handler also throws and rolls back.

    fun readDraft(scope: String): Map<String, Any?> = readDraft(writableDatabase, scope)

    private fun readDraft(db: SQLiteDatabase, scope: String): Map<String, Any?> =
        db.rawQuery(
            "SELECT revision, session_id, payload FROM scoped_draft WHERE scope = ?",
            arrayOf(scope),
        ).use { rows ->
            if (rows.moveToFirst()) {
                mapOf("revision" to rows.getLong(0), "id" to rows.getString(1), "payload" to rows.getString(2))
            } else {
                mapOf("revision" to 0L, "id" to null, "payload" to null)
            }
        }

    fun readHistory(scope: String): Map<String, String> = readHistory(readableDatabase, scope)

    private fun readHistory(db: SQLiteDatabase, scope: String): Map<String, String> =
        db.rawQuery(
            "SELECT session_id, record FROM scoped_completed WHERE scope = ?",
            arrayOf(scope),
        ).use { rows ->
            buildMap {
                while (rows.moveToNext()) put(rows.getString(0), rows.getString(1))
            }
        }

    fun readAdmission(scope: String): Boolean =
        readableDatabase.rawQuery("SELECT enabled FROM admission WHERE scope = ?", arrayOf(scope)).use {
            it.moveToFirst() && it.getInt(0) == 1
        }

    fun writeAdmission(scope: String, enabled: Boolean) {
        val result = writableDatabase.replaceOrThrow("admission", null, ContentValues().apply {
            put("scope", scope)
            put("enabled", enabled)
        })
        check(result != -1L)
    }

    private fun putRecord(db: SQLiteDatabase, scope: String, id: String, record: String, conflict: Int) {
        val result = db.insertWithOnConflict(
            "scoped_completed",
            null,
            ContentValues().apply {
                put("scope", scope)
                put("session_id", id)
                put("record", record)
            },
            conflict,
        )
        check(result != -1L)
    }

    // Match the decoded row fields, not wrapper JSON spelling: legacy Android
    // migration used JSONObject instead of Dart's JSON encoder.
    private fun sameRecord(current: String, expected: String): Boolean {
        if (current == expected) return true
        val a = JSONObject(current)
        val b = JSONObject(expected)
        return listOf("payload", "state", "issue").all { field ->
            (if (a.isNull(field)) null else a.getString(field)) ==
                (if (b.isNull(field)) null else b.getString(field))
        }
    }

    fun applyRecords(
        scope: String,
        changes: List<Map<String, String?>>,
        expectedSnapshot: Map<String, String>? = null,
    ): Boolean {
        val db = writableDatabase
        db.beginTransaction()
        try {
            if (expectedSnapshot != null) {
                val current = readHistory(db, scope)
                if (current.keys != expectedSnapshot.keys ||
                    expectedSnapshot.any { (id, expected) ->
                        !sameRecord(checkNotNull(current[id]), expected)
                    }
                ) return false
            }
            for (change in changes) {
                val id = checkNotNull(change["id"])
                val current = db.rawQuery(
                    "SELECT record FROM scoped_completed WHERE scope = ? AND session_id = ?",
                    arrayOf(scope, id),
                ).use { if (it.moveToFirst()) it.getString(0) else null }
                if (current != change["expected"]) return false
                putRecord(db, scope, id, checkNotNull(change["next"]), SQLiteDatabase.CONFLICT_REPLACE)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return true
    }

    fun write(
        scope: String,
        expectedRevision: Long,
        expectedId: String?,
        id: String?,
        draft: String?,
        completed: String?,
        requireUnusedRecordId: String? = null,
    ): Boolean {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val current = readDraft(db, scope)
            if (current["revision"] != expectedRevision || current["id"] != expectedId) {
                return false
            }
            // The recovered row/tombstone check and draft CAS share the
            // same write transaction. Never replace a reserved workout ID.
            if (requireUnusedRecordId != null && db.rawQuery(
                    "SELECT 1 FROM scoped_completed WHERE scope = ? AND session_id = ?",
                    arrayOf(scope, requireUnusedRecordId),
                ).use { it.moveToFirst() }) return false
            if (completed != null) {
                putRecord(db, scope, checkNotNull(expectedId), completed, SQLiteDatabase.CONFLICT_ABORT)
            }
            db.replaceOrThrow("scoped_draft", null, ContentValues().apply {
                put("scope", scope)
                put("revision", expectedRevision + 1)
                put("session_id", id)
                put("payload", draft)
            })
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return true
    }
}
