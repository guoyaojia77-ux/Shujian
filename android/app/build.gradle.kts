import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式签名：密钥和密码在仓库外，路径写在 android/key.properties（不进仓库）。
// 没有这个文件就不许打 release 包（下面 taskGraph 检查），不再悄悄退回调试签名。
// 发给用户的包还要再过一遍 tools/sign-release.py，补上「调试密钥 → 正式密钥」的传承证明，旧版用户才能覆盖安装。
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    // 按 UTF-8 读：密钥路径里有中文，Properties 默认的 ISO-8859-1 会读成乱码
    if (f.exists()) f.reader(Charsets.UTF_8).use { load(it) }
}

// 版本号第四位：pub 只认三段，单独写在 pubspec.yaml 的 shujian_patch（打包脚本读同一处，见 tools/app_version.py）。
val shujianPatch = Regex("(?m)^shujian_patch:\\s*(\\d+)\\s*$")
    .find(rootProject.file("../pubspec.yaml").readText())?.groupValues?.get(1)?.toInt()
    ?: throw GradleException("pubspec.yaml 里读不到 shujian_patch")

android {
    namespace = "com.shujian.shujian"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // 按机型分包（tools/build-release.py 用 --target-platform 单独构建每种架构）：
    // --target-platform 只筛 Flutter 自己的库；第三方原生库（ML Kit 识字等）在打包时把别的架构剔掉。
    // 不用 ndk.abiFilters：Flutter 的 Gradle 插件会把它清空重设。
    run {
        val abiOf = mapOf("android-arm64" to "arm64-v8a", "android-arm" to "armeabi-v7a", "android-x64" to "x86_64")
        val wanted = (project.findProperty("target-platform") as String?)
            ?.split(",")?.mapNotNull { abiOf[it.trim()] }.orEmpty()
        if (wanted.isNotEmpty() && wanted.size < abiOf.size) {
            packaging { jniLibs { excludes += (abiOf.values - wanted.toSet()).map { "lib/$it/**" } } }
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.shujian.shujian"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName + if (shujianPatch > 0) ".$shujianPatch" else ""

    }

    signingConfigs {
        create("release") {
            if (!keyProps.isEmpty) {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

gradle.taskGraph.whenReady {
    if (keyProps.isEmpty && allTasks.any { it.name.contains("Release") }) {
        throw GradleException(
            "没有 android/key.properties，不能打 release 包。正式密钥在仓库外，见 README「从源码构建」；" +
                "自己编译可以用 flutter build apk --debug。"
        )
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
    // 软件内更新用 FileProvider 把安装包交给系统安装器
    implementation("androidx.core:core:1.13.1")
    // 便签「扫描文档」：Google 的文档扫描界面（要求手机有 Google Play 服务，没有时如实报错）
    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0")
    // 便签「提取文字」：离线中文（含英文）识别模型，打包进安装包，不联网、不依赖 Google 服务
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
}
