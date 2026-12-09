plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

// Release versionCode (Play, GitHub Releases, F-Droid): major * 1_000_000 + minor * 1_000 + patch of versionName.
// Written out as a plain number because F-Droid reads it from this file. Bump it together with versionName:
// the build stops when the code is lower than that. Exception: 1.3.1 carries 1004001, because a 1.4.0 test build
// (1004000) already went to Google Play on 06.12.2026 before the stable release was named 1.3, and Play only
// accepts higher codes.
val releaseVersionCode = 1004005

fun versionCodeOf(name: String): Int {
    val parts = name.split(".").map { it.toIntOrNull() ?: -1 }
    require(parts.size == 3 && parts.all { it in 0..999 }) { "versionName $name is not X.Y.Z with parts 0..999" }
    return parts[0] * 1_000_000 + parts[1] * 1_000 + parts[2]
}

android {
    namespace = "io.github.elija7580.publit"
    compileSdk { version = release(37) { minorApiLevel = 2 } }

    defaultConfig {
        // The real app ID: the native app replaces the old Skip build (uninstall that once: other signing key).
        applicationId = "io.github.elija7580.publit"
        minSdk = 26
        targetSdk = 36
        versionName = "1.3.5"
        check(releaseVersionCode >= versionCodeOf(versionName!!)) {
            "releaseVersionCode $releaseVersionCode is lower than versionName $versionName: set it to ${versionCodeOf(versionName!!)}"
        }
        // PUBLIT_VERSION_CODE wins. CI test builds count the run number; release builds (-Ppublit.release=true),
        // F-Droid and local builds use the fixed releaseVersionCode, so the same tag always gives the same versionCode.
        val ciRunNumber = System.getenv("GITHUB_RUN_NUMBER")?.takeIf { project.findProperty("publit.release") != "true" }
        versionCode = (System.getenv("PUBLIT_VERSION_CODE") ?: ciRunNumber)?.toInt() ?: releaseVersionCode
        // Device tests (src/androidTest): ticket recognition on an emulator, see android-device-test.yml.
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // The map's API (TransitGraph), the app's one data source since 09.12.2026 (https).
        buildConfigField("String", "MAP_BASE_URL", "\"https://api.transitgraph.unseenhorizonshq.com/\"")
        // The business API (Sherlane): the optional account, its trips, stops and usual routes, wallet, tickets, prices, shop.
        // Https only: the manifest refuses cleartext.
        buildConfigField("String", "API_BASE_URL", "\"https://api.sherlane.unseenhorizonshq.com/\"")
        // The web client ID the server accepts for Google sign-in (SherlaneAPI's Google:ClientId; public, not a secret).
        // Credential Manager asks Google for its token for this audience. The owner adds an Android OAuth client for
        // io.github.elija7580.publit with the signing SHA-1 in the same Google Cloud project; until then sign-in refuses.
        buildConfigField("String", "GOOGLE_SERVER_CLIENT_ID", "\"100518381218-fo0qortfr1r0a0dulqfca0fdnm0cfnqu.apps.googleusercontent.com\"")
        // Apple Services ID for the Android web sign-in (empty until the owner sets it; the button then says it is not set up).
        buildConfigField("String", "APPLE_SERVICES_ID", "\"\"")
        // Screenshot builds only: set to skip onboarding (demoDefaults). The data still comes from the map's API: the old
        // demo server answered in Transitous' format, which the app no longer reads.
        buildConfigField("String", "DEMO_API", "\"\"")
    }

    // One build for Google Play, GitHub Releases and F-Droid, without any Google library (Publit#226):
    // platform location, ZXing for codes, Tesseract for text, support via publit.eu, the watch over Bluetooth LE.

    // The Bluetooth protocol shared with the Wear OS app (Publit#242): plain Kotlin, no Google library.
    sourceSets["main"].kotlin.srcDir("../watchlink/src")

    signingConfigs {
        // A fixed test key (committed, not secret) so every test build installs over the previous one.
        // The Play upload key is never used here.
        create("test") {
            storeFile = file("publit-test.jks")
            storePassword = "publit-test"
            keyAlias = "publit-test"
            keyPassword = "publit-test"
        }
        // The Google Play upload key, only when its keystore is given (never committed): Play re-signs with
        // the app signing key it holds (Play App Signing). Build with PUBLIT_UPLOAD_KEYSTORE, ..._PASSWORD set.
        System.getenv("PUBLIT_UPLOAD_KEYSTORE")?.takeIf { it.isNotBlank() }?.let { path ->
            create("upload") {
                storeFile = file(path)
                storePassword = System.getenv("PUBLIT_UPLOAD_PASSWORD")
                keyAlias = System.getenv("PUBLIT_UPLOAD_ALIAS")?.takeIf { it.isNotBlank() } ?: "upload"
                keyPassword = System.getenv("PUBLIT_UPLOAD_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // -Ppublit.unsigned=true (F-Droid): an unsigned APK, signed afterwards by the store or compared
            // against the GitHub Release for a reproducible build.
            signingConfig = if (project.findProperty("publit.unsigned") == "true") null
                else signingConfigs.findByName("upload") ?: signingConfigs.getByName("test")
        }
        debug {
            applicationIdSuffix = ".debug"
            signingConfig = signingConfigs.getByName("test")
        }
        // Only for the "Website-Screenshots erstellen" workflow (android/screenshots): reproducible demo data
        // from a local server on the emulator host (10.0.2.2), no extra live sources. Never published.
        create("screenshots") {
            initWith(getByName("debug"))
            applicationIdSuffix = ".screenshots"
            versionNameSuffix = "-screenshots"
            matchingFallbacks += listOf("debug")
            buildConfigField("String", "DEMO_API", "\"http://10.0.2.2:8765\"")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    // MapLibre ships native code: one APK per ARM architecture keeps each small (Play uses bundles).
    // App bundles (Google Play, -Ppublit.bundle=true) split by ABI on Play's side and refuse multiple APKs here.
    splits { abi {
        isEnable = project.findProperty("publit.bundle") != "true"; reset(); include("arm64-v8a", "armeabi-v7a"); isUniversalApk = false
        // The screenshot workflow runs an x86_64 emulator: -Ppublit.emulatorAbi=true adds that APK.
        if (project.findProperty("publit.emulatorAbi") == "true") include("x86_64")
    } }
    buildFeatures { compose = true; buildConfig = true }
    packaging { resources { excludes += "/META-INF/{AL2.0,LGPL2.1}" } }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.process)
    implementation(libs.androidx.navigation.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.maplibre.opengl)
    implementation("androidx.glance:glance-appwidget:1.2.0")
    // Sign in with Google for the optional Sherlane account (as a3ccb62): Credential Manager (androidx, Apache-2.0) and
    // Google's ID token option. Without credentials-play-services-auth (it pulls in Google Play Services, which the
    // phone app must not carry, Publit#226), so the Google sheet comes from the system's Credential Manager: Android 14
    // and later. Older phones are told so; email and Apple sign-in work everywhere.
    // NOTE for the owner: googleid is published under the Android SDK licence, not an open-source one (see PORTING.md).
    implementation(libs.androidx.credentials)
    implementation(libs.google.identity.googleid)
    // Tickets, read on the device: Tesseract (Apache-2.0) for text, models in src/main/assets/tessdata;
    // ZXing (Apache-2.0) reads and draws codes.
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
    implementation("com.google.zxing:core:3.5.4")
    // Walking speed for smart routing, only when switched on.
    implementation("androidx.health.connect:connect-client:1.1.0")
    implementation("androidx.exifinterface:exifinterface:1.4.2")
    debugImplementation(libs.compose.ui.tooling)
    testImplementation(libs.junit)
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
}
