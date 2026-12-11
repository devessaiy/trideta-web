import java.util.Properties
import java.io.FileInputStream

// --- TRIDETA KEYSTORE LOGIC START ---
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
// --- TRIDETA KEYSTORE LOGIC END ---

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
        ndk {
            abiFilters.clear()
            abiFilters += listOf("arm64-v8a")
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