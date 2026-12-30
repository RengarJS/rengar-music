import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.RengarJS.RengarMusic"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.RengarJS.RengarMusic"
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

    val buildingRelease = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
    val signing = Properties()
    val localKeys = rootProject.file("key.properties")
    if (buildingRelease && System.getenv().keys.none { it.startsWith("RENGAR_ANDROID_") } && localKeys.isFile) {
        localKeys.inputStream().use { signing.load(it) }
    }
    val releaseStorePath = System.getenv("RENGAR_ANDROID_KEYSTORE")
        ?: signing.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { rootProject.file(it).absolutePath }
    val releaseStorePassword = System.getenv("RENGAR_ANDROID_STORE_PASSWORD") ?: signing.getProperty("storePassword")
    val releaseKeyAlias = System.getenv("RENGAR_ANDROID_KEY_ALIAS") ?: signing.getProperty("keyAlias")
    val releaseKeyPassword = System.getenv("RENGAR_ANDROID_KEY_PASSWORD") ?: signing.getProperty("keyPassword")
    val releaseCredentials = listOf(releaseStorePath, releaseStorePassword, releaseKeyAlias, releaseKeyPassword)
    val hasReleaseCredentials = releaseCredentials.all { !it.isNullOrBlank() }
    if (buildingRelease && !hasReleaseCredentials) {
        throw GradleException("请完整配置 RENGAR_ANDROID_* 签名环境变量或 android/key.properties。")
    }
    if (buildingRelease) {
        packaging.jniLibs.excludes += setOf("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")
    }

    signingConfigs {
        if (hasReleaseCredentials) {
            create("release") {
                storeFile = file(releaseStorePath!!)
                storeType = "PKCS12"
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }
    buildTypes {
        release {
            // Flutter's target platform alone does not filter every plugin's native libraries.
            ndk { abiFilters += "arm64-v8a" }
            if (hasReleaseCredentials) signingConfig = signingConfigs.getByName("release")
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
