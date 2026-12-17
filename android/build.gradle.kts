allprojects {
    val quickJsGroup = "com.github.fast-development.android-js-runtimes"
    val quickJsModule = "fastdev-jsruntimes-quickjs"
    repositories {
        exclusiveContent {
            forRepository {
                maven { url = rootProject.uri("../third_party/maven") }
            }
            filter { includeModule(quickJsGroup, quickJsModule) }
        }
        google()
        mavenCentral()
    }

    // flutter_js requests the 4 KB build in both its own and the app's classpaths.
    configurations.configureEach {
        resolutionStrategy.dependencySubstitution {
            val quickJs = "$quickJsGroup:$quickJsModule"
            substitute(module("$quickJs:0.3.5")).using(module("$quickJs:0.3.6"))
                .because("QuickJS 0.3.6 supports 16 KB Android pages")
        }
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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
