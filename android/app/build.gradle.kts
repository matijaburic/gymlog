import java.io.File

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingMode = providers.environmentVariable("GYMLOG_ANDROID_SIGNING")
    .orElse("debug")
    .get()
require(signingMode == "debug" || signingMode == "persistent") {
    "GYMLOG_ANDROID_SIGNING must be debug or persistent."
}

fun signingInput(name: String): String =
    providers.environmentVariable(name).orNull?.takeIf { it.isNotBlank() }
        ?: error("Missing required signing input: $name")

android {
    namespace = "com.matijaburic.gymlog"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.matijaburic.gymlog"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (signingMode == "persistent") {
            create("persistent") {
                val location = File(signingInput("GYMLOG_KEYSTORE_PATH"))
                require(location.isAbsolute && location.isFile &&
                    !location.canonicalFile.toPath().startsWith(
                        rootProject.projectDir.parentFile.canonicalFile.toPath(),
                    )
                ) {
                    "GYMLOG_KEYSTORE_PATH must point to a keystore outside the repository."
                }
                storeFile = location
                storePassword = signingInput("GYMLOG_KEYSTORE_PASSWORD")
                keyAlias = signingInput("GYMLOG_KEY_ALIAS")
                keyPassword = signingInput("GYMLOG_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Debug-signed artifacts are for synthetic-data testing.
            signingConfig = signingConfigs.getByName(signingMode)
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
