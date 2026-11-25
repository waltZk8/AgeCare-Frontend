import groovy.json.JsonSlurper
import java.util.Base64

pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")

// Cargar el plugin solo cuando el APK resuelto tiene un cliente de Firebase.
// Así QA y las instalaciones sin configuración no necesitan resolverlo.
val googleServicesVersion = "4.6.0"
val dartFlags = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",")
    .mapNotNull { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
val applicationId = if ("MOBILE_QA=true" in dartFlags) "cl.agecare.app.qa"
    else providers.environmentVariable("AGECARE_ANDROID_APPLICATION_ID").orNull ?: "cl.agecare.app"
val googleConfig = file("app/google-services.json")
val configuredForApp = googleConfig.isFile && runCatching {
    val config = JsonSlurper().parse(googleConfig) as? Map<*, *>
    (config?.get("client") as? List<*>)?.any { entry ->
        val client = (entry as? Map<*, *>)?.get("client_info") as? Map<*, *>
        val android = client?.get("android_client_info") as? Map<*, *>
        android?.get("package_name") == applicationId
    } == true
}.getOrDefault(false)

gradle.beforeProject {
    if (path == ":app") {
        extensions.extraProperties.set("agecareApplicationId", applicationId)
        extensions.extraProperties.set("agecareFirebaseConfigured", configuredForApp)
        if (configuredForApp) {
            buildscript.repositories.google()
            buildscript.repositories.mavenCentral()
            buildscript.dependencies.add("classpath", "com.google.gms:google-services:$googleServicesVersion")
        }
    }
}
