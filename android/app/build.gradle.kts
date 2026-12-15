import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val dollariumSigning = Properties()
val signingFile = rootProject.file("key.properties")
if (signingFile.isFile) signingFile.inputStream().use { dollariumSigning.load(it) }

android {
    namespace = "art.calcifer.dollarium"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true

        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "art.calcifer.dollarium"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (project.hasProperty("smallTestApk")) {
        defaultConfig.ndk.abiFilters.add("arm64-v8a")
        packaging.jniLibs.useLegacyPackaging = true
    }

    signingConfigs {
        if (signingFile.isFile) create("dollariumRelease") {
            storeFile = rootProject.file(dollariumSigning.getProperty("storeFile"))
            storePassword = dollariumSigning.getProperty("storePassword")
            keyAlias = dollariumSigning.getProperty("keyAlias")
            keyPassword = dollariumSigning.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            // No private keys are packaged with source. Default is an installable test build.
            signingConfig = if (project.hasProperty("unsignedStoreApk")) null
                else signingConfigs.getByName(if (signingFile.isFile) "dollariumRelease" else "debug")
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
    implementation("androidx.appcompat:appcompat:1.7.1")
}
