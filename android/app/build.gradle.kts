import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The Google Play upload key. Neither this file nor the keystore belongs in git.
val uploadKey = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.niceledlamps"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        minSdk = 24
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!uploadKey.isEmpty) {
            create("upload") {
                storeFile = file(uploadKey.getProperty("storeFile"))
                storePassword = uploadKey.getProperty("storePassword")
                keyAlias = uploadKey.getProperty("keyAlias")
                keyPassword = uploadKey.getProperty("keyPassword")
            }
        }
    }

    flavorDimensions += "channel"
    productFlavors {
        // Google Play. Without android/key.properties the bundle stays unsigned.
        create("play") {
            dimension = "channel"
            applicationId = "com.niceledlamps"
            targetSdk = 36
            manifestPlaceholders["appLabel"] = "Nice LED Lamps"
            buildConfigField("boolean", "FULL_LAN_SCAN", "false")
            signingConfig = signingConfigs.findByName("upload")
        }
        // The APK for your own phone.
        create("local") {
            dimension = "channel"
            applicationId = "com.niceledlamps.local"
            // targetSdk 31 keeps the app in the untrusted_app_30 SELinux domain,
            // which is still allowed to read the local neighbor table.
            //noinspection ExpiredTargetSdkVersion
            targetSdk = 31
            manifestPlaceholders["appLabel"] = "Nice LED Lamps Local"
            buildConfigField("boolean", "FULL_LAN_SCAN", "true")
            signingConfig = signingConfigs.getByName("debug")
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
