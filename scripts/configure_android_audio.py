#!/usr/bin/env python3
"""
Configures generated Android scaffolding (`flutter create --platforms=android`)
with:
  1. App label ("MUXIS") and deep-link intent filter (`muxis://auth-callback`)
  2. audio_service foreground media service + MediaButtonReceiver + Android 14
     `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `FOREGROUND_SERVICE`, `WAKE_LOCK`, and
     `POST_NOTIFICATIONS` permissions
  3. MainActivity subclassing `com.ryanheise.audioservice.AudioServiceActivity`
  4. Backgroundless notification small icon (`drawable/ic_muxis_notification.png`)
"""

from pathlib import Path
import shutil


def configure_manifest(manifest_path: Path) -> None:
    text = manifest_path.read_text(encoding="utf-8")

    # 1. Ensure xmlns:tools namespace on <manifest ...> for tools:ignore
    if "xmlns:tools=" not in text:
        text = text.replace(
            "<manifest ",
            '<manifest xmlns:tools="http://schemas.android.com/tools" ',
            1,
        )

    # 2. App display name & cleartext traffic support for global radio streams
    text = text.replace('android:label="muxis"', 'android:label="MUXIS"')
    if "android:usesCleartextTraffic=" not in text:
        text = text.replace(
            "<application ",
            '<application android:usesCleartextTraffic="true" ',
            1,
        )

    # 3. Required internet, storage scan, background audio & notification permissions
    required_perms = [
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>',
        '<uses-permission android:name="android.permission.WAKE_LOCK"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.READ_MEDIA_AUDIO"/>',
        '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>',
        '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>',
    ]
    missing_perms = [p for p in required_perms if p not in text]
    if missing_perms:
        perm_block = "    " + "\n    ".join(missing_perms) + "\n    <application"
        text = text.replace("<application", perm_block, 1)

    # 4. Supabase OAuth deep link (`muxis://auth-callback`) inside launcher Activity
    if 'android:scheme="muxis"' not in text:
        intent_block = (
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.VIEW"/>\n'
            '                <category android:name="android.intent.category.DEFAULT"/>\n'
            '                <category android:name="android.intent.category.BROWSABLE"/>\n'
            '                <data android:scheme="muxis" android:host="auth-callback"/>\n'
            '            </intent-filter>\n'
            '        </activity>'
        )
        text = text.replace("</activity>", intent_block, 1)

    # 5. audio_service foreground service + MediaButtonReceiver inside <application>
    if "com.ryanheise.audioservice.AudioService" not in text:
        service_block = (
            '        <service\n'
            '            android:name="com.ryanheise.audioservice.AudioService"\n'
            '            android:foregroundServiceType="mediaPlayback"\n'
            '            android:exported="true"\n'
            '            tools:ignore="Instantiatable">\n'
            '            <intent-filter>\n'
            '                <action android:name="android.media.browse.MediaBrowserService"/>\n'
            '            </intent-filter>\n'
            '        </service>\n'
            '        <receiver\n'
            '            android:name="com.ryanheise.audioservice.MediaButtonReceiver"\n'
            '            android:exported="true">\n'
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.MEDIA_BUTTON"/>\n'
            '            </intent-filter>\n'
            '        </receiver>\n'
            '    </application>'
        )
        text = text.replace("</application>", service_block, 1)

    manifest_path.write_text(text, encoding="utf-8")


def configure_main_activity(android_src_root: Path) -> None:
    import re

    candidates = list(android_src_root.rglob("MainActivity.kt")) + list(
        android_src_root.rglob("MainActivity.java")
    )
    for activity_file in candidates:
        content = activity_file.read_text(encoding="utf-8")
        if activity_file.suffix == ".kt":
            pkg_match = re.search(r"^\s*(package\s+[^\s;]+)", content, re.MULTILINE)
            pkg_line = pkg_match.group(1) if pkg_match else "package app.muxis.muxis"
            new_content = (
                f"{pkg_line}\n\n"
                "import android.Manifest\n"
                "import android.content.ContentValues\n"
                "import android.content.pm.PackageManager\n"
                "import android.media.MediaScannerConnection\n"
                "import android.os.Build\n"
                "import android.os.Bundle\n"
                "import android.os.Environment\n"
                "import android.provider.MediaStore\n"
                "import com.ryanheise.audioservice.AudioServiceActivity\n"
                "import io.flutter.embedding.engine.FlutterEngine\n"
                "import io.flutter.plugin.common.MethodChannel\n"
                "import java.io.File\n\n"
                "class MainActivity : AudioServiceActivity() {\n"
                "    private var pendingStoragePermResult: MethodChannel.Result? = null\n\n"
                "    private fun hasAudioStoragePermission(): Boolean {\n"
                "        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {\n"
                "            checkSelfPermission(Manifest.permission.READ_MEDIA_AUDIO) == PackageManager.PERMISSION_GRANTED\n"
                "        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {\n"
                "            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED\n"
                "        } else {\n"
                "            true\n"
                "        }\n"
                "    }\n\n"
                "    private fun saveAudioFileToPublicMusic(\n"
                "        srcPath: String,\n"
                "        fileName: String,\n"
                "        mimeType: String,\n"
                "        title: String,\n"
                "        artist: String,\n"
                "        album: String\n"
                "    ): String? {\n"
                "        val srcFile = File(srcPath)\n"
                "        if (!srcFile.exists() || srcFile.length() == 0L) return null\n"
                "        return try {\n"
                "            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {\n"
                "                val values = ContentValues().apply {\n"
                "                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)\n"
                "                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)\n"
                "                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_MUSIC + \"/MUXIS\")\n"
                "                    if (title.isNotBlank()) put(MediaStore.Audio.Media.TITLE, title)\n"
                "                    if (artist.isNotBlank()) put(MediaStore.Audio.Media.ARTIST, artist)\n"
                "                    if (album.isNotBlank()) put(MediaStore.Audio.Media.ALBUM, album)\n"
                "                    put(MediaStore.Audio.Media.IS_MUSIC, 1)\n"
                "                    put(MediaStore.Audio.Media.IS_PENDING, 1)\n"
                "                }\n"
                "                val resolver = applicationContext.contentResolver\n"
                "                val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values) ?: return null\n"
                "                resolver.openOutputStream(uri)?.use { outStream ->\n"
                "                    srcFile.inputStream().use { inStream -> inStream.copyTo(outStream) }\n"
                "                } ?: return null\n"
                "                val doneValues = ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }\n"
                "                resolver.update(uri, doneValues, null, null)\n"
                "                var resolvedPath: String? = null\n"
                "                resolver.query(uri, arrayOf(MediaStore.Audio.Media.DATA), null, null, null)?.use { cursor ->\n"
                "                    if (cursor.moveToFirst()) {\n"
                "                        val idx = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)\n"
                "                        if (idx >= 0) resolvedPath = cursor.getString(idx)\n"
                "                    }\n"
                "                }\n"
                "                if (!resolvedPath.isNullOrBlank() && File(resolvedPath!!).exists()) resolvedPath else uri.toString()\n"
                "            } else {\n"
                "                @Suppress(\"DEPRECATION\")\n"
                "                val musicRoot = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)\n"
                "                val muxisDir = File(musicRoot, \"MUXIS\")\n"
                "                if (!muxisDir.exists()) muxisDir.mkdirs()\n"
                "                val destFile = File(muxisDir, fileName)\n"
                "                srcFile.copyTo(destFile, overwrite = true)\n"
                "                MediaScannerConnection.scanFile(applicationContext, arrayOf(destFile.absolutePath), arrayOf(mimeType), null)\n"
                "                destFile.absolutePath\n"
                "            }\n"
                "        } catch (_: Exception) {\n"
                "            null\n"
                "        }\n"
                "    }\n\n"
                "    override fun onCreate(savedInstanceState: Bundle?) {\n"
                "        super.onCreate(savedInstanceState)\n"
                "        val toRequest = mutableListOf<String>()\n"
                "        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {\n"
                "            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {\n"
                "                toRequest.add(Manifest.permission.POST_NOTIFICATIONS)\n"
                "            }\n"
                "            if (checkSelfPermission(Manifest.permission.READ_MEDIA_AUDIO) != PackageManager.PERMISSION_GRANTED) {\n"
                "                toRequest.add(Manifest.permission.READ_MEDIA_AUDIO)\n"
                "            }\n"
                "        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {\n"
                "            if (checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {\n"
                "                toRequest.add(Manifest.permission.READ_EXTERNAL_STORAGE)\n"
                "            }\n"
                "            if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P && checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {\n"
                "                toRequest.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)\n"
                "            }\n"
                "        }\n"
                "        if (toRequest.isNotEmpty()) {\n"
                "            requestPermissions(toRequest.toTypedArray(), 1001)\n"
                "        }\n"
                "    }\n\n"
                "    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n"
                "        super.configureFlutterEngine(flutterEngine)\n"
                "        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, \"app.muxis/storage_permissions\")\n"
                "            .setMethodCallHandler { call, result ->\n"
                "                when (call.method) {\n"
                "                    \"requestAudioStoragePermission\" -> {\n"
                "                        if (hasAudioStoragePermission()) {\n"
                "                            result.success(true)\n"
                "                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {\n"
                "                            pendingStoragePermResult?.success(false)\n"
                "                            pendingStoragePermResult = result\n"
                "                            val perm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {\n"
                "                                Manifest.permission.READ_MEDIA_AUDIO\n"
                "                            } else {\n"
                "                                Manifest.permission.READ_EXTERNAL_STORAGE\n"
                "                            }\n"
                "                            requestPermissions(arrayOf(perm), 1002)\n"
                "                        } else {\n"
                "                            result.success(true)\n"
                "                        }\n"
                "                    }\n"
                "                    \"saveAudioFileToPublicMusic\" -> {\n"
                "                        val srcPath = call.argument<String>(\"srcPath\") ?: \"\"\n"
                "                        val fileName = call.argument<String>(\"fileName\") ?: \"MUXIS_Track.m4a\"\n"
                "                        val mimeType = call.argument<String>(\"mimeType\") ?: \"audio/mp4\"\n"
                "                        val title = call.argument<String>(\"title\") ?: \"\"\n"
                "                        val artist = call.argument<String>(\"artist\") ?: \"\"\n"
                "                        val album = call.argument<String>(\"album\") ?: \"\"\n"
                "                        result.success(saveAudioFileToPublicMusic(srcPath, fileName, mimeType, title, artist, album))\n"
                "                    }\n"
                "                    else -> result.notImplemented()\n"
                "                }\n"
                "            }\n"
                "    }\n\n"
                "    override fun onRequestPermissionsResult(\n"
                "        requestCode: Int,\n"
                "        permissions: Array<out String>,\n"
                "        grantResults: IntArray\n"
                "    ) {\n"
                "        super.onRequestPermissionsResult(requestCode, permissions, grantResults)\n"
                "        if (requestCode == 1002) {\n"
                "            val pending = pendingStoragePermResult\n"
                "            pendingStoragePermResult = null\n"
                "            pending?.success(hasAudioStoragePermission())\n"
                "        }\n"
                "    }\n"
                "}\n"
            )
            activity_file.write_text(new_content, encoding="utf-8")
        else:
            if "AudioServiceActivity" in content:
                continue
            content = content.replace(
                "import io.flutter.embedding.android.FlutterActivity;",
                "import com.ryanheise.audioservice.AudioServiceActivity;",
            ).replace(
                "extends FlutterActivity",
                "extends AudioServiceActivity",
            )
            activity_file.write_text(content, encoding="utf-8")


def configure_notification_icon(repo_root: Path) -> None:
    drawable_dir = repo_root / "android" / "app" / "src" / "main" / "res" / "drawable"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    src_mark = repo_root / "assets" / "brand" / "muxis_mark_square.png"
    if not src_mark.exists():
        src_mark = repo_root / "assets" / "brand" / "muxis_mark.png"
    if src_mark.exists():
        shutil.copy2(src_mark, drawable_dir / "ic_muxis_notification.png")


def configure_release_signing(repo_root: Path) -> None:
    import re

    app_dir = repo_root / "android" / "app"
    groovy_gradle = app_dir / "build.gradle"
    kotlin_gradle = app_dir / "build.gradle.kts"

    if groovy_gradle.exists():
        text = groovy_gradle.read_text(encoding="utf-8")
        if not re.search(r"\bsigningConfigs\s*\{", text):
            signing_block = (
                "    signingConfigs {\n"
                "        release {\n"
                '            if (rootProject.file("key.properties").exists()) {\n'
                "                def props = new java.util.Properties()\n"
                '                props.load(new java.io.FileInputStream(rootProject.file("key.properties")))\n'
                '                keyAlias props.getProperty("keyAlias")\n'
                '                keyPassword props.getProperty("keyPassword")\n'
                '                storeFile rootProject.file(props.getProperty("storeFile"))\n'
                '                storePassword props.getProperty("storePassword")\n'
                "            }\n"
                "        }\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = re.sub(r"\bbuildTypes\s*\{", signing_block, text, count=1)

        text = re.sub(
            r'signingConfig\s*=?\s*signingConfigs\.(?:getByName\(["\']debug["\']\)|debug)',
            'signingConfig = rootProject.file("key.properties").exists() ? signingConfigs.getByName("release") : signingConfigs.getByName("debug")',
            text,
        )
        groovy_gradle.write_text(text, encoding="utf-8")

    elif kotlin_gradle.exists():
        text = kotlin_gradle.read_text(encoding="utf-8")
        if not re.search(r"\bsigningConfigs\s*\{", text):
            signing_block = (
                "    signingConfigs {\n"
                '        create("release") {\n'
                '            val ksPropsFile = rootProject.file("key.properties")\n'
                "            if (ksPropsFile.exists()) {\n"
                "                val props = java.util.Properties()\n"
                "                props.load(java.io.FileInputStream(ksPropsFile))\n"
                '                keyAlias = props.getProperty("keyAlias")\n'
                '                keyPassword = props.getProperty("keyPassword")\n'
                '                storeFile = rootProject.file(props.getProperty("storeFile"))\n'
                '                storePassword = props.getProperty("storePassword")\n'
                "            }\n"
                "        }\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = re.sub(r"\bbuildTypes\s*\{", signing_block, text, count=1)

        text = re.sub(
            r'signingConfig\s*=\s*signingConfigs\.getByName\(["\']debug["\']\)',
            'signingConfig = if (rootProject.file("key.properties").exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
            text,
        )
        kotlin_gradle.write_text(text, encoding="utf-8")


def main() -> None:
    repo_root = Path.cwd()
    manifest = repo_root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    src_root = repo_root / "android" / "app" / "src" / "main"
    if manifest.exists():
        configure_manifest(manifest)
    if src_root.exists():
        configure_main_activity(src_root)
        configure_notification_icon(repo_root)
    configure_release_signing(repo_root)
    print("Configured Android audio_service manifest, MainActivity, notification icon, and release signing.")


if __name__ == "__main__":
    main()
