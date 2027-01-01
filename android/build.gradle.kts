allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    // On Windows, Kotlin's relocatable incremental caches fail when a plugin's
    // source directory (e.g. Pub Cache on C:\) is on a different drive root
    // from rootProject.projectDir (e.g. E:\).
    val projectRoot = projectDir.toPath().toAbsolutePath().root
    val rootProjectRoot = rootProject.projectDir.toPath().toAbsolutePath().root
    if (projectRoot != rootProjectRoot) {
        extensions.extraProperties["kotlin.incremental"] = "false"
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

// The locked audioplayers_android release still declares compileSdk 33,
// while its resolved AndroidX dependencies require at least API 34.
subprojects {
    if (name == "audioplayers_android") {
        afterEvaluate {
            extensions.getByName("android").withGroovyBuilder {
                "compileSdkVersion"(34)
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
