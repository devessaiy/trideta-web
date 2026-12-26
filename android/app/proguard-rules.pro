# Code shrinking (R8) keep rules for Trideta release builds.
# Flutter, Firebase, ML Kit (QR scanning), Play services sign-in and the
# photo cropper bring their own rules. The plugins below ship none, so
# their Android code is kept whole: shrinking must never break receipt
# printing, notifications, secure sign-in storage, file saving or the
# in-app updater.

# The app itself (update installer channel, file provider).
-keep class com.skynex.trideta.** { *; }

# Bluetooth receipt printers.
-keep class id.kakzaki.blue_thermal_printer.** { *; }

# Local notifications (scheduled ones are saved with Gson and read back).
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Encrypted storage of the sign-in session.
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**

# Saving files (PDFs, CSVs) and photos to the gallery.
-keep class com.incrediblezayed.file_saver.** { *; }
-keep class org.apache.tika.** { *; }
-dontwarn org.apache.tika.**
-keep class studio.midoridesign.gal.** { *; }

# Flutter can reference Play Core (deferred components) that this app
# does not use.
-dontwarn com.google.android.play.core.**
