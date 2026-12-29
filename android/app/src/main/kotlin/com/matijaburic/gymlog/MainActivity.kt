package com.matijaburic.gymlog

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    private var workoutChannel: MethodChannel? = null
    private var appInfoChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val context = applicationContext
        appInfoChannel = MethodChannel(messenger, "com.matijaburic.gymlog/app-info").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "installedVersion") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    @Suppress("DEPRECATION")
                    val info = context.packageManager.getPackageInfo(context.packageName, 0)
                    @Suppress("DEPRECATION")
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        info.versionCode.toLong()
                    }
                    val name = checkNotNull(info.versionName)
                    result.success(mapOf("versionName" to name, "versionCode" to code.toString()))
                } catch (_: Exception) {
                    result.error("installed_version", null, null)
                }
            }
        }
        workoutChannel = MethodChannel(
            messenger,
            "com.matijaburic.gymlog/workouts",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method !in setOf("draft", "history", "write", "apply", "admission", "setAdmission")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val scope = checkNotNull(call.argument<String>("scope"))
                    val response = WorkoutDatabase(context).use { database ->
                        when (call.method) {
                            "draft" -> database.readDraft(scope)
                            "history" -> database.readHistory(scope)
                            "apply" -> database.applyRecords(
                                scope,
                                checkNotNull(call.argument("changes")),
                                call.argument<Map<String, String>>("expectedSnapshot"),
                            )
                            "admission" -> database.readAdmission(scope)
                            "setAdmission" -> {
                                database.writeAdmission(scope, checkNotNull(call.argument("admitted")))
                                null
                            }
                            else -> database.write(
                                scope,
                                checkNotNull(call.argument<Number>("revision")).toLong(),
                                call.argument<String>("expectedId"),
                                call.argument<String>("id"),
                                call.argument<String>("draft"),
                                call.argument<String>("completed"),
                                call.argument<String>("requireUnusedRecordId"),
                            )
                        }
                    }
                    result.success(response)
                } catch (_: Exception) {
                    result.error("workout_storage", null, null)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        workoutChannel?.setMethodCallHandler(null)
        workoutChannel = null
        appInfoChannel?.setMethodCallHandler(null)
        appInfoChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
