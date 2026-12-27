import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The upload key for store builds, from android/key.properties, which git ignores:
// storeFile (absolute, or relative to android/), storePassword, keyAlias and keyPassword.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.arsslensoft.bagtrail"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications uses java.time on older Android versions.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.arsslensoft.bagtrail"
        minSdk = 24
        targetSdk = 36
        // From pubspec.yaml's version.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!keystoreProperties.isEmpty) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The upload key when key.properties is there. Without it a release build comes out
            // unsigned, for the owner to sign (tool/release/sign.sh), and never signed with the
            // debug key by mistake: everyone has that one, and a phone takes any update signed
            // with it as ours. To run a release build on a phone of your own, ask for the debug key:
            // ORG_GRADLE_PROJECT_signReleaseWithDebugKey=true flutter run --release
            signingConfig = signingConfigs.findByName("release")
                ?: if (providers.gradleProperty("signReleaseWithDebugKey").orNull == "true") signingConfigs.getByName("debug") else null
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Reads the text on photos (TextReaderChannel.kt), with the model built into the app.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // JVM unit tests (BoardSnapshotTest.kt), with a real org.json: the Android jar only stubs it.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20261213")
}
