import org.gradle.api.JavaVersion
import org.gradle.api.tasks.compile.JavaCompile
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// 64-bit only. Windows Smart App Control blocks Flutter's 32-bit ARM compiler
// (android-arm gen_snapshot) on the build PC, and Google Play accepts 64-bit-only
// apps. `flutter build` always passes
// -Ptarget-platform=android-arm,android-arm64,android-x64, so drop android-arm
// here, before the Flutter plugin in :app reads it. app/build.gradle.kts limits
// abiFilters to match, so no 32-bit libraries end up in the APK either.
project(":app") {
    // No property (e.g. a plain Gradle run) means Flutter's default list, which
    // includes android-arm, so start from the full list in that case too.
    val requested = findProperty("target-platform")?.toString()
        ?: "android-arm,android-arm64,android-x64"
    val kept = requested.split(",").map { it.trim() }
        .filter { it.isNotEmpty() && it != "android-arm" }
    if (kept.isEmpty()) {
        throw GradleException(
            "Trideta is 64-bit only: 32-bit (android-arm) phones are not supported."
        )
    }
    extra["target-platform"] = kept.joinToString(",")
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    afterEvaluate {
        if (project.name != "app" && project.extensions.findByName("android") != null) {
            project.extensions.configure<com.android.build.gradle.BaseExtension> {
                if (namespace == null) {
                    namespace = project.group.toString()
                }
                compileOptions {
                    sourceCompatibility = JavaVersion.VERSION_17
                    targetCompatibility = JavaVersion.VERSION_17
                }
            }
        }

        // Force all Java tasks to 17 AFTER plugins finish their own build.gradle
        project.tasks.withType<JavaCompile>().configureEach {
            sourceCompatibility = JavaVersion.VERSION_17.toString()
            targetCompatibility = JavaVersion.VERSION_17.toString()
        }

        // Force all Kotlin tasks to 17
        project.tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(JvmTarget.JVM_17)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

// Old plugins (e.g. blue_thermal_printer, compileSdk 31) fail AGP's AAR metadata
// check, because the AndroidX libraries the app uses need compileSdk 34+. Raise
// any plugin library below 34 to the app's compileSdk (36). This only changes
// which Android API the plugin compiles against; it doesn't change minSdk or
// targetSdk.
subprojects {
    plugins.withId("com.android.library") {
        extensions.getByType(
            com.android.build.api.variant.LibraryAndroidComponentsExtension::class.java
        ).finalizeDsl { android ->
            if ((android.compileSdk ?: 0) < 34) {
                android.compileSdk = 36
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}