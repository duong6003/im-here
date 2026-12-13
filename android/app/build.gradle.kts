import java.util.Properties

plugins {
    id("com.android.application")
    kotlin("plugin.compose")
    kotlin("plugin.serialization")
}

android {
    namespace = "io.github.duong6003.imhere"
    compileSdk = 37

    val envProps = Properties().apply {
        listOf(
            rootProject.file("local.properties"),
            rootProject.file("../mobile/.env"),
        ).forEach { file ->
            if (file.exists()) {
                file.forEachLine { line ->
                    val trimmed = line.trim()
                    if (trimmed.isNotEmpty() && !trimmed.startsWith("#") && "=" in trimmed) {
                        val (k, v) = trimmed.split("=", limit = 2)
                        setProperty(k.trim(), v.trim().trim('"', '\''))
                    }
                }
            }
        }
    }
    val supabaseUrl = envProps.getProperty("SUPABASE_URL")
        ?: envProps.getProperty("EXPO_PUBLIC_SUPABASE_URL")
        ?: System.getenv("SUPABASE_URL")
        ?: System.getenv("EXPO_PUBLIC_SUPABASE_URL")
        ?: ""
    val supabaseAnonKey = envProps.getProperty("SUPABASE_ANON_KEY")
        ?: envProps.getProperty("EXPO_PUBLIC_SUPABASE_ANON_KEY")
        ?: System.getenv("SUPABASE_ANON_KEY")
        ?: System.getenv("EXPO_PUBLIC_SUPABASE_ANON_KEY")
        ?: ""

    defaultConfig {
        applicationId = "io.github.duong6003.imhere"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "0.1.0"
        buildConfigField("String", "SUPABASE_URL", "\"$supabaseUrl\"")
        buildConfigField("String", "SUPABASE_ANON_KEY", "\"$supabaseAnonKey\"")
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.all { it.useJUnitPlatform() }
    }
}

repositories {
    google()
    mavenCentral()
}

dependencies {
    implementation(project(":core"))
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    implementation(platform("androidx.compose:compose-bom:2026.09.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("io.github.kyant0:backdrop:2.0.1")
    implementation("androidx.activity:activity-compose:1.12.4")
    implementation("androidx.glance:glance-appwidget:1.2.0")
    implementation("androidx.camera:camera-camera2:1.5.3")
    implementation("androidx.camera:camera-lifecycle:1.5.3")
    implementation("androidx.camera:camera-view:1.5.3")
    implementation("androidx.camera:camera-video:1.5.3")
    implementation("androidx.media3:media3-exoplayer:1.9.0")
    implementation("androidx.media3:media3-transformer:1.9.0")
    implementation("androidx.media3:media3-ui:1.9.0")

    testImplementation(platform("org.junit:junit-bom:5.14.5"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}
