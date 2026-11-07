import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseStorePath = providers.environmentVariable("AGECARE_KEYSTORE_PATH").orNull
val releaseStorePassword = providers.environmentVariable("AGECARE_KEYSTORE_PASSWORD").orNull
val releaseKeyAlias = providers.environmentVariable("AGECARE_KEY_ALIAS").orNull
val releaseKeyPassword = providers.environmentVariable("AGECARE_KEY_PASSWORD").orNull
val releaseSigningReady = listOf(releaseStorePath, releaseStorePassword, releaseKeyAlias, releaseKeyPassword).all { !it.isNullOrBlank() }

android {
    namespace = "com.example.agecare_frontend"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        // La instalación QA no comparte sesión ni datos con la app habitual.
        val qaBuild = providers.gradleProperty("dart-defines").orNull.orEmpty()
            .split(",").any { encoded ->
                runCatching { String(Base64.getDecoder().decode(encoded)) }.getOrNull() == "MOBILE_QA=true"
            }
        applicationId = if (qaBuild) "com.example.agecare_frontend.qa" else "com.example.agecare_frontend"
        manifestPlaceholders["appLabel"] = if (qaBuild) "AgeCare QA" else "AgeCare"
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
        if (releaseSigningReady) {
            create("release") {
                storeFile = file(releaseStorePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }
    buildTypes {
        release {
            // Never silently distribute a release with development signing.
            signingConfig = if (releaseSigningReady) signingConfigs.getByName("release") else null
        }
    }
}

val verifyReleaseSigning by tasks.registering {
    doLast {
        check(releaseSigningReady) { "La distribución requiere firma propia. Configura las variables AGECARE_KEYSTORE_* y AGECARE_KEY_* fuera del repositorio." }
        check(!android.defaultConfig.applicationId.orEmpty().startsWith("com.example.")) { "Define el identificador oficial aprobado antes de distribuir AgeCare." }
    }
}
tasks.configureEach {
    if (name == "preReleaseBuild") dependsOn(verifyReleaseSigning)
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
