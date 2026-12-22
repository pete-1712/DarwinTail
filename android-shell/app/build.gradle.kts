plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "dev.glide.remote"
    compileSdk = 35

    defaultConfig {
        applicationId = "dev.glide.remote"
        minSdk = 26
        targetSdk = 35
        versionCode = 2
        versionName = "0.3.0"
    }

    signingConfigs {
        val ksPath = System.getenv("DARWINTAIL_KEYSTORE_PATH")
        if (!ksPath.isNullOrBlank()) {
            create("release") {
                storeFile = file(ksPath)
                storePassword = System.getenv("DARWINTAIL_KEYSTORE_PASS")
                keyAlias = System.getenv("DARWINTAIL_KEY_ALIAS") ?: "darwintail"
                keyPassword = System.getenv("DARWINTAIL_KEY_PASS")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}
