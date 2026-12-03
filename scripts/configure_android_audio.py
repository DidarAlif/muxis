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

    # 4. Ensure launcher Activity uses singleTask so clicking audio files routes to onNewIntent
    if 'android:launchMode="singleTop"' in text:
        text = text.replace(
            'android:launchMode="singleTop"',
            'android:launchMode="singleTask"',
            1,
        )
    elif 'android:launchMode=' not in text and "<activity" in text:
        text = text.replace(
            "<activity ",
            '<activity android:launchMode="singleTask" ',
            1,
        )

    # 5. Supabase OAuth deep link (`muxis://auth-callback`) inside launcher Activity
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

    # 6. Default Audio Player & "Open with MUXIS" intent filters for local/content audio
    if 'android:mimeType="audio/*"' not in text:
        audio_intent_block = (
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.VIEW"/>\n'
            '                <category android:name="android.intent.category.DEFAULT"/>\n'
            '                <data android:scheme="file"/>\n'
            '                <data android:scheme="content"/>\n'
            '                <data android:mimeType="audio/*"/>\n'
            '                <data android:mimeType="application/ogg"/>\n'
            '                <data android:mimeType="application/x-ogg"/>\n'
            '                <data android:mimeType="application/x-flac"/>\n'
            '            </intent-filter>\n'
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.MAIN"/>\n'
            '                <category android:name="android.intent.category.DEFAULT"/>\n'
            '                <category android:name="android.intent.category.APP_MUSIC"/>\n'
            '            </intent-filter>\n'
            '        </activity>'
        )
        text = text.replace("</activity>", audio_intent_block, 1)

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
                "import android.content.Intent\n"
                "import android.content.pm.PackageManager\n"
                "import android.media.MediaScannerConnection\n"
                "import android.net.Uri\n"
                "import android.os.Build\n"
                "import android.os.Bundle\n"
                "import android.os.Environment\n"
                "import android.os.Handler\n"
                "import android.os.Looper\n"
                "import android.provider.MediaStore\n"
                "import android.provider.OpenableColumns\n"
                "import android.provider.Settings\n"
                "import com.ryanheise.audioservice.AudioServiceActivity\n"
                "import io.flutter.embedding.engine.FlutterEngine\n"
                "import io.flutter.plugin.common.MethodChannel\n"
                "import java.io.File\n\n"
                "class MainActivity : AudioServiceActivity() {\n"
                "    private val mainHandler = Handler(Looper.getMainLooper())\n"
                "    private var pendingStoragePermResult: MethodChannel.Result? = null\n"
                "    private var externalAudioChannel: MethodChannel? = null\n"
                "    private val externalLock = Any()\n"
                "    private var externalChannelReady = false\n"
                "    private val pendingExternalAudioFiles = mutableListOf<String>()\n\n"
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
                "        album: String,\n"
                "        relativeSubdir: String\n"
                "    ): String? {\n"
                "        val srcFile = File(srcPath)\n"
                "        if (!srcFile.exists() || srcFile.length() == 0L) return null\n"
                "        val cleanSubdir = relativeSubdir.trim().trim('/', '\\\\').replace('\\\\', '/')\n"
                "        val lowerSub = cleanSubdir.lowercase()\n"
                "        val useDownloads = lowerSub == \"download\" ||\n"
                "            lowerSub.startsWith(\"download/\") ||\n"
                "            lowerSub == \"downloads\" ||\n"
                "            lowerSub.startsWith(\"downloads/\")\n"
                "        return try {\n"
                "            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {\n"
                "                val resolver = applicationContext.contentResolver\n"
                "                val targetCollection = if (useDownloads) {\n"
                "                    MediaStore.Downloads.EXTERNAL_CONTENT_URI\n"
                "                } else {\n"
                "                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI\n"
                "                }\n"
                "                val relPath = when {\n"
                "                    cleanSubdir.isEmpty() -> Environment.DIRECTORY_MUSIC + \"/MUXIS\"\n"
                "                    useDownloads && lowerSub.startsWith(\"downloads\") ->\n"
                "                        Environment.DIRECTORY_DOWNLOADS + cleanSubdir.substring(9)\n"
                "                    useDownloads ->\n"
                "                        Environment.DIRECTORY_DOWNLOADS + cleanSubdir.substring(8)\n"
                "                    else -> cleanSubdir\n"
                "                }\n"
                "                val values = ContentValues().apply {\n"
                "                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)\n"
                "                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)\n"
                "                    put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)\n"
                "                    if (!useDownloads) {\n"
                "                        if (title.isNotBlank()) put(MediaStore.Audio.Media.TITLE, title)\n"
                "                        if (artist.isNotBlank()) put(MediaStore.Audio.Media.ARTIST, artist)\n"
                "                        if (album.isNotBlank()) put(MediaStore.Audio.Media.ALBUM, album)\n"
                "                        put(MediaStore.Audio.Media.IS_MUSIC, 1)\n"
                "                    }\n"
                "                    put(MediaStore.MediaColumns.IS_PENDING, 1)\n"
                "                }\n"
                "                val uri = resolver.insert(targetCollection, values) ?: return null\n"
                "                resolver.openOutputStream(uri)?.use { outStream ->\n"
                "                    srcFile.inputStream().use { inStream -> inStream.copyTo(outStream) }\n"
                "                } ?: return null\n"
                "                val doneValues = ContentValues().apply {\n"
                "                    put(MediaStore.MediaColumns.IS_PENDING, 0)\n"
                "                }\n"
                "                resolver.update(uri, doneValues, null, null)\n"
                "                var resolvedPath: String? = null\n"
                "                try {\n"
                "                    resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use { cursor ->\n"
                "                        if (cursor.moveToFirst()) {\n"
                "                            val idx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)\n"
                "                            if (idx >= 0) resolvedPath = cursor.getString(idx)\n"
                "                        }\n"
                "                    }\n"
                "                } catch (_: Exception) {}\n"
                "                if (!resolvedPath.isNullOrBlank() && File(resolvedPath!!).exists() && File(resolvedPath!!).canRead()) {\n"
                "                    resolvedPath\n"
                "                } else {\n"
                "                    uri.toString()\n"
                "                }\n"
                "            } else {\n"
                "                @Suppress(\"DEPRECATION\")\n"
                "                val destDir = if (useDownloads) {\n"
                "                    val dlRoot = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)\n"
                "                    val tail = cleanSubdir.removePrefix(\"Downloads\").removePrefix(\"downloads\").removePrefix(\"Download\").removePrefix(\"download\").trimStart('/')\n"
                "                    if (tail.isEmpty()) File(dlRoot, \"MUXIS\") else File(dlRoot, tail)\n"
                "                } else {\n"
                "                    val musicRoot = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)\n"
                "                    val tail = cleanSubdir.removePrefix(\"Music\").removePrefix(\"music\").trimStart('/')\n"
                "                    if (tail.isEmpty()) File(musicRoot, \"MUXIS\") else File(musicRoot, tail)\n"
                "                }\n"
                "                if (!destDir.exists()) destDir.mkdirs()\n"
                "                val destFile = File(destDir, fileName)\n"
                "                srcFile.copyTo(destFile, overwrite = true)\n"
                "                MediaScannerConnection.scanFile(applicationContext, arrayOf(destFile.absolutePath), arrayOf(mimeType), null)\n"
                "                destFile.absolutePath\n"
                "            }\n"
                "        } catch (_: Exception) {\n"
                "            null\n"
                "        }\n"
                "    }\n\n"
                "    private fun extForMime(mime: String?): String {\n"
                "        val m = (mime ?: \"\").lowercase()\n"
                "        return when {\n"
                "            m.contains(\"mpeg\") || m.contains(\"mp3\") -> \".mp3\"\n"
                "            m.contains(\"flac\") -> \".flac\"\n"
                "            m.contains(\"wav\") -> \".wav\"\n"
                "            m.contains(\"opus\") -> \".opus\"\n"
                "            m.contains(\"ogg\") -> \".ogg\"\n"
                "            m.contains(\"aac\") -> \".aac\"\n"
                "            else -> \".m4a\"\n"
                "        }\n"
                "    }\n\n"
                "    private fun resolveUriToLocalAudioPath(uri: Uri): String? {\n"
                "        val scheme = uri.scheme?.lowercase() ?: return null\n"
                "        if (scheme == \"muxis\" || scheme == \"http\" || scheme == \"https\") return null\n"
                "        if (scheme == \"file\") {\n"
                "            val p = uri.path ?: return null\n"
                "            val f = File(p)\n"
                "            if (f.exists() && f.canRead()) return f.absolutePath\n"
                "            return null\n"
                "        }\n"
                "        if (scheme != \"content\") return null\n"
                "        return try {\n"
                "            val resolver = applicationContext.contentResolver\n"
                "            var displayName: String? = null\n"
                "            try {\n"
                "                resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->\n"
                "                    if (c.moveToFirst()) {\n"
                "                        val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)\n"
                "                        if (idx >= 0) displayName = c.getString(idx)\n"
                "                    }\n"
                "                }\n"
                "            } catch (_: Exception) {}\n"
                "            var cleanName = (displayName ?: \"muxis_audio\")\n"
                "                .map { ch -> if (ch < ' ' || ch in listOf('\\\\', '/', ':', '*', '?', '\"', '<', '>', '|')) '_' else ch }\n"
                "                .joinToString(\"\")\n"
                "                .trim()\n"
                "            if (cleanName.isEmpty()) cleanName = \"muxis_audio\"\n"
                "            if (!cleanName.contains('.')) {\n"
                "                cleanName += extForMime(resolver.getType(uri))\n"
                "            }\n"
                "            val dir = File(cacheDir, \"external_audio/\" + System.currentTimeMillis().toString())\n"
                "            if (!dir.exists()) dir.mkdirs()\n"
                "            val dest = File(dir, cleanName)\n"
                "            resolver.openInputStream(uri)?.use { input ->\n"
                "                dest.outputStream().use { output -> input.copyTo(output) }\n"
                "            } ?: return null\n"
                "            if (dest.exists() && dest.length() > 0L) dest.absolutePath else null\n"
                "        } catch (_: Exception) {\n"
                "            null\n"
                "        }\n"
                "    }\n\n"
                "    private fun deliverExternalAudioPath(path: String) {\n"
                "        var shouldNotify = false\n"
                "        synchronized(externalLock) {\n"
                "            if (externalChannelReady) {\n"
                "                shouldNotify = true\n"
                "            } else if (!pendingExternalAudioFiles.contains(path)) {\n"
                "                pendingExternalAudioFiles.add(path)\n"
                "            }\n"
                "        }\n"
                "        if (shouldNotify) {\n"
                "            mainHandler.post {\n"
                "                externalAudioChannel?.invokeMethod(\"onOpenAudioFile\", path)\n"
                "            }\n"
                "        }\n"
                "    }\n\n"
                "    private fun handleExternalAudioIntent(intent: Intent?) {\n"
                "        if (intent == null) return\n"
                "        val action = intent.action ?: return\n"
                "        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return\n"
                "        val uris = mutableListOf<Uri>()\n"
                "        intent.data?.let { uris.add(it) }\n"
                "        if (uris.isEmpty()) {\n"
                "            val clip = intent.clipData\n"
                "            if (clip != null) {\n"
                "                for (i in 0 until clip.itemCount) {\n"
                "                    clip.getItemAt(i)?.uri?.let { uris.add(it) }\n"
                "                }\n"
                "            }\n"
                "        }\n"
                "        if (uris.isEmpty()) return\n"
                "        Thread {\n"
                "            for (uri in uris) {\n"
                "                val localPath = resolveUriToLocalAudioPath(uri)\n"
                "                if (localPath != null) {\n"
                "                    deliverExternalAudioPath(localPath)\n"
                "                }\n"
                "            }\n"
                "        }.start()\n"
                "    }\n\n"
                "    override fun onCreate(savedInstanceState: Bundle?) {\n"
                "        super.onCreate(savedInstanceState)\n"
                "        handleExternalAudioIntent(intent)\n"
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
                "    override fun onNewIntent(intent: Intent) {\n"
                "        super.onNewIntent(intent)\n"
                "        setIntent(intent)\n"
                "        handleExternalAudioIntent(intent)\n"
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
                "                        val srcPath = (call.argument<String>(\"srcPath\") ?: call.argument<String>(\"sourcePath\")) ?: \"\"\n"
                "                        val fileName = call.argument<String>(\"fileName\") ?: \"MUXIS_Track.m4a\"\n"
                "                        val mimeType = call.argument<String>(\"mimeType\") ?: \"audio/mp4\"\n"
                "                        val title = call.argument<String>(\"title\") ?: \"\"\n"
                "                        val artist = call.argument<String>(\"artist\") ?: \"\"\n"
                "                        val album = call.argument<String>(\"album\") ?: \"\"\n"
                "                        val relativeSubdir = call.argument<String>(\"relativeSubdir\") ?: \"\"\n"
                "                        Thread {\n"
                "                            val saved = saveAudioFileToPublicMusic(srcPath, fileName, mimeType, title, artist, album, relativeSubdir)\n"
                "                            mainHandler.post { result.success(saved) }\n"
                "                        }.start()\n"
                "                    }\n"
                "                    else -> result.notImplemented()\n"
                "                }\n"
                "            }\n"
                "        val audioChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, \"app.muxis/external_audio\")\n"
                "        externalAudioChannel = audioChannel\n"
                "        audioChannel.setMethodCallHandler { call, result ->\n"
                "            when (call.method) {\n"
                "                \"getInitialAudioFiles\" -> {\n"
                "                    val initialList: List<String>\n"
                "                    synchronized(externalLock) {\n"
                "                        externalChannelReady = true\n"
                "                        initialList = ArrayList(pendingExternalAudioFiles)\n"
                "                        pendingExternalAudioFiles.clear()\n"
                "                    }\n"
                "                    result.success(initialList)\n"
                "                }\n"
                "                \"openDefaultAppsSettings\" -> {\n"
                "                    try {\n"
                "                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {\n"
                "                            Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)\n"
                "                        } else {\n"
                "                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {\n"
                "                                data = Uri.fromParts(\"package\", packageName, null)\n"
                "                            }\n"
                "                        }\n"
                "                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)\n"
                "                        startActivity(intent)\n"
                "                        result.success(true)\n"
                "                    } catch (_: Exception) {\n"
                "                        try {\n"
                "                            val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {\n"
                "                                data = Uri.fromParts(\"package\", packageName, null)\n"
                "                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)\n"
                "                            }\n"
                "                            startActivity(fallback)\n"
                "                            result.success(true)\n"
                "                        } catch (_: Exception) {\n"
                "                            result.success(false)\n"
                "                        }\n"
                "                    }\n"
                "                }\n"
                "                else -> result.notImplemented()\n"
                "            }\n"
                "        }\n"
                "    }\n"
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
