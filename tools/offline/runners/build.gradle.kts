// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

dependencies { implementation(libs.kotlinx.serialization.json) }

// Use the phone's reader and router directly, without needing the Android SDK or Compose.
kotlin.sourceSets.named("main") {
    kotlin.srcDir("../../../android/app/src/main/java/io/github/elija7580/publit")
    kotlin.include("offline/OfflinePack.kt", "offline/OfflineRouter.kt", "core/Geo.kt", "OracleMain.kt", "OracleTransferTime.kt")
}

tasks.register<Sync>("bundle") {
    from(tasks.named("jar"))
    from(configurations.named("runtimeClasspath"))
    into(providers.gradleProperty("runnerDir"))
}
