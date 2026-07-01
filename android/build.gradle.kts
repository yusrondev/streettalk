buildscript {
    extra.set("kotlin_version", "1.8.22")
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:1.8.22")
    }
}

extra.set("kotlin_version", "1.8.22")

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

subprojects {
    val configureTasks = Action<Project> {
        val android = extensions.findByName("android")
        val javaTarget = if (android != null) {
            try {
                val compileOptions = android.javaClass.getMethod("getCompileOptions").invoke(android)
                val targetCompat = compileOptions.javaClass.getMethod("getTargetCompatibility").invoke(compileOptions)
                targetCompat.toString()
            } catch (e: Exception) {
                "17"
            }
        } else {
            "17"
        }
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            kotlinOptions {
                jvmTarget = javaTarget
            }
        }
    }
    if (state.executed) {
        configureTasks.execute(this)
    } else {
        afterEvaluate(configureTasks)
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
