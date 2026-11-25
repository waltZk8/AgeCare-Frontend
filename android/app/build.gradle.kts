import java.util.Base64
import java.net.URI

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
val officialApplicationId = providers.environmentVariable("AGECARE_ANDROID_APPLICATION_ID").orNull
val dartDefines = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",")
    .mapNotNull { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
val qaBuild = "MOBILE_QA=true" in dartDefines
val resolvedApplicationId = extensions.extraProperties.get("agecareApplicationId") as String
val configuredForApp = extensions.extraProperties.get("agecareFirebaseConfigured") == true

if (configuredForApp) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.lifecycle("AgeCare: avisos remotos desactivados. Firebase no está configurado para este identificador Android.")
}

android {
    namespace = "cl.agecare.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // La instalación QA no comparte sesión ni datos con la app habitual.
        applicationId = resolvedApplicationId
        manifestPlaceholders["appLabel"] = if (qaBuild) "AgeCare QA" else "AgeCare"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 28)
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
        check(!qaBuild && "USE_MOCKS=true" !in dartDefines) {
            "Una compilación de distribución debe usar el cliente real, sin MOBILE_QA ni USE_MOCKS."
        }
        check(officialApplicationId != null && !officialApplicationId.startsWith("com.example.")
            && officialApplicationId.matches(Regex("[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+"))) {
            "Configura el identificador aprobado en AGECARE_ANDROID_APPLICATION_ID."
        }
        val apiDefinitions = dartDefines.filter { it.startsWith("API_BASE_URL=") }
        val api = apiDefinitions.singleOrNull()?.substringAfter("=")?.let {
            runCatching { URI(it) }.getOrNull()
        }
        check(api != null && api.scheme == "https" && api.host != null
            && api.userInfo == null && api.rawQuery == null && api.rawFragment == null
            && api.rawPath.isNullOrEmpty()) {
            "Indica una sola API_BASE_URL HTTPS como origen, sin credenciales ni sufijo /api/v1."
        }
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
