plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.jvisawesome.retropocket"
    compileSdk = 35
    ndkVersion = "27.2.12479018"

    defaultConfig {
        applicationId = "com.jvisawesome.retropocket"
        minSdk = 28          // AAudio game usage + modern EGL; covers ~95% of devices
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"

        externalNativeBuild {
            cmake {
                arguments += listOf("-DANDROID_STL=c++_shared")
                // To build from a local mGBA checkout instead of downloading:
                // arguments += "-DMGBA_SOURCE_DIR=C:/path/to/mgba"
            }
        }
    }

    // Two apps from the same code. They install side by side.
    flavorDimensions += "app"
    productFlavors {
        create("emerald") {          // Frosty Emerald: one game, always in 3D
            dimension = "app"
            applicationId = "com.jvisawesome.frostyemerald"
            isDefault = true
            buildConfigField("boolean", "STANDALONE", "true")
            ndk { abiFilters += "arm64-v8a" }          // 3D battles are arm64 only
        }
        create("library") {          // Frosty GBA: the emulator with its game library
            dimension = "app"
            buildConfigField("boolean", "STANDALONE", "false")
            // arm64 = virtually every phone; x86_64 = Android Studio emulator.
            // Add "armeabi-v7a" if you need very old 32-bit phones.
            ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Debug-signed so a release build installs right away; use your own key to publish.
            signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            // Emulation is CPU-bound: keep native code optimized even in debug builds.
            externalNativeBuild { cmake { arguments += "-DCMAKE_BUILD_TYPE=Release" } }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging {
        jniLibs { useLegacyPackaging = false }
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.animation:animation")
}
