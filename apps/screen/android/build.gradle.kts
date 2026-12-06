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
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Plugins published against an old compileSdk (flutter_webrtc is one) fail
// the AAR metadata check against today's AndroidX. Every library in the build
// is lifted to the app's compileSdk, and a namespace is filled in for plugins
// published before namespaces became mandatory. Reflection keeps this file
// free of a hard dependency on the Android Gradle Plugin classes.
subprojects {
    afterEvaluate {
        val androidExtension = extensions.findByName("android") ?: return@afterEvaluate
        runCatching {
            androidExtension.javaClass
                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(androidExtension, 36)
        }
        runCatching {
            val getNamespace = androidExtension.javaClass.getMethod("getNamespace")
            if (getNamespace.invoke(androidExtension) == null) {
                androidExtension.javaClass
                    .getMethod("setNamespace", String::class.java)
                    .invoke(androidExtension, project.group.toString())
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
