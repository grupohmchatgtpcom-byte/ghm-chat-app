import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// La clave de firma: `android/key.properties` lo escribe GitHub Actions con los
// secretos del repositorio y NUNCA se commitea (.gitignore). Sin él, el APK
// sale con la clave de depuración: sirve para probar, no para repartir.
val propiedadesFirma = Properties()
val archivoFirma = rootProject.file("key.properties")
if (archivoFirma.exists()) {
    FileInputStream(archivoFirma).use { propiedadesFirma.load(it) }
}

android {
    namespace = "com.grupohmvenezuela.chat_ghm"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // Java 17 y el «desugaring» los pide el plugin de los avisos (flutter_local_notifications, 24 oct 2026).
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // NO se cambia después de repartir el primer APK: Android lo trataría
        // como otra app y nadie podría actualizar (ver README.md).
        applicationId = "com.grupohmvenezuela.chat_ghm"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 7.0 o más: lo piden el reproductor de video (24) y el grabador de notas de voz (23).
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            // PKCS12: la contraseña de la clave es la misma del almacén.
            storeFile = propiedadesFirma.getProperty("storeFile")?.let { file(it) }
            storePassword = propiedadesFirma.getProperty("storePassword")
            keyAlias = propiedadesFirma.getProperty("keyAlias")
            keyPassword = propiedadesFirma.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = if (archivoFirma.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

// En Windows, si la ruta del proyecto contiene espacios, `flutter_build.d` escapa `\ ` y Gradle puede marcar
// `compileFlutterBuild*` como UP-TO-DATE empaquetando un snapshot Dart viejo. Declarar explícitamente las entradas
// obliga a recompilar siempre que cambien `lib/`, `assets/` o `pubspec.yaml`.
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    inputs.dir(rootProject.file("../lib"))
    inputs.dir(rootProject.file("../assets"))
    inputs.file(rootProject.file("../pubspec.yaml"))
}

// `versionCode` estrictamente creciente entre versiones (`10000 + build * 10 + abiOffset`) para que tanto el APK
// universal (`offset = 0`) como los divididos por ABI (`1`, `2`, `4`) tengan siempre mayor `versionCode` que cualquier
// variante de una compilación anterior (incluyendo los `2083`/`2084` que dejó el esquema `abi * 1000 + build`).
androidComponents {
    onVariants { variant ->
        val baseBuild = flutter.versionCode ?: 1
        val abiOffsets = mapOf(
            "armeabi-v7a" to 1,
            "arm64-v8a" to 2,
            "x86_64" to 4,
        )
        variant.outputs.forEach { output ->
            val abiFilter = output.filters.find {
                it.filterType == com.android.build.api.variant.FilterConfiguration.FilterType.ABI
            }?.identifier
            val offset = if (abiFilter != null) (abiOffsets[abiFilter] ?: 0) else 0
            output.versionCode.set(10000 + baseBuild * 10 + offset)
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
