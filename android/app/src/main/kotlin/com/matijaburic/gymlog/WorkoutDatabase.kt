package com.matijaburic.gymlog

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.database.sqlite.SQLiteOpenHelper
import java.io.File

internal class WorkoutDatabase(context: Context) : SQLiteOpenHelper(
    context,
    // Android also excludes rollback journals and any future sidecar files here.
    File(context.noBackupFilesDir, "workouts.db").absolutePath,
    null,
    1,
    // Preserve the files on corruption and report the failure to the app.
    { _ -> },
) {
    override fun onConfigure(db: SQLiteDatabase) {
        db.execSQL("PRAGMA synchronous = FULL")
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE draft (
                singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                revision INTEGER NOT NULL,
                session_id TEXT,
                payload TEXT,
                CHECK ((session_id IS NULL) = (payload IS NULL))
            )
            """.trimIndent(),
        )
        db.execSQL("INSERT INTO draft (singleton, revision) VALUES (1, 0)")
        db.execSQL("CREATE TABLE completed (session_id TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        throw SQLiteException("Unsupported workout database upgrade")
    }

    // SQLiteOpenHelper's downgrade handler also throws and rolls back.

    fun readDraft(): Map<String, Any?> = readDraft(writableDatabase)

    private fun readDraft(db: SQLiteDatabase): Map<String, Any?> =
        db.rawQuery("SELECT revision, session_id, payload FROM draft WHERE singleton = 1", null)
            .use { rows ->
                if (!rows.moveToFirst()) throw SQLiteException("Missing workout draft slot")
                mapOf(
                    "revision" to rows.getLong(0),
                    "id" to rows.getString(1),
                    "payload" to rows.getString(2),
                )
            }

    fun readHistory(): List<String> =
        readableDatabase.rawQuery("SELECT payload FROM completed", null).use { rows ->
            buildList {
                while (rows.moveToNext()) add(rows.getString(0))
            }
        }

    fun write(
        expectedRevision: Long,
        expectedId: String?,
        id: String?,
        draft: String?,
        completed: String?,
    ): Boolean {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val current = readDraft(db)
            if (current["revision"] != expectedRevision || current["id"] != expectedId) {
                return false
            }
            if (completed != null) {
                db.insertOrThrow(
                    "completed",
                    null,
                    ContentValues().apply {
                        put("session_id", checkNotNull(expectedId))
                        put("payload", completed)
                    },
                )
            }
            val rows = db.update(
                "draft",
                ContentValues().apply {
                    put("revision", expectedRevision + 1)
                    put("session_id", id)
                    put("payload", draft)
                },
                "singleton = 1",
                null,
            )
            check(rows == 1)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return true
    }
}
