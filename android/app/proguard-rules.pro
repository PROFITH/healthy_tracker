# flutter_local_notifications guarda los avisos programados con Gson. Sin
# estas reglas, R8 (activo en las compilaciones release) borra la información
# de tipos genéricos y los avisos programados nunca llegan a mostrarse.
# Reglas de https://github.com/google/gson/blob/main/examples/android-proguard-example/proguard.cfg

-keepattributes Signature
-keepattributes *Annotation*
-dontwarn sun.misc.**

-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}

-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

# Clases del plugin que Gson serializa (detalles de cada aviso programado).
-keep class com.dexterous.** { *; }
