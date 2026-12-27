import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "fr.contu.ventoux_ride"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "fr.contu.ventoux_ride"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // La clé de l'appli n'est pas dans le dépôt. Sans signing/cle.properties, l'APK reçoit la clé de test.
    val cle = Properties().apply {
        rootProject.file("../signing/cle.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    if (cle.isNotEmpty()) signingConfigs {
        create("ventoux") {
            storeFile = rootProject.file("../signing/" + cle.getProperty("fichier"))
            storePassword = cle.getProperty("motDePasse")
            keyAlias = cle.getProperty("alias")
            keyPassword = cle.getProperty("motDePasse")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (cle.isEmpty()) "debug" else "ventoux")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
