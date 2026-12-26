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

        // ARM phones: 32-bit (armeabi-v7a, most Android Go phones) and 64-bit
        // (arm64-v8a). Must match the target platforms kept in
        // android/build.gradle.kts: a library for an ABI with no app code
        // would let that device install an app that can't run. x86 Chromebooks
        // run the ARM code through translation.
        // With --split-per-abi Flutter sets the same two types as ABI splits
        // (one APK each), and Gradle refuses abiFilters next to them.
        if (project.findProperty("split-per-abi")?.toString()?.toBoolean() != true) {
            ndk {
                abiFilters.clear()
                abiFilters += listOf("armeabi-v7a", "arm64-v8a")
            }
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
            // Shrinking: drops unused Java/Kotlin code and Android resources.
            // Keep rules for plugins that ship none are in proguard-rules.pro;
            // resources looked up by name are kept in res/raw/keep_icons.xml.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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