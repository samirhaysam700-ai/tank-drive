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

    plugins.withId("com.android.library") {
        afterEvaluate {
            val ext = extensions.findByName("android")
            if (ext != null) {
                try {
                    val m = ext.javaClass.getMethod("setCompileSdk", Int::class.javaObjectType)
                    m.invoke(ext, 36)
                } catch (_: Exception) {
                    // Already configured by plugin
                }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
