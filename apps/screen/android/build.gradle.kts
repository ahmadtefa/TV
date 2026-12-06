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

// Plugins published against an old compileSdk (flutter_webrtc is one) fail the
// AAR metadata check against today's AndroidX. Every library in the build is
// lifted to the app's compileSdk as soon as its Android plugin is applied, and
// a namespace is filled in for plugins published before namespaces became
// mandatory. Reflection keeps this file free of a hard dependency on the
// Android Gradle Plugin classes.
subprojects {
    plugins.withId("com.android.library") {
        val androidExtension = extensions.findByName("android") ?: return@withId
        val classOfExtension = androidExtension.javaClass
        classOfExtension.methods
            .filter { method ->
                method.parameterTypes.size == 1 &&
                    (method.parameterTypes[0] == Int::class.javaPrimitiveType ||
                        method.parameterTypes[0] == java.lang.Integer::class.java) &&
                    method.name.lowercase() in
                    setOf("setcompilesdk", "compilesdkversion", "setcompilesdkversion")
            }
            .forEach { method -> runCatching { method.invoke(androidExtension, 36) } }
        logger.lifecycle("kayan: ${project.path} Android library lifted to compileSdk 36")
        runCatching {
            val current = androidExtension.javaClass.getMethod("getNamespace")
                .invoke(androidExtension)
            if (current == null) {
                androidExtension.javaClass
                    .getMethod("setNamespace", String::class.java)
                    .invoke(androidExtension, project.group.toString())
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
