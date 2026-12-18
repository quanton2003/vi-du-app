plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// pubspec.yaml is authoritative even when local.properties is stale in Android Studio.
val walletVersion = Regex("""(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$""")
    .find(rootProject.file("../pubspec.yaml").readText())
    ?: error("Expected version: x.y.z+build in pubspec.yaml")
val walletBuild = walletVersion.groupValues[2].toInt()
check(walletBuild > 5006) { "Older ARM64 releases already used 5006. Increase the pubspec build number." }

android {
    namespace = "com.example.vi_du"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.vi_du"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = walletBuild
        versionName = walletVersion.groupValues[1]
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
    implementation(platform("com.google.firebase:firebase-bom:35.3.0"))
}


// Flutter can retry failed installations by removing the existing application.
// Stop before handing an older APK to Flutter, including for split builds.
val walletAdb = androidComponents.sdkComponents.adb
val checkWalletVersion = tasks.register("checkWalletVersion") {
    doLast {
        fun query(vararg args: String): String {
            val process = ProcessBuilder(listOf(walletAdb.get().asFile.absolutePath) + args)
                .redirectErrorStream(true).start()
            val output = process.inputStream.bufferedReader().readText()
            check(process.waitFor() == 0) { "Unable to verify installed version: $output" }
            return output
        }
        val devices = query("devices").lineSequence().mapNotNull {
            Regex("""^(\S+)\s+device\s*$""").matchEntire(it)?.groupValues?.get(1)
        }.toList()
        for (serial in devices) {
            val info = query("-s", serial, "shell", "dumpsys", "package", "com.example.vi_du")
            val code = Regex("""\bversionCode=(\d+)""").find(info)?.groupValues?.get(1)?.toLongOrNull()
            if (code == null) {
                check(!info.contains("Package [com.example.vi_du]")) { "Cannot read installed version on $serial." }
                continue
            }
            check(walletBuild >= code) {
                "Blocked downgrade on $serial ($code -> $walletBuild). Increase version in pubspec.yaml. Do not uninstall."
            }
            logger.lifecycle("Ví Dư: installed $code, build $walletBuild on $serial")
        }
    }
}
tasks.named("preBuild") { dependsOn(checkWalletVersion) }
androidComponents.onVariants { variant ->
    variant.outputs.forEach { it.versionCode.set(walletBuild) }
}
