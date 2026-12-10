plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.mymaclab.deskreach"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.mymaclab.deskreach"
        minSdk = 30 // Android 11: low-latency encoder keys, IME enter action, wireless debugging
        targetSdk = 35
        versionCode = 7 // keep in step with DeviceFinder.phoneAppVersion (Mac) and Adb.PhoneAppVersion (Windows)
        versionName = "0.3.1"
    }
    buildTypes {
        release {
            isMinifyEnabled = true // Compose is large; shrinking brings the app from ~22 MB to a few
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.getByName("debug") // shortcut: debug key, make a release key before the Play Store
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
}

// The setup screen only (MainActivity, ui/). The mirroring server and the keyboard use no libraries.
dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
}
