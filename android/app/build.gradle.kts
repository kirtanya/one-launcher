import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Permanent release key (kept outside the repo; see android/key.properties, which is gitignored).
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "com.kirtanya.one_launcher"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.kirtanya.one_launcher"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two apps from one codebase: the phone launcher, and One Launcher TV (lib/main_tv.dart,
    // android/app/src/tv). They install side by side (different ids) and share the Dart code.
    buildFeatures {
        resValues = true // the TV's Alexa topic (below)
    }

    flavorDimensions += "device"
    productFlavors {
        create("phone") {
            dimension = "device"
        }
        create("tv") {
            dimension = "device"
            applicationIdSuffix = ".tv"
            // "Alexa, ask One TV…" (AlexaRelay.kt): the secret ntfy topic, from ./alexa.topic (gitignored).
            val topic = rootProject.file("../alexa.topic").takeIf { it.exists() }?.readText()?.trim() ?: ""
            resValue("string", "alexa_topic", topic)
        }
    }

    signingConfigs {
        if (keyProps.containsKey("storeFile")) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    // Native code (the Flutter engine) is stored uncompressed by default: the phone runs it
    // straight from the APK, so the installed app is smallest and starts fastest.
    // `-PcompressLibs=true` compresses it instead — a much smaller file to send, but the phone
    // unpacks it on install (bigger once installed). Used for the shareable APK.
    packaging {
        jniLibs {
            useLegacyPackaging = (project.findProperty("compressLibs") as String?) == "true"
        }
    }

    buildTypes {
        release {
            // The permanent key when key.properties is present; otherwise the debug key so
            // release builds still work on a machine without it (those can't update installs).
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles("proguard-rules.pro") // keeps the reflectively attached SmartHomeBridge
        }
        debug {
            // Same key as release when present, so a debug build (hot reload on the TV) installs
            // over the release one and keeps its data — and back again.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

// Smart home (phone flavour only): Google's Home APIs SDK from the local repo android/home-sdk
// (gitignored, ~190 MB). Without it the phone app builds without the bridge and the Dart side
// reports "unavailable".
// Google Play build (PLAY_BUILD=true, tool/build_play.sh): no Home SDK, and src/play's manifest
// takes out what Play would question (App lock's service, the One Stream query). store/PLAY_REVIEW.md.
val playBuild = System.getenv("PLAY_BUILD") == "true"
if (playBuild) android.sourceSets.maybeCreate("phoneRelease").manifest.srcFile("src/play/AndroidManifest.xml")
// Play's package name: all our Play apps use zero.one.two.* (the sideloaded APKs stay com.kirtanya.one_launcher).
if (playBuild) android.productFlavors.getByName("phone").applicationId = "zero.one.two.launcher"
// Sideloaded phone builds show "One Launcher (Dev)" and a DEV badge on the icon (src/dev/res), so they
// stand apart from the Play install on the same phone. Play and TV keep the plain name and icon.
if (!playBuild) android.sourceSets.getByName("phone").res.srcDir("src/dev/res")
// ONLY_ABI=arm64-v8a: ship just that ABI. A plugin's .so (datastore) would otherwise add
// armeabi-v7a / x86_64 folders without Flutter's engine, and those phones would crash.
System.getenv("ONLY_ABI")?.split(",")?.let { keep ->
    android.packaging.jniLibs.excludes += listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64").filter { it !in keep }.map { "lib/$it/**" }
}
val homeSdkPresent = rootProject.file("home-sdk").exists() && !playBuild
if (!homeSdkPresent) {
    tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
        if (name.contains("Phone")) exclude("**/SmartHomeBridge.kt", "**/HomeConnectActivity.kt")
    }
    android.sourceSets.getByName("phone").manifest.srcFile("src/phone/AndroidManifest.absent.xml")
}
dependencies {
    if (homeSdkPresent) {
        "phoneImplementation"("com.google.android.gms:play-services-home:17.1.0")
        "phoneImplementation"("com.google.android.gms:play-services-home-types:17.1.0")
        // The SDK calls Mutex.unlock$default, which only exists in newer coroutines (1.8.0 crashes).
        "phoneImplementation"("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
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
