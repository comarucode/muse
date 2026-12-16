# The PoToken page calls these from JavaScript by name.
-keepclassmembers class dev.muse.muse.PoMinter {
    @android.webkit.JavascriptInterface <methods>;
}

# NewPipeExtractor, its JS engine and protobuf are used by name / reflection.
-keep class org.schabi.newpipe.extractor.** { *; }
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.** { *; }
-keep class com.google.protobuf.** { *; }
-dontwarn javax.script.**
-dontwarn java.beans.**
-dontwarn jdk.dynalink.**
-dontwarn org.mozilla.javascript.tools.**
-dontwarn org.mozilla.javascript.xml.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**

-keep class dev.muse.muse.Deck { *; }
-keep class dev.muse.muse.Deck$* { *; }
