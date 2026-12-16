import com.android.build.api.instrumentation.*
import org.objectweb.asm.*
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// `--dart-define=MUSE_YT=true` makes the personal build. Only that one gets the
// YouTube, Yandex and Spotify code; anything else is the build fit to ship.
val personal = (project.findProperty("dart-defines") as String?).orEmpty()
    .split(",")
    .filter { it.isNotEmpty() }
    .any { String(Base64.getDecoder().decode(it)) == "MUSE_YT=true" }

android {
    namespace = "dev.muse.muse"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // The extractor uses java.time, which older Android lacks.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.muse.muse"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets {
        getByName("main") {
            kotlin.directories.add(if (personal) "src/personal/kotlin" else "src/store/kotlin")
        }
        if (personal) {
            getByName("release") { manifest.srcFile("src/personal/AndroidManifest.xml") }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles("proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    if (!personal) return@dependencies
    // YouTube extraction (signature + `n` parameter), as in rx-playa.
    implementation("com.github.TeamNewPipe:NewPipeExtractor:v0.26.3")
    implementation("com.github.TeamNewPipe:nanojson:e9d656ddb49a412a5a0a5d5ef20ca7ef09549996")
    implementation("org.jsoup:jsoup:1.22.2")
    implementation("com.google.protobuf:protobuf-javalite:4.35.0")
    implementation("org.mozilla:rhino:1.8.1")
    implementation("org.mozilla:rhino-engine:1.8.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}

// Without an NDK Gradle leaves debug symbols in the native libraries (the
// engine alone is 170 MB). Strip them with Termux's llvm-strip when present.
val termuxStrip = file("/data/data/com.termux/files/usr/bin/llvm-strip")
if (termuxStrip.exists()) {
    tasks.matching { it.name == "stripReleaseDebugSymbols" }.configureEach {
        val libs = layout.buildDirectory.dir("intermediates/stripped_native_libs/release/$name/out")
        val tool = termuxStrip.absolutePath
        doLast {
            libs.get().asFile.walk().filter { it.extension == "so" }.forEach { so ->
                val code = ProcessBuilder(tool, "--strip-unneeded", so.absolutePath).inheritIO().start().waitFor()
                check(code == 0) { "strip failed for ${so.name}" }
            }
        }
    }
}

// Keep the PCM tap when rebuilding the unminified Media3 dependency from Gradle.
abstract class RhythmSinkFactory : AsmClassVisitorFactory<InstrumentationParameters.None> {
    override fun isInstrumentable(classData: ClassData) =
        classData.className.startsWith("androidx.media3.exoplayer.audio.") ||
        classData.className.startsWith("com.google.android.exoplayer2.audio.")

    override fun createClassVisitor(classContext: ClassContext, nextClassVisitor: ClassVisitor): ClassVisitor =
        object : ClassVisitor(Opcodes.ASM9, nextClassVisitor) {
            override fun visitMethod(access: Int, name: String, descriptor: String, signature: String?,
                                     exceptions: Array<out String>?): MethodVisitor {
                val mv = super.visitMethod(access, name, descriptor, signature, exceptions)
                return object : MethodVisitor(Opcodes.ASM9, mv) {
                    override fun visitMethodInsn(op: Int, owner: String, method: String, desc: String, itf: Boolean) {
                        if (op == Opcodes.INVOKEVIRTUAL && owner == "android/media/AudioTrack" &&
                            ((method == "write" && desc == "(Ljava/nio/ByteBuffer;II)I") ||
                             (method == "flush" && desc == "()V"))) {
                            super.visitMethodInsn(Opcodes.INVOKESTATIC, "dev/muse/muse/Rhythm", method,
                                "(Landroid/media/AudioTrack;" + desc.substring(1), false)
                        } else super.visitMethodInsn(op, owner, method, desc, itf)
                    }
                }
            }
        }
}
androidComponents.onVariants { variant ->
    variant.instrumentation.transformClassesWith(RhythmSinkFactory::class.java, InstrumentationScope.ALL) {}
}
