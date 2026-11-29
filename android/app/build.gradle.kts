import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter forwards dart-defines to Gradle; use the same source as ApiClient.
val dartDefines = (project.findProperty("dart-defines") as? String).orEmpty()
    .split(",").filter { it.isNotEmpty() }.associate {
        val pair = String(Base64.getDecoder().decode(it), Charsets.UTF_8).split("=", limit = 2)
        pair[0] to pair.getOrElse(1) { "" }
    }
val appLinkApi = dartDefines["API_BASE_URL"]?.let { URI(it) }

// Environment values override the ignored local configuration. Never log them.
val signingFile = rootProject.file("key.properties")
val signingProperties = Properties().apply {
    if (signingFile.isFile) signingFile.inputStream().use { load(it) }
}
fun signingValue(environment: String, property: String): String? =
    System.getenv(environment)?.takeIf { it.isNotBlank() }
        ?: signingProperties.getProperty(property)?.takeIf { it.isNotBlank() }
val releaseStore = signingValue("SKILLSENSE_ANDROID_KEYSTORE", "storeFile")
val releaseStorePassword = signingValue("SKILLSENSE_ANDROID_STORE_PASSWORD", "storePassword")
val releaseAlias = signingValue("SKILLSENSE_ANDROID_KEY_ALIAS", "keyAlias")
val releaseKeyPassword = signingValue("SKILLSENSE_ANDROID_KEY_PASSWORD", "keyPassword")
val releaseSigningReady = listOf(releaseStore, releaseStorePassword, releaseAlias, releaseKeyPassword).all { it != null }
// Debug and Web workflows remain usable without release secrets.
gradle.taskGraph.whenReady {
    if (allTasks.any { it.project == project && it.name.contains("Release", ignoreCase = true) }) {
        check(dartDefines["SKILLSENSE_STAGING"] == "true" ||
            dartDefines["CLERK_PUBLISHABLE_KEY"].orEmpty().startsWith("pk_live_")) {
            "Supply a live CLERK_PUBLISHABLE_KEY or explicitly select SKILLSENSE_STAGING."
        }
        check(releaseSigningReady && rootProject.file(releaseStore!!).isFile) {
            "Release signing is required. Configure SKILLSENSE_ANDROID_* or ignored android/key.properties."
        }
        check(appLinkApi?.scheme == "https" && !appLinkApi.host.isNullOrBlank() &&
            appLinkApi.userInfo == null && appLinkApi.rawQuery == null && appLinkApi.rawFragment == null &&
            appLinkApi.path.trimEnd('/') == "/api") {
            "Release requires an explicit HTTPS API_BASE_URL ending in /api."
        }
    }
}

android {
    namespace = "com.skillsense.skillsense_ai"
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.skillsense.skillsense_ai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Without an explicit HTTPS build environment, verified links are disabled.
        manifestPlaceholders["appLinkHost"] = appLinkApi?.takeIf { it.scheme == "https" }?.host ?: "links.invalid"
    }

    signingConfigs {
        create("release") {
            if (releaseSigningReady) {
                storeFile = rootProject.file(releaseStore!!)
                storePassword = releaseStorePassword
                keyAlias = releaseAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}

// The media bridge uses the same pinned WebRTC ABI as flutter_webrtc 1.6.3.
dependencies {
    implementation("io.github.webrtc-sdk:android:150.7871.04")
    testImplementation("junit:junit:4.13.2")
}
