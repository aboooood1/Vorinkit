import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.vorinkit.vorinkit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.vorinkit.orin"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // arm64 only: Flutter engine, LAME and ONNX Runtime ship arm64;
        // without this, plugin AARs add ~45 MB of other-ABI native libs.
        ndk { abiFilters += listOf("arm64-v8a") }
    }

    // abiFilters alone does not strip plugin AAR native libs in this
    // AGP/Flutter combo (1.4.0 simple APK was 168.9MB with armeabi/x86_64
    // ONNX+MLKit libs). Exclude non-arm64 jniLibs from packaging.
    packaging {
        jniLibs {
            excludes += listOf(
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
            )
            // Compress the .so files inside the APK. AGP stores them
            // uncompressed by default, which is why the arm64 build was
            // 83 MB; deflated they cost roughly half, and Android extracts
            // them once at install.
            useLegacyPackaging = true
        }
    }

    // store = Play build (4 AdMob placements); simple = GitHub build (no ads).
    flavorDimensions += "edition"
    productFlavors {
        create("store") { dimension = "edition" }
        create("simple") { dimension = "edition" }
    }

    signingConfigs {
        create("release") {
            val propsFile = file("../../hidden_signing/vorinkit/key.properties")
            if (propsFile.exists()) {
                val props = Properties()
                props.load(FileInputStream(propsFile))
                storeFile = file(props.getProperty("storeFile"))
                storePassword = props.getProperty("storePassword")
                keyAlias = props.getProperty("keyAlias")
                keyPassword = props.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            // Real keystore when present; debug key otherwise so a local
            // release APK is still installable for phone testing.
            signingConfig = if (file("../../hidden_signing/vorinkit/key.properties").exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // On-device AI inference (AiEngine.kt, channel vorinkit/ai). Models
    // are user-downloaded pack files, never bundled. MIT licence: see
    // assets/licenses/onnxruntime-MIT.txt and the in-app licences page.
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.28.0")
}
