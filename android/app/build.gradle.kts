// :app — composition root. Single module; manual DI via AppContainer.

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

// Shared data plane (docs/CATALOG-CONTRACT.md): the bundled first-paint
// seed.sqlite and the featured.json fallback are the SAME files the Apple
// apps bundle — copied from the repo at build time, never duplicated in git.
abstract class SyncSharedAssets : DefaultTask() {
    @get:InputFiles
    abstract val sources: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outDir: DirectoryProperty

    @TaskAction
    fun run() {
        val dir = outDir.get().asFile
        dir.mkdirs()
        sources.files.forEach { it.copyTo(File(dir, it.name), overwrite = true) }
    }
}

val syncSharedAssets = tasks.register<SyncSharedAssets>("syncSharedAssets") {
    val repoRoot = rootDir.parentFile
    sources.from(
        File(repoRoot, "ArchiveWatch/ArchiveWatch/seed.sqlite"),
        File(repoRoot, "featured.json"),
        File(repoRoot, "ArchiveWatch/ArchiveWatch/collection_metadata.json"),
    )
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(
            syncSharedAssets,
            SyncSharedAssets::outDir,
        )
    }
}

/** The one version number (Decision 101). Fails loudly rather than guessing:
 *  a silent fallback would put the drift straight back. */
val marketingVersion: String = rootProject.file("../AppVersion.xcconfig")
    .readLines()
    .firstOrNull { it.trimStart().startsWith("MARKETING_VERSION") }
    ?.substringAfter("=")?.trim()
    ?: error("MARKETING_VERSION not found in AppVersion.xcconfig")

android {
    namespace = "app.archivewatch.android"
    // The 2026.05 Compose BOM requires API 37 to compile against;
    // targetSdk 37 since 2026-09-29, after walking Android 17's target-gated
    // changes on a Pixel running 17 (docs/research/ANDROID-DESIGN-LOOP.md BC).
    compileSdk = 37

    defaultConfig {
        // Play Console app record was created as com.archivewatch.app — the
        // applicationId must match it. The Kotlin namespace above stays
        // app.archivewatch.android (source packages don't move).
        applicationId = "com.archivewatch.app"
        // Android 6+ is the FIRE TV floor (owner, 2026-09-25; Decision 141); the
        // google flavor raises its own to 24 (Decision 165). Lint NewApi
        // must stay clean at this floor, and the ISRG roots in
        // network_security_config.xml are what let Android 6.0-7.0 download
        // the catalog at all.
        minSdk = 23
        targetSdk = 37
        // Play rejects ANY previously-uploaded versionCode — bump +1 before
        // every Play upload, even if that upload was never released.
        versionCode = 76
        // Marketing version tracks the Apple apps so a user report names one
        // version family across platforms — READ from AppVersion.xcconfig
        // rather than copied, because copying is what went wrong: this line
        // said 1.42.6 while the Apple apps were at 1.42.94, so for 88 patch
        // versions an Android user reporting a problem named a version family
        // that had not existed for weeks. The comment already claimed the
        // contract (Decision 101, "AppVersion.xcconfig is the ONE version
        // number"); nothing enforced it.
        versionName = marketingVersion

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        vectorDrawables { useSupportLibrary = true }
    }

    // Store flavors (Decision 047 §6.6). The ONLY difference is Google Play
    // Services: Cast is GMS-dependent, and Fire OS has no GMS, so linking Cast
    // into the Fire build would crash it at runtime — not at build time, which
    // is exactly why this is a hard structural split rather than a code guard.
    // tools/audit_fire_tv_gms.py gates the amazon variant in CI.
    // Drive-sync activation (Decision 028): set awGoogleServerClientId in
    // ~/.gradle/gradle.properties (or CI env) once the owner creates the
    // OAuth client — docs/google-oauth-setup.md. Empty = feature hidden.
    defaultConfig {
        buildConfigField(
            "String", "AW_GOOGLE_SERVER_CLIENT_ID",
            "\"${providers.gradleProperty("awGoogleServerClientId").orNull ?: ""}\"",
        )
        // OpenSubtitles shared API key (the download QUOTA follows the
        // viewer's own account; this key only carries request rate). Local:
        // ~/.gradle/gradle.properties; CI: the OPENSUBTITLES_API_KEY secret.
        // Watch Together Studio — Twitch (docs/WATCH-TOGETHER.md §6.1). A PUBLIC
        // client: no secret, no PKCE, and the SAME id Apple uses, because a
        // Twitch client id is not device-specific. Local:
        // ~/.gradle/gradle.properties as awTwitchClientId; CI: TWITCH_CLIENT_ID.
        // Empty = the sign-in row says so rather than offering a dead button.
        buildConfigField(
            "String", "AW_TWITCH_CLIENT_ID",
            "\"${providers.gradleProperty("awTwitchClientId").orNull
                ?: System.getenv("TWITCH_CLIENT_ID") ?: ""}\"",
        )
        buildConfigField(
            "String", "OPENSUBTITLES_API_KEY",
            "\"${providers.gradleProperty("awOpenSubtitlesApiKey").orNull
                ?: System.getenv("OPENSUBTITLES_API_KEY") ?: ""}\"",
        )
    }

    flavorDimensions += "store"
    productFlavors {
        create("google") {
            dimension = "store"
            // Same applicationId — Play is the store for this flavor.
            // Android 7: Play's automatic protection refuses a bundle below
            // API 24 (upload of vc67 rejected 2026-10-15; owner chose to raise
            // the Play floor, Decision 165). Fire TV keeps 23 below.
            minSdk = 24
        }
        create("amazon") {
            dimension = "store"
            // Fire OS 7 (API 28) and older Fire TVs; the whole app now shares
            // this floor (Decision 141).
            minSdk = 23
            // Amazon Appstore. Deliberately ZERO GMS: no Cast, no Play
            // Services of any kind. If you are about to add a dependency
            // here, check it first with tools/audit_fire_tv_gms.py.
        }
    }

    signingConfigs {
        // Upload key lives OUTSIDE git (~/keystores); creds come from the
        // user-level ~/.gradle/gradle.properties. Release stays buildable
        // (unsigned) on machines without them. Play App Signing will hold
        // the production key once the Play listing exists.
        create("release") {
            val keystorePath = providers.gradleProperty("UPLOAD_KEYSTORE_PATH").orNull
            if (keystorePath != null) {
                storeFile = file(keystorePath)
                storePassword = providers.gradleProperty("UPLOAD_KEYSTORE_PASSWORD").orNull
                keyAlias = providers.gradleProperty("UPLOAD_KEY_ALIAS").orNull
                keyPassword = providers.gradleProperty("UPLOAD_KEY_PASSWORD").orNull
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
            isDebuggable = true
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = signingConfigs.getByName("release")
            // Embed native-lib symbol tables (BUNDLE-METADATA/…debugsymbols)
            // so Play can symbolicate crashes/ANRs in libsqliteJni & friends —
            // clears the Console's "no debug symbols" warning. Needs an NDK
            // (auto-provisioned via cmdline-tools).
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }
        }
        // The capture build (tools/shots.json): beside the real app, with src/shots/ (the
        // screen gallery). Never uploaded.
        create("shots") {
            initWith(getByName("debug"))
            applicationIdSuffix = ".shots"
            versionNameSuffix = "-shots"
            matchingFallbacks += "debug"
        }
        // What a viewer installs, beside the real app: for timing and for an R8 smoke
        // test on a device. Never uploaded (signed with the debug key).
        create("timing") {
            initWith(getByName("release"))
            applicationIdSuffix = ".timing"
            versionNameSuffix = "-timing"
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += "release"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    androidResources {
        // Keep the 18 MB seed DB stored (mmap-able, faster first copy).
        noCompress += "sqlite"
    }

    packaging {
        resources {
            excludes += setOf(
                "/META-INF/{AL2.0,LGPL2.1}",
                "/META-INF/LICENSE*",
            )
        }
    }
}

dependencies {
    // material3 1.5.0-alpha19 (held at the Android 6 floor, Decision 141) is
    // compiled against THIS foundation. A newer library once dragged foundation
    // to 1.12.0 stable and the TV crashed at runtime with an AbstractMethodError
    // (CustomStyle.applyStyle) that no compile could see; a strict version turns
    // that into a failed build.
    constraints {
        implementation("androidx.compose.foundation:foundation") {
            version { strictly(libs.versions.compose.foundation.get()) }
        }
    }
    implementation(platform(libs.compose.bom))
    androidTestImplementation(platform(libs.compose.bom))
    implementation(libs.bundles.compose.core)
    debugImplementation(libs.compose.ui.tooling)

    implementation(libs.bundles.adaptive)

    // Compose for TV — the 10-foot D-pad surfaces (docs/TV-DESIGN.md §6.1).
    // tv-material ONLY; tv-foundation no longer exists.
    implementation(libs.tv.material)
    // QR generation for the TV Share overlay (the tvOS ShareSheet QR,
    // PARITY §4). zxing:core is Apache-2, dependency-free, and tiny.
    implementation(libs.zxing.core)
    // Keychain analogue for the OpenSubtitles credentials.
    implementation(libs.security.crypto)
    // Home-screen widgets (the iOS WidgetKit suite's analogue, PARITY §8).
    implementation(libs.glance.appwidget)
    // Google TV Watch Next (home-screen Continue Watching, PARITY §8)
    implementation(libs.tvprovider)

    implementation(libs.activity.compose)
    // MainActivity is a FragmentActivity: the Cast MediaRouteButton shows its
    // chooser as a DialogFragment and threw on every tap under ComponentActivity.
    implementation(libs.fragment)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.lifecycle.process)

    implementation(libs.coroutines.core)
    implementation(libs.coroutines.android)
    implementation(libs.kotlinx.serialization.json)

    implementation(libs.datastore.preferences)
    implementation(libs.sqlite)
    implementation(libs.sqlite.bundled)

    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)

    implementation(libs.okhttp)

    implementation(libs.bundles.media3)

    // Cast — GOOGLE FLAVOR ONLY. `googleImplementation` is what keeps GMS out
    // of the amazon variant; a plain `implementation` here would silently
    // break Fire TV (docs/TV-DESIGN.md §6.6).
    "googleImplementation"(libs.play.services.cast.framework)
    // Drive App Data sync (google flavor only — Decision 028/047): the
    // authorization API for the appdata scope. Fire stays GMS-free.
    "googleImplementation"(libs.play.services.auth)
    "googleImplementation"(libs.media3.cast)

    implementation(libs.splashscreen)

    testImplementation(libs.junit)
    // The REAL org.json in JVM unit tests. Android stubs every method of its
    // bundled org.json and throws "not mocked", so any test touching a network
    // client's parsing fails for a reason that has nothing to do with the code
    // under test — which is how StudioTwitchAuthTest first failed. org.json is
    // this app's house style for network JSON (OpenSubtitlesClient,
    // PlaylistShare, ArchiveVersions), so without this NONE of that parsing was
    // unit-testable.
    testImplementation(libs.org.json)
    // A real SQLite on the JVM, so a grid's ORDER BY is tested against rows
    // rather than as a string (BrowseSortOrderTest).
    testImplementation(libs.sqlite.jdbc)
    testImplementation(libs.coroutines.test)
    androidTestImplementation(libs.junit.ext)
    androidTestImplementation(libs.espresso.core)
}
