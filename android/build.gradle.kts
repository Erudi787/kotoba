allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// file_picker 11.x skips the Kotlin plugin on AGP 9, assuming AGP's built-in
// Kotlin, but this project keeps android.builtInKotlin=false (flutter_tts and
// share_plus still apply the Kotlin plugin themselves, which built-in Kotlin
// rejects). Without this its Kotlin sources don't compile ("cannot find symbol
// FilePickerPlugin"). Remove when file_picker checks the flag, or when every
// plugin here supports built-in Kotlin and the flag can be flipped.
subprojects {
    if (project.name == "file_picker") {
        pluginManager.withPlugin("com.android.library") {
            pluginManager.apply("org.jetbrains.kotlin.android")
            // Match file_picker's Java target (17); Kotlin would default to the JDK's.
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile>().configureEach {
                compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
