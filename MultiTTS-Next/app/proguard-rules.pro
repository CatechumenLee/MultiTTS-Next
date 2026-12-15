# Room derives this implementation name from VoiceDatabase at runtime.
-keep,allowoptimization class com.multitts.next.data.storage.VoiceDatabase {
    <init>();
}
-keep,allowoptimization class com.multitts.next.data.storage.VoiceDatabase_Impl {
    <init>();
}

# Android loads these components from the manifest and system TTS metadata.
-keep,allowoptimization class com.multitts.next.service.MultiTtsService {
    <init>();
}
-keep,allowoptimization class com.multitts.next.service.TtsSettingsActivity {
    <init>();
}
-keep,allowoptimization class com.multitts.next.service.ForwardForegroundService {
    <init>();
}

# Compose, Media3, and OkHttp supply consumer rules. The app's JSON and YAML
# codecs use explicit fields or node trees, and the HTTP server is called directly.

# SnakeYAML disables JavaBeans introspection on Android.
-dontwarn java.beans.BeanInfo
-dontwarn java.beans.FeatureDescriptor
-dontwarn java.beans.IntrospectionException
-dontwarn java.beans.Introspector
-dontwarn java.beans.PropertyDescriptor
