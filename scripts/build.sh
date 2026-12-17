#!/usr/bin/env bash
set -euo pipefail

echo "==> Step 0: Smart-syncing root *_screen.dart & lib/screens/ (always keeping newest commit)..."
mkdir -p lib/screens
for f in *_screen.dart; do
  if [[ -f "$f" ]]; then
    if [[ ! -f "lib/screens/$f" ]]; then
      echo "Copying missing screen file: $f -> lib/screens/$f"
      cp "$f" "lib/screens/$f"
    else
      root_ts="$(git log -1 --format=%ct -- "$f" 2>/dev/null || echo 0)"
      lib_ts="$(git log -1 --format=%ct -- "lib/screens/$f" 2>/dev/null || echo 0)"
      if [[ "${root_ts:-0}" -gt "${lib_ts:-0}" ]]; then
        echo "Root $f is newer ($root_ts > $lib_ts); syncing -> lib/screens/$f"
        cp "$f" "lib/screens/$f"
      fi
    fi
  fi
done

python3 - <<'PY'
import pathlib, re

file_picker_pat = re.compile(r'await\s+FilePicker\.pickFiles\(([^)]*)\)')
double_gt_pat = re.compile(r'StreamBuilder<\s*(QuerySnapshot|DocumentSnapshot)\s*>>\s*\(')
send_sched_sig_pat = re.compile(
    r'static\s+Future<bool>\s+sendScheduledDoc\s*\([^)]*\)\s*async\s*\{'
)
fresh_data_pat = re.compile(r'final\s+d\s*=\s*fresh\.data\(\)\s*;')
doc_is_snap_pat = re.compile(r'if\s*\(\s*doc\s+is\s+DocumentSnapshot[^)]*\)')
fb_init_pat = re.compile(r'(await\s+Firebase\.initializeApp\s*\([\s\S]*?\)\s*;)')

for p in pathlib.Path('lib').rglob('*.dart'):
    text = p.read_text(encoding='utf-8')
    new_text = file_picker_pat.sub(
        r'((await FilePicker.platform.pickFiles(\1))?.files ?? <PlatformFile>[])',
        text,
    )
    new_text = double_gt_pat.sub(r'StreamBuilder<\1>(', new_text)

    if p.name == 'main.dart' and 'universalFcmBackgroundHandler' not in new_text:
        fcm_imp = "import 'package:firebase_messaging/firebase_messaging.dart';"
        set_imp = "import 'package:universal_messenger/screens/settings_screen.dart';"
        header = ''
        if fcm_imp not in new_text:
            header += f"{fcm_imp}\n"
        if set_imp not in new_text:
            header += f"{set_imp}\n"
        if header:
            new_text = header + new_text
        new_text = fb_init_pat.sub(
            r'\1\n  FirebaseMessaging.onBackgroundMessage(universalFcmBackgroundHandler);',
            new_text,
            count=1,
        )

    if p.name == 'settings_screen.dart':
        new_text = send_sched_sig_pat.sub(
            'static Future<bool> sendScheduledDoc(DocumentSnapshot doc) async {',
            new_text,
            count=1,
        )
        new_text = fresh_data_pat.sub(
            'final d = fresh.data() as Map<String, dynamic>?;',
            new_text,
        )

    if p.name == 'chat_screen.dart':
        new_text = doc_is_snap_pat.sub('if (doc is DocumentSnapshot)', new_text)
        if 'callId: callId,' in new_text and 'callerId: _currentUser.uid,' not in new_text:
            new_text = new_text.replace(
                'callId: callId,',
                'callId: callId,\n      chatId: _chatId,\n      callerId: _currentUser.uid,\n      callerName: callerName,\n      callerEmail: callerEmail,',
                1,
            )

    if new_text != text:
        p.write_text(new_text, encoding='utf-8')
        print(f"Patched {p}")
PY

echo "==> Step 1: Cleaning old android/ directory..."
rm -rf android

echo "==> Step 2: Generating fresh Android platform files..."
flutter create . \
  --platforms=android \
  --org com.universal \
  --project-name universal_messenger

echo "==> Step 3: Fetching Dart & Flutter packages..."
flutter pub get

echo "==> Step 4: Preparing permanent Release Keystore (if configured in GitHub Secrets)..."
if [[ -n "${KEYSTORE_B64:-}" ]]; then
  printf '%s' "$KEYSTORE_B64" | tr -d '\n\r ' | base64 -d > android/app/upload-keystore.jks
  echo "Decoded android/app/upload-keystore.jks successfully."
else
  echo "Note: KEYSTORE_B64 secret not configured yet. Using debug signing."
fi

echo "==> Step 5: Patching plugins and configuring native Android files..."
python3 scripts/configure_android.py

echo "==> Step 5.5: Stripping unused Agora AI/Beauty .so extensions & optimizing APK size..."
cat > android/app/proguard-rules.pro <<'EOF'
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

-keep class com.universal.** { *; }
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-keep class io.agora.** { *; }

-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*
-dontwarn io.agora.**
-dontwarn com.google.**
-dontwarn javax.naming.**
-dontwarn java.lang.invoke.**
EOF

python3 - <<'PY'
import pathlib, re

def insert_into_block(text: str, header_pat: str, snippet: str) -> str:
    m = re.search(header_pat, text)
    if not m:
        return text
    open_idx = text.find('{', m.end() - 1)
    if open_idx == -1:
        return text
    depth = 0
    for i in range(open_idx, len(text)):
        if text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
            if depth == 0:
                return text[:i] + snippet + '\n' + text[i:]
    return text

unused_agora_so = [
    "**/libagora_ai_echo_cancellation_extension.so",
    "**/libagora_ai_echo_cancellation_ll_extension.so",
    "**/libagora_ai_noise_suppression_extension.so",
    "**/libagora_ai_noise_suppression_ll_extension.so",
    "**/libagora_audio_beauty_extension.so",
    "**/libagora_clear_vision_extension.so",
    "**/libagora_content_inspect_extension.so",
    "**/libagora_face_capture_extension.so",
    "**/libagora_face_detection_extension.so",
    "**/libagora_lip_sync_extension.so",
    "**/libagora_segmentation_extension.so",
    "**/libagora_spatial_audio_extension.so",
    "**/libagora_super_resolution_extension.so",
    "**/libagora_video_av1_decoder_extension.so",
    "**/libagora_video_av1_encoder_extension.so",
    "**/libagora_video_decoder_common_extension.so",
    "**/libagora_video_encoder_common_extension.so",
    "**/libagora_video_process_extension.so",
    "**/libagora_video_quality_analyzer_extension.so",
]

kts_path = pathlib.Path('android/app/build.gradle.kts')
groovy_path = pathlib.Path('android/app/build.gradle')

if kts_path.exists():
    txt = kts_path.read_text(encoding='utf-8')
    txt = re.sub(r'\bisMinifyEnabled\s*=\s*false\b', 'isMinifyEnabled = true', txt)
    txt = re.sub(r'\bisShrinkResources\s*=\s*false\b', 'isShrinkResources = true', txt)

    if 'resourceConfigurations' not in txt:
        txt = insert_into_block(
            txt,
            r'\bdefaultConfig\s*\{',
            '        resourceConfigurations += listOf("en", "bn")',
        )
    if 'isMinifyEnabled' not in txt:
        txt = insert_into_block(
            txt,
            r'(?:\brelease|getByName\(\s*["\']release["\']\s*\))\s*\{',
            '            isMinifyEnabled = true\n'
            '            isShrinkResources = true\n'
            '            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
        )
    excludes_str = ",\n                ".join(f'"{x}"' for x in unused_agora_so)
    txt = insert_into_block(
        txt,
        r'\bandroid\s*\{',
        '    packaging {\n'
        '        jniLibs {\n'
        '            useLegacyPackaging = false\n'
        '            excludes += listOf(\n'
        f'                {excludes_str}\n'
        '            )\n'
        '        }\n'
        '    }',
    )
    kts_path.write_text(txt, encoding='utf-8')
    print("Optimized android/app/build.gradle.kts")

elif groovy_path.exists():
    txt = groovy_path.read_text(encoding='utf-8')
    txt = re.sub(r'\bminifyEnabled\s+false\b', 'minifyEnabled true', txt)
    txt = re.sub(r'\bshrinkResources\s+false\b', 'shrinkResources true', txt)

    if 'resConfigs' not in txt:
        txt = insert_into_block(
            txt,
            r'\bdefaultConfig\s*\{',
            '        resConfigs "en", "bn"',
        )
    if 'minifyEnabled' not in txt:
        txt = insert_into_block(
            txt,
            r'\brelease\s*\{',
            '            minifyEnabled true\n'
            '            shrinkResources true\n'
            '            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"',
        )
    excludes_str = ",\n                ".join(f'"{x}"' for x in unused_agora_so)
    txt = insert_into_block(
        txt,
        r'\bandroid\s*\{',
        '    packagingOptions {\n'
        '        jniLibs {\n'
        '            useLegacyPackaging = false\n'
        '            excludes += [\n'
        f'                {excludes_str}\n'
        '            ]\n'
        '        }\n'
        '    }',
    )
    groovy_path.write_text(txt, encoding='utf-8')
    print("Optimized android/app/build.gradle")
PY

echo "==> Step 6: Encoding FCM_SERVICE_ACCOUNT..."
if [[ -n "${FCM_SERVICE_ACCOUNT:-}" ]]; then
  FCM_B64="$(printf '%s' "$FCM_SERVICE_ACCOUNT" | base64 -w 0)"
else
  echo "Warning: FCM_SERVICE_ACCOUNT is empty. Passing empty FCM_SA_B64."
  FCM_B64=""
fi

RAW_VERSION="$(grep -E '^version:' pubspec.yaml | head -n 1 | sed 's/version://; s/[[:space:]]//g' | tr -d '\r')"
if [[ "$RAW_VERSION" == *"+"* ]]; then
  BUILD_NAME="${RAW_VERSION%%+*}"
  BUILD_NUMBER="${RAW_VERSION##*+}"
else
  BUILD_NAME="$RAW_VERSION"
  BUILD_NUMBER="1"
fi

echo "==> Step 7: Building optimized arm64-v8a release APK (v${BUILD_NAME}+${BUILD_NUMBER})..."
flutter build apk --release \
  --split-per-abi \
  --obfuscate \
  --split-debug-info=build/app/outputs/symbols \
  --build-name="${BUILD_NAME}" \
  --build-number="${BUILD_NUMBER}" \
  --dart-define="FCM_SA_B64=${FCM_B64}"

echo "==> Step 8: Preparing and verifying Universal-Messenger.apk..."
SRC_APK="build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
DST_APK="build/app/outputs/flutter-apk/Universal-Messenger.apk"

if [[ ! -f "$SRC_APK" ]]; then
  echo "ERROR: Expected APK not found at $SRC_APK"
  exit 1
fi

cp "$SRC_APK" "$DST_APK"

SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
APKSIGNER="$(find "$SDK_DIR/build-tools" -name apksigner 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -n "$APKSIGNER" ]]; then
  echo "==> Verifying APK signature with $APKSIGNER..."
  "$APKSIGNER" verify --verbose "$DST_APK"
else
  echo "Warning: apksigner not found in $SDK_DIR/build-tools; skipping verification."
fi

ls -lh "$DST_APK"

echo "==> Top 15 largest files inside Universal-Messenger.apk:"
python3 - <<'PY'
import zipfile
with zipfile.ZipFile("build/app/outputs/flutter-apk/Universal-Messenger.apk") as z:
    items = sorted(z.infolist(), key=lambda x: x.compress_size, reverse=True)[:15]
    for info in items:
        print(f"{info.compress_size / (1024*1024):6.2f} MB (raw {info.file_size / (1024*1024):6.2f} MB)  {info.filename}")
PY

echo "==> Build complete: $DST_APK (v${BUILD_NAME}+${BUILD_NUMBER})"
