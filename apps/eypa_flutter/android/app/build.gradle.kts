import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseProperties = Properties()
val releasePropertiesPath = System.getenv("EYPA_ANDROID_SIGNING_PROPERTIES")
if (!releasePropertiesPath.isNullOrBlank()) {
    file(releasePropertiesPath).inputStream().use { releaseProperties.load(it) }
}
if (gradle.startParameter.taskNames.any { it.contains("Prod", true) && it.contains("Release", true) }) {
    require(!releasePropertiesPath.isNullOrBlank()) {
        "Production builds require EYPA_ANDROID_SIGNING_PROPERTIES; debug signing is not permitted."
    }
}

android {
    namespace = "cn.eqmemory.eypa"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.eypa.app"
        minSdk = 27
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["oauthScheme"] = "eypa"
    }

    signingConfigs {
        if (!releasePropertiesPath.isNullOrBlank()) {
            create("production") {
                storeFile = file(requireNotNull(releaseProperties.getProperty("storeFile")))
                storePassword = requireNotNull(releaseProperties.getProperty("storePassword"))
                keyAlias = requireNotNull(releaseProperties.getProperty("keyAlias"))
                keyPassword = requireNotNull(releaseProperties.getProperty("keyPassword"))
            }
        }
    }

    flavorDimensions += "environment"
    productFlavors {
        create("dev") {
            dimension = "environment"
            manifestPlaceholders["oauthScheme"] = "eypa"
            resValue("string", "app_name", "EYPA")
            signingConfig = signingConfigs.getByName("debug")
        }
        create("prod") {
            dimension = "environment"
            manifestPlaceholders["oauthScheme"] = "eypa"
            if (!releasePropertiesPath.isNullOrBlank()) {
                signingConfig = signingConfigs.getByName("production")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }

    // Flutter regenerates machine-local Windows paths in local.properties.
    // Android Lint treats that generated file's valid Java Properties escaping as an error.
    lint {
        disable += "PropertyEscape"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    constraints {
        implementation("com.google.guava:guava:33.8.0-android") {
            because("Fixes GHSA-xxph-c9ww-hj94 (CVE-2026-102554) in transitive Guava 33.3.1-android pulled by androidx.media3")
        }
    }
}

flutter {
    source = "../.."
}
