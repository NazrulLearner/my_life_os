import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: reads android/key.properties (git-ignored, never
// commit it or the .jks keystore). Expected keys:
//   storeFile=<path to .jks, relative to android/app or absolute>
//   storePassword=...  keyAlias=...  keyPassword=...
// If key.properties is missing, release falls back to the debug key so
// `flutter run --release` still works for testing — but a debug-signed
// APK must NOT be treated as the final install: updates signed with the
// real key will not install over it.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "app.nazrul.mylifeos"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Permanent application identity (chosen 2026-12-25). Changing
        // this makes Android treat the app as a different app.
        applicationId = "app.nazrul.mylifeos"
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
        // App name shown on the phone. The debug build type below
        // overrides this so the test app is easy to tell apart.
        manifestPlaceholders["appLabel"] = "My Life OS"
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        debug {
            // Test builds install as a SEPARATE app
            // (app.nazrul.mylifeos.debug, "My Life OS Test") next to
            // the real release app, with their own separate data.
            // `flutter run` therefore never touches the real app or
            // its data (set up 2026-12-28). Release is unchanged.
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "My Life OS Test"
        }
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                // No android/key.properties yet: debug-key fallback for
                // testing only (see note above).
                signingConfigs.getByName("debug")
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
