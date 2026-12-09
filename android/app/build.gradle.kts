plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.mymaclab.deskreach"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.mymaclab.deskreach"
        minSdk = 30 // Android 11: low-latency encoder keys, IME enter action, wireless debugging
        targetSdk = 35
        versionCode = 1
        versionName = "0.1"
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug") // shortcut: debug key, make a release key before the Play Store
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
