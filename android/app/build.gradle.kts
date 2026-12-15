import java.util.Properties
import java.io.FileInputStream

// --- TRIDETA KEYSTORE LOGIC START ---
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
// --- TRIDETA KEYSTORE LOGIC END ---

// --- TRIDETA PHONE TYPE (ABI) START ---
// Which phones this APK is for. Default: 64-bit phones (arm64-v8a), the build
// every school has today. Pass trideta.abi=armeabi-v7a for the 32-bit APK.
val tridetaAbi: String = (project.findProperty("trideta.abi") as String?)?.trim() ?: "arm64-v8a"
require(tridetaAbi == "arm64-v8a" || tridetaAbi == "armeabi-v7a") {
    "trideta.abi must be arm64-v8a or armeabi-v7a, not '$tridetaAbi'"
}
// The 32-bit APK needs Flutter to compile the app code for 32-bit phones too,
// or it installs but cannot start. Flutter passes its --target-platform here.
// (Only checked for the 32-bit APK, so the normal build behaves as before.)
if (tridetaAbi == "armeabi-v7a") {
    val flutterTargets = (project.findProperty("target-platform") as String?)
        ?.split(",")?.map { it.trim() }
    if (flutterTargets != null && "android-arm" !in flutterTargets) {
        throw GradleException(
            "The 32-bit APK needs --target-platform android-arm " +
                "(Flutter was asked for ${flutterTargets.joinToString(",")})."
        )
    }
}
// --- TRIDETA PHONE TYPE (ABI) END ---

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.skynex.trideta"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // 🚨 ENABLE DESUGARING: Allows modern Java features used by notifications
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.skynex.trideta"
        // 🚨 REQUIRED: Desugaring requires minSdk 21 or higher
        minSdk = flutter.minSdkVersion 
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        
        // 🚨 MULTIDEX: Handles the large method count from Firebase + Local Notifications
        multiDexEnabled = true

        // Phones only (arm64-v8a). Windows Smart App Control on the build PC
        // blocks Flutter's x86_64 compiler, and an APK with x86_64 plugin
        // libraries but no x86_64 app code would crash on x86 devices; with
        // arm64 only, x86 Chromebooks run it through their ARM translation.
        // Without a filter, plugins' 32-bit libraries would let 32-bit phones
        // install an app that can't run.
        //
        // 32-bit phones (many Android Go phones) get their own APK, built
        // only on request, so the normal build stays exactly as it was:
        //   flutter build apk --release --target-platform android-arm \
        //     --android-project-arg trideta.abi=armeabi-v7a
        ndk {
            abiFilters.clear()
            abiFilters += listOf(tridetaAbi)
        }
    }

    // --- TRIDETA SIGNING CONFIG START ---
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            val keystoreFilePath = keystoreProperties.getProperty("storeFile")
            if (keystoreFilePath != null) {
                storeFile = file(keystoreFilePath)
            }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }
    // --- TRIDETA SIGNING CONFIG END ---

    buildTypes {
        release {
            // Real release key when android/key.properties exists (Play Store
            // builds); otherwise the debug key, so test APKs still build.
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
            // Add shrinkResources and minifyEnable here later if you want a smaller APK
        }
    }
}

dependencies {
    // 🚨 DESUGARING LIBRARY: The bridge that makes notifications work on older Androids
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // FileProvider for handing the downloaded update to the installer.
    implementation("androidx.core:core-ktx:1.13.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}