import java.io.FileInputStream
import java.util.Properties

// Release signing key. Local: ~/.snatchpark/android-keystore/key.properties.
// CI: SNATCHPARK_KEY_PROPERTIES points to a key.properties made from GitHub secrets.
// SNATCHPARK_REQUIRE_RELEASE_KEY=1 (CI) stops the build when there is no key.
val keyPropsFile = System.getenv("SNATCHPARK_KEY_PROPERTIES")?.let { file(it) }
    ?: file(System.getProperty("user.home") + "/.snatchpark/android-keystore/key.properties")
val keyProps = Properties()
val hasReleaseKey = keyPropsFile.exists()
if (hasReleaseKey) {
    FileInputStream(keyPropsFile).use { keyProps.load(it) }
} else if (System.getenv("SNATCHPARK_REQUIRE_RELEASE_KEY") == "1") {
    throw GradleException("No release key: ${keyPropsFile.path}")
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.snatchpark.configgenerator"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.snatchpark.configgenerator"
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
        create("release") {
            if (hasReleaseKey) {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // No key on this PC (and not CI): debug key, so `flutter run --release` still works.
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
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
    // FileProvider for the app self-update (the APK goes to the package installer).
    implementation("androidx.core:core:1.13.1")
}
