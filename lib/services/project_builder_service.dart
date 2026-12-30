import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import '../models/github_models.dart';

class ProjectBuilderService {
  /// Runs fast local pre-build health checks before uploading to GitHub Actions.
  static List<String> validateProjectFiles(Map<String, Uint8List> files) {
    final issues = <String>[];
    if (files.isEmpty) {
      issues.add('المشروع فارغ ولا يحتوي على أي ملفات.');
      return issues;
    }

    final isFlutter = files.containsKey('pubspec.yaml');
    final isNativeKotlin = !isFlutter &&
        files.keys.any((k) =>
            k == 'settings.gradle' ||
            k == 'settings.gradle.kts' ||
            k == 'app/build.gradle' ||
            k == 'app/build.gradle.kts');

    if (!isFlutter && !isNativeKotlin) {
      issues.add('لم يتم العثور على pubspec.yaml (Flutter) أو ملفات Gradle (Kotlin) في جذر المشروع.');
    }

    if (isFlutter) {
      final pub = utf8.decode(files['pubspec.yaml']!, allowMalformed: true);
      if (!RegExp(r'^name:\s*\S+', multiLine: true).hasMatch(pub)) {
        issues.add('ملف pubspec.yaml ينقصه حقل name: الخاص بالمشروع.');
      }
      if (!files.containsKey('lib/main.dart')) {
        issues.add('ملف lib/main.dart غير موجود — قد يفشل البناء.');
      } else {
        final mainTxt = utf8.decode(files['lib/main.dart']!, allowMalformed: true);
        if (!mainTxt.contains('main(')) {
          issues.add('ملف lib/main.dart لا يحتوي على دالة main().');
        }
      }
      if (pub.contains("sdk: '>=2.") || pub.contains('sdk: ">=2.')) {
        issues.add('إصدار Dart SDK في pubspec.yaml قديم (>=2.x) وقد يسبب تعارضاً مع Flutter الحديث.');
      }
    }

    if (files.length > 350) {
      issues.add('المشروع يحتوي على ${files.length} ملفاً — يُنصح بحذف مجلدات build/ أو .dart_tool/ لتسريع الرفع.');
    }
    return issues;
  }

  static Map<String, Uint8List> extractZipSafely(Uint8List zipBytes) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final rawFiles = <String, Uint8List>{};

    for (final file in archive) {
      if (!file.isFile) continue;
      final normalized = file.name.replaceAll('\\', '/');
      if (normalized.startsWith('/') ||
          normalized.contains('../') ||
          normalized == '..') {
        throw Exception('مسار غير آمن داخل الأرشيف: $normalized');
      }
      if (normalized.startsWith('__MACOSX/') ||
          normalized.endsWith('.DS_Store')) {
        continue;
      }
      rawFiles[normalized] = Uint8List.fromList(file.content as List<int>);
    }

    if (rawFiles.isEmpty) {
      throw Exception('ملف ZIP فارغ ولا يحتوي على ملفات للرفع.');
    }

    final paths = rawFiles.keys.toList();
    final firstSegments = paths.map((p) => p.split('/').first).toSet();
    if (firstSegments.length == 1 && paths.every((p) => p.contains('/'))) {
      final prefix = '${firstSegments.first}/';
      final stripped = <String, Uint8List>{};
      for (final entry in rawFiles.entries) {
        final clean = entry.key.substring(prefix.length);
        if (clean.isNotEmpty) stripped[clean] = entry.value;
      }
      return stripped;
    }

    return rawFiles;
  }

  static Map<String, Uint8List> generateAndroidIconSet(
      Uint8List sourceImageBytes) {
    final decoded = img.decodeImage(sourceImageBytes);
    if (decoded == null) {
      throw Exception('تعذر قراءة صورة الأيقونة. اختر صورة PNG أو JPG صالحة.');
    }

    final minSide =
        decoded.width < decoded.height ? decoded.width : decoded.height;
    final square = img.copyCrop(
      decoded,
      x: (decoded.width - minSide) ~/ 2,
      y: (decoded.height - minSide) ~/ 2,
      width: minSide,
      height: minSide,
    );

    final out = <String, Uint8List>{};
    final master = img.copyResize(square,
        width: 512, height: 512, interpolation: img.Interpolation.cubic);
    out['assets/icon/app_icon.png'] = Uint8List.fromList(img.encodePng(master));

    const densities = {
      'mipmap-mdpi': 48,
      'mipmap-hdpi': 72,
      'mipmap-xhdpi': 96,
      'mipmap-xxhdpi': 144,
      'mipmap-xxxhdpi': 192,
    };

    for (final entry in densities.entries) {
      final resized = img.copyResize(square,
          width: entry.value,
          height: entry.value,
          interpolation: img.Interpolation.cubic);
      out['android_res/${entry.key}/ic_launcher.png'] =
          Uint8List.fromList(img.encodePng(resized));
    }

    return out;
  }

  static Map<String, Uint8List> applyCustomizations({
    required Map<String, Uint8List> projectFiles,
    required PreBuildConfig config,
    Uint8List? customIconBytes,
  }) {
    final files = Map<String, Uint8List>.from(projectFiles);

    if (files.containsKey('pubspec.yaml')) {
      var pubspecStr =
          utf8.decode(files['pubspec.yaml']!, allowMalformed: true);
      final newVersion = '${config.versionName}+${config.versionCode}';
      if (RegExp(r'^version:\s*.*$', multiLine: true).hasMatch(pubspecStr)) {
        pubspecStr = pubspecStr.replaceFirst(
          RegExp(r'^version:\s*.*$', multiLine: true),
          'version: $newVersion',
        );
      } else {
        pubspecStr = '$pubspecStr\nversion: $newVersion\n';
      }

      // Inject any visually selected Flutter packages into dependencies:
      if (config.extraPackages.isNotEmpty) {
        final toAdd = StringBuffer();
        for (final entry in config.extraPackages.entries) {
          final pkgPattern =
              RegExp('^\\s*${RegExp.escape(entry.key)}\\s*:', multiLine: true);
          if (!pkgPattern.hasMatch(pubspecStr)) {
            toAdd.writeln('  ${entry.key}: ${entry.value}');
          }
        }
        if (toAdd.isNotEmpty) {
          final sdkAnchor = RegExp(r'(sdk:\s*flutter\s*\n)');
          if (sdkAnchor.hasMatch(pubspecStr)) {
            pubspecStr = pubspecStr.replaceFirstMapped(
              sdkAnchor,
              (m) => '${m.group(1)}${toAdd.toString()}',
            );
          }
        }
      }

      files['pubspec.yaml'] = Uint8List.fromList(utf8.encode(pubspecStr));
    }

    final isNativeKotlin = !files.containsKey('pubspec.yaml') &&
        files.keys.any((k) =>
            k == 'settings.gradle' ||
            k == 'settings.gradle.kts' ||
            k == 'app/build.gradle' ||
            k == 'app/build.gradle.kts');

    if (!isNativeKotlin &&
        (config.admobAppId.trim().isNotEmpty ||
            config.apiBaseUrl.trim().isNotEmpty)) {
      final safeAdmob = config.admobAppId.trim().replaceAll("'", "");
      final safeApi = config.apiBaseUrl.trim().replaceAll("'", "");
      final safeApp = config.appLabel.trim().replaceAll("'", "");
      final cfgDart = '''// Generated automatically by AppForge Pro
class AppConfig {
  static const String appName = '$safeApp';
  static const String admobAppId = '$safeAdmob';
  static const String apiBaseUrl = '$safeApi';
}
''';
      files['lib/app_config.dart'] = Uint8List.fromList(utf8.encode(cfgDart));
    }

    if (customIconBytes != null) {
      files.addAll(generateAndroidIconSet(customIconBytes));
    }

    final hasWorkflow = files.keys.any(
      (k) =>
          k.startsWith('.github/workflows/') &&
          (k.endsWith('.yml') || k.endsWith('.yaml')),
    );

    if (config.autoInjectWorkflow || !hasWorkflow) {
      final workflowYaml = isNativeKotlin
          ? _generateNativeKotlinWorkflowYaml(config: config)
          : _generateSmartWorkflowYaml(
              config: config,
              hasCustomIcon: customIconBytes != null ||
                  files.keys.any((k) => k.startsWith('android_res/')),
            );
      files['.github/workflows/build.yml'] =
          Uint8List.fromList(utf8.encode(workflowYaml));
    }

    return files;
  }

  static String _generateSmartWorkflowYaml({
    required PreBuildConfig config,
    required bool hasCustomIcon,
  }) {
    final safeLabel =
        config.appLabel.replaceAll("'", "").replaceAll('"', '').trim();
    final safePkg = config.packageId.trim();
    final parts = safePkg.split('.');
    final org = parts.length >= 2
        ? parts.sublist(0, parts.length - 1).join('.')
        : 'com.appforge';
    final projName = parts.isNotEmpty
        ? parts.last.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')
        : 'my_app';
    final safeAdmob =
        config.admobAppId.replaceAll("'", "").replaceAll('"', '').trim();
    final splashHex = config.splashHexColor.trim().isEmpty
        ? '#07101E'
        : config.splashHexColor.trim();
    final permsList = config.androidPermissions.isEmpty
        ? ['INTERNET']
        : config.androidPermissions;
    final permsPy = permsList.map((p) => '"$p"').join(', ');

    final buildSplitAbi = config.outputFormat == BuildOutputFormat.apkSplitAbi;
    final buildApk = config.outputFormat == BuildOutputFormat.apkOnly ||
        config.outputFormat == BuildOutputFormat.both;
    final buildAab = config.outputFormat == BuildOutputFormat.aabOnly ||
        config.outputFormat == BuildOutputFormat.both;

    final buf = StringBuffer();
    buf.writeln('name: AppForge Pro Smart Build');
    buf.writeln('');
    buf.writeln('on:');
    buf.writeln('  push:');
    buf.writeln('    branches: [ main, master ]');
    buf.writeln('  workflow_dispatch:');
    buf.writeln('');
    buf.writeln('jobs:');
    buf.writeln('  build:');
    buf.writeln('    runs-on: ubuntu-latest');
    buf.writeln('    permissions:');
    buf.writeln('      contents: write');
    buf.writeln('    steps:');
    buf.writeln('      - name: Checkout code');
    buf.writeln('        uses: actions/checkout@v4');
    buf.writeln('');
    buf.writeln('      - name: Setup Java 17');
    buf.writeln('        uses: actions/setup-java@v5');
    buf.writeln('        with:');
    buf.writeln("          distribution: 'temurin'");
    buf.writeln("          java-version: '17'");
    buf.writeln('');
    buf.writeln('      - name: Setup Flutter');
    buf.writeln('        uses: subosito/flutter-action@v2');
    buf.writeln('        with:');
    buf.writeln("          channel: 'stable'");
    buf.writeln('          cache: true');
    buf.writeln('');
    buf.writeln('      - name: Prepare Android project');
    buf.writeln('        run: |');
    buf.writeln('          if [ ! -d "android" ]; then');
    buf.writeln('            flutter create --platforms=android --org $org --project-name $projName .');
    buf.writeln('          fi');
    buf.writeln('          rm -rf test');
    buf.writeln('');
    if (config.autoIncrementVersion) {
      buf.writeln('      - name: Auto-Increment App Version');
      buf.writeln('        run: |');
      buf.writeln("          python3 - << 'PYEOF'");
      buf.writeln('          import os, re');
      buf.writeln('          run_num = os.environ.get("GITHUB_RUN_NUMBER", "1")');
      buf.writeln('          if os.path.exists("pubspec.yaml"):');
      buf.writeln('              p = open("pubspec.yaml", encoding="utf-8").read()');
      buf.writeln(r'              m = re.search(r"^version:\s*(\d+\.\d+)\.", p, flags=re.M)');
      buf.writeln('              major_minor = m.group(1) if m else "1.0"');
      buf.writeln('              new_ver = f"{major_minor}.{run_num}+{run_num}"');
      buf.writeln(r'              if re.search(r"^version:\s*.*$", p, flags=re.M):');
      buf.writeln(r'                  p = re.sub(r"^version:\s*.*$", f"version: {new_ver}", p, count=1, flags=re.M)');
      buf.writeln('              else:');
      buf.writeln(r'                  p = p + f"\nversion: {new_ver}\n"');
      buf.writeln('              open("pubspec.yaml", "w", encoding="utf-8").write(p)');
      buf.writeln('              print("Auto-version set to:", new_ver)');
      buf.writeln('          PYEOF');
      buf.writeln('');
    }
    buf.writeln('      - name: Apply App Name, Permissions, Package ID, Splash, Signing and SDK 36');
    buf.writeln('        env:');
    buf.writeln(r'          KEYSTORE_BASE64: ${{ secrets.KEYSTORE_BASE64 }}');
    buf.writeln(r'          KEY_ALIAS: ${{ secrets.KEY_ALIAS }}');
    buf.writeln(r'          KEY_PASSWORD: ${{ secrets.KEY_PASSWORD }}');
    buf.writeln(r'          STORE_PASSWORD: ${{ secrets.STORE_PASSWORD }}');
    buf.writeln('        run: |');
    buf.writeln("          python3 - << 'PYEOF'");
    buf.writeln('          import os, re, base64');
    buf.writeln('          mpath = "android/app/src/main/AndroidManifest.xml"');
    buf.writeln('          if os.path.exists(mpath):');
    buf.writeln('              txt = open(mpath, encoding="utf-8").read()');
    buf.writeln('              for perm in [$permsPy]:');
    buf.writeln('                  tag = f\'<uses-permission android:name="android.permission.{perm}"/>\'');
    buf.writeln('                  if f"android.permission.{perm}" not in txt:');
    buf.writeln(r'                      txt = txt.replace("<application", f"    {tag}\n    <application", 1)');
    if (safeLabel.isNotEmpty) {
      buf.writeln('              txt = re.sub(r\'android:label="[^"]*"\', \'android:label="$safeLabel"\', txt, count=1)');
    }
    if (safeAdmob.isNotEmpty) {
      buf.writeln('              admob_meta = \'<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="$safeAdmob"/>\'');
      buf.writeln('              if "com.google.android.gms.ads.APPLICATION_ID" not in txt:');
      buf.writeln(r'                  txt = txt.replace("</application>", f"        {admob_meta}\n    </application>", 1)');
    }
    buf.writeln('              open(mpath, "w", encoding="utf-8").write(txt)');
    buf.writeln('          splash_xml = \'<?xml version="1.0" encoding="utf-8"?><layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item><color android:color="$splashHex"/></item>${config.showIconOnSplash ? '<item><bitmap android:gravity="center" android:src="@mipmap/ic_launcher"/></item>' : ''}</layer-list>\'');
    buf.writeln('          for sp in ["android/app/src/main/res/drawable/launch_background.xml", "android/app/src/main/res/drawable-v21/launch_background.xml"]:');
    buf.writeln('              if os.path.exists(os.path.dirname(sp)):');
    buf.writeln('                  open(sp, "w", encoding="utf-8").write(splash_xml)');
    buf.writeln('          for gp in ["android/app/build.gradle.kts", "android/app/build.gradle"]:');
    buf.writeln('              if os.path.exists(gp):');
    buf.writeln('                  g = open(gp, encoding="utf-8").read()');
    buf.writeln('                  g = re.sub(r"compileSdk\\s*=\\s*flutter\\.compileSdkVersion", "compileSdk = 36", g)');
    buf.writeln('                  g = re.sub(r"compileSdk\\s+flutter\\.compileSdkVersion", "compileSdk 36", g)');
    buf.writeln('                  g = re.sub(r"targetSdk\\s*=\\s*flutter\\.targetSdkVersion", "targetSdk = 36", g)');
    buf.writeln('                  g = re.sub(r"targetSdk\\s+flutter\\.targetSdkVersion", "targetSdk 36", g)');
    if (safePkg.isNotEmpty) {
      buf.writeln('                  g = re.sub(r\'applicationId\\s*=\\s*"[^"]*"\', \'applicationId = "$safePkg"\', g)');
      buf.writeln('                  g = re.sub(r\'applicationId\\s+"[^"]*"\', \'applicationId "$safePkg"\', g)');
    }
    buf.writeln('                  open(gp, "w", encoding="utf-8").write(g)');
    buf.writeln('          ks_b64 = os.environ.get("KEYSTORE_BASE64", "").strip()');
    buf.writeln('          if ks_b64:');
    buf.writeln('              open("android/app/upload-keystore.jks", "wb").write(base64.b64decode(ks_b64))');
    buf.writeln('              sp_pw = os.environ.get("STORE_PASSWORD", "")');
    buf.writeln('              kp_pw = os.environ.get("KEY_PASSWORD", "")');
    buf.writeln('              ka = os.environ.get("KEY_ALIAS", "")');
    buf.writeln(r'              open("android/key.properties", "w", encoding="utf-8").write(f"storePassword={sp_pw}\nkeyPassword={kp_pw}\nkeyAlias={ka}\nstoreFile=upload-keystore.jks\n")');
    buf.writeln('          if os.path.exists("android/build.gradle.kts"):');
    buf.writeln('              rk = open("android/build.gradle.kts", encoding="utf-8").read()');
    buf.writeln('              if "LibraryExtension" not in rk:');
    buf.writeln(r'                  open("android/build.gradle.kts", "a", encoding="utf-8").write("\nsubprojects { plugins.withId(\"com.android.library\") { extensions.configure<com.android.build.gradle.LibraryExtension> { compileSdk = 36 } } }\n")');
    buf.writeln('          PYEOF');
    buf.writeln('');
    if (hasCustomIcon) {
      buf.writeln('      - name: Apply Custom App Icon');
      buf.writeln('        run: |');
      buf.writeln('          if [ -d "android_res" ]; then');
      buf.writeln('            cp -rf android_res/* android/app/src/main/res/');
      buf.writeln('          fi');
      buf.writeln('');
    }
    buf.writeln('      - name: Install dependencies');
    buf.writeln('        run: flutter pub get');
    buf.writeln('');
    if (buildSplitAbi) {
      buf.writeln('      - name: Build Lightweight Split-ABI APK');
      buf.writeln('        run: flutter build apk --release --split-per-abi');
      buf.writeln('');
      buf.writeln('      - name: Upload ARM64 Lightweight APK Artifact');
      buf.writeln('        uses: actions/upload-artifact@v4');
      buf.writeln('        with:');
      buf.writeln('          name: app-arm64-apk');
      buf.writeln('          path: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk');
      buf.writeln('          retention-days: 14');
      buf.writeln('');
    }
    if (buildApk) {
      buf.writeln('      - name: Build Release APK');
      buf.writeln('        run: flutter build apk --release');
      buf.writeln('');
      buf.writeln('      - name: Upload APK Artifact');
      buf.writeln('        uses: actions/upload-artifact@v4');
      buf.writeln('        with:');
      buf.writeln('          name: app-release-apk');
      buf.writeln('          path: build/app/outputs/flutter-apk/app-release.apk');
      buf.writeln('          retention-days: 14');
      buf.writeln('');
    }
    if (buildAab) {
      buf.writeln('      - name: Build Release AAB (Google Play)');
      buf.writeln('        run: flutter build appbundle --release');
      buf.writeln('');
      buf.writeln('      - name: Upload AAB Artifact');
      buf.writeln('        continue-on-error: true');
      buf.writeln('        uses: actions/upload-artifact@v4');
      buf.writeln('        with:');
      buf.writeln('          name: app-release-aab');
      buf.writeln('          path: build/app/outputs/bundle/release/app-release.aab');
      buf.writeln('');
    }
    if (config.publishDirectRelease && (buildApk || buildAab)) {
      buf.writeln('      - name: Publish Direct Download Release');
      buf.writeln('        uses: softprops/action-gh-release@v2');
      buf.writeln('        with:');
      buf.writeln('          tag_name: v${config.versionName}-b\${{ github.run_number }}');
      buf.writeln('          name: Release v${config.versionName} (Build \${{ github.run_number }})');
      if (buildApk && buildAab) {
        buf.writeln('          files: |');
        buf.writeln('            build/app/outputs/flutter-apk/app-release.apk');
        buf.writeln('            build/app/outputs/bundle/release/app-release.aab');
      } else if (buildApk) {
        buf.writeln('          files: build/app/outputs/flutter-apk/app-release.apk');
      } else {
        buf.writeln('          files: build/app/outputs/bundle/release/app-release.aab');
      }
      buf.writeln('');
    }
    return buf.toString();
  }

  static String _generateNativeKotlinWorkflowYaml({
    required PreBuildConfig config,
  }) {
    final buildApk = config.outputFormat == BuildOutputFormat.apkOnly ||
        config.outputFormat == BuildOutputFormat.both;
    final buildAab = config.outputFormat == BuildOutputFormat.aabOnly ||
        config.outputFormat == BuildOutputFormat.both;

    final buf = StringBuffer();
    buf.writeln('name: AppForge Pro Native Kotlin Build');
    buf.writeln('');
    buf.writeln('on:');
    buf.writeln('  push:');
    buf.writeln('    branches: [ main, master ]');
    buf.writeln('  workflow_dispatch:');
    buf.writeln('');
    buf.writeln('jobs:');
    buf.writeln('  build:');
    buf.writeln('    runs-on: ubuntu-latest');
    buf.writeln('    permissions:');
    buf.writeln('      contents: write');
    buf.writeln('    steps:');
    buf.writeln('      - name: Checkout code');
    buf.writeln('        uses: actions/checkout@v4');
    buf.writeln('');
    buf.writeln('      - name: Setup Java 17');
    buf.writeln('        uses: actions/setup-java@v5');
    buf.writeln('        with:');
    buf.writeln("          distribution: 'temurin'");
    buf.writeln("          java-version: '17'");
    buf.writeln('');
    buf.writeln('      - name: Setup Gradle 8.9');
    buf.writeln('        uses: gradle/actions/setup-gradle@v4');
    buf.writeln('        with:');
    buf.writeln("          gradle-version: '8.9'");
    buf.writeln('');
    if (buildApk) {
      buf.writeln('      - name: Build Native Release APK');
      buf.writeln('        run: gradle assembleRelease --no-daemon');
      buf.writeln('');
      buf.writeln('      - name: Upload Native APK');
      buf.writeln('        continue-on-error: true');
      buf.writeln('        uses: actions/upload-artifact@v4');
      buf.writeln('        with:');
      buf.writeln('          name: app-release-apk');
      buf.writeln('          path: app/build/outputs/apk/release/*.apk');
      buf.writeln('');
    }
    if (buildAab) {
      buf.writeln('      - name: Build Native Release AAB');
      buf.writeln('        run: gradle bundleRelease --no-daemon');
      buf.writeln('');
      buf.writeln('      - name: Upload Native AAB');
      buf.writeln('        continue-on-error: true');
      buf.writeln('        uses: actions/upload-artifact@v4');
      buf.writeln('        with:');
      buf.writeln('          name: app-release-aab');
      buf.writeln('          path: app/build/outputs/bundle/release/*.aab');
      buf.writeln('');
    }
    if (config.publishDirectRelease && buildApk) {
      buf.writeln('      - name: Publish Direct Download Release');
      buf.writeln('        uses: softprops/action-gh-release@v2');
      buf.writeln('        with:');
      buf.writeln('          tag_name: v${config.versionName}-b\${{ github.run_number }}');
      buf.writeln('          name: Release v${config.versionName} (Build \${{ github.run_number }})');
      buf.writeln('          files: app/build/outputs/apk/release/*.apk');
      buf.writeln('');
    }
    return buf.toString();
  }
}
