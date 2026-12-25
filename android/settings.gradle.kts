// Archive Watch — Android (Phase P4, docs/MULTIPLATFORM-PLAN.md §4.3).
// Single-module v1 spine; split core/feature modules only when growth demands.

pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        // Maven Central answers GitHub's shared runner addresses with 429. Google's copy of it is asked first;
        // Central still serves whatever the copy lacks.
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
    }
}

rootProject.name = "ArchiveWatch"
include(":app")
