#!/usr/bin/env bash
# ==============================================================================
# PixelBoard By Sukant - Build & Patch Automation Script
# Maintainer: Sukant Codes (@sukantcodes)
# Upstream project: https://github.com/Akshayykadam/PixelBoard
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

REBUILD_PATCH=false
INPUT_APK="input/gboard.apk"
if [[ -f "input/gboard-18.6.10-merged.apk" ]]; then
    INPUT_APK="input/gboard-18.6.10-merged.apk"
fi
for arg in "$@"; do
    case "$arg" in
        -r|--rebuild|--compile|-c)
            REBUILD_PATCH=true
            ;;
        -h|--help)
            echo "Usage: ./build.sh [options] [input.apk|input.apkm]"
            echo "Options:"
            echo "  -r, --rebuild    Recompile patch bundle from pixelboard-patches/ using Gradle"
            echo "  -h, --help       Show this help message"
            echo ""
            echo "By default, ./build.sh runs 100% offline using the pre-bundled patches/PixelBoard.mpp."
            exit 0
            ;;
        *)
            if [[ -f "$arg" ]]; then
                INPUT_APK="$arg"
            fi
            ;;
    esac
done

PATCH_VERSION=$(grep -E "^version\s*=" pixelboard-patches/gradle.properties | cut -d'=' -f2 | tr -d ' ')
MPP_PATH="patches/PixelBoard.mpp"

if [[ "$REBUILD_PATCH" == true ]] || [[ ! -f "$MPP_PATH" ]]; then
    echo "=== 🎹 Compiling PixelBoard Patch Bundle from Source ==="
    cd pixelboard-patches
    ./gradlew clean :patches:buildAndroid
    cd "$SCRIPT_DIR"

    COMPILED_MPP="pixelboard-patches/patches/build/libs/patches-${PATCH_VERSION}.mpp"
    if [[ ! -f "$COMPILED_MPP" ]]; then
        COMPILED_MPP=$(ls pixelboard-patches/patches/build/libs/patches-*.mpp 2>/dev/null | grep -v 'javadoc' | grep -v 'sources' | head -n 1)
    fi
    if [[ -z "${COMPILED_MPP:-}" ]] || [[ ! -f "$COMPILED_MPP" ]]; then
        echo "❌ Error: Patch bundle failed to build at pixelboard-patches/patches/build/libs/"
        exit 1
    fi
    mkdir -p patches
    cp "$COMPILED_MPP" "$MPP_PATH"
    if [[ -n "${PATCH_VERSION:-}" ]]; then
        cp "$COMPILED_MPP" "patches/patches-${PATCH_VERSION}.mpp"
    fi
    echo "✅ Patch bundle compiled & synced to: $MPP_PATH"
else
    echo "📦 Using local patch bundle: $MPP_PATH (100% offline)"
fi

# Check for Java 21 to run patcher.jar
JAVA_BIN=""
for candidate in \
    "${JAVA_HOME:-}/bin/java" \
    "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java" \
    "/opt/homebrew/opt/openjdk@21/bin/java" \
    /opt/homebrew/Cellar/openjdk@21/*/libexec/openjdk.jdk/Contents/Home/bin/java \
    "/opt/homebrew/opt/openjdk/bin/java" \
    "$(/usr/libexec/java_home -v 21 2>/dev/null)/bin/java" \
    "$(which java 2>/dev/null)"; do
    if [[ -x "$candidate" ]]; then
        candidate_ver=$("$candidate" -version 2>&1 | awk -F '"' '/version/ {print $2}' | cut -d'.' -f1)
        if [[ "$candidate_ver" -ge 21 ]]; then
            JAVA_BIN="$candidate"
            break
        fi
    fi
done

if [[ -z "$JAVA_BIN" ]]; then
    echo "⚠️ Note: patcher.jar requires Java 21+."
    echo "   Please install Java 21 (e.g. 'brew install openjdk@21') or specify JAVA_HOME."
    exit 1
fi
echo "☕ Using Java 21+: $JAVA_BIN"

if [[ ! -f "$INPUT_APK" ]]; then
    echo "⚠️ Note: Place stock Gboard APK at $INPUT_APK to generate output APK."
    exit 0
fi

echo "=== 🔨 Applying Patches to $INPUT_APK ==="
mkdir -p output
mkdir -p tools/patcher-data

# A dedicated, local-only signing identity for PixelBoard By Sukant.
# Never commit or share this keystore or its passwords. tools/patcher-data is gitignored.
KEYSTORE_PATH="${PIXELBOARD_KEYSTORE_PATH:-tools/patcher-data/pixelboard-by-sukant-release.keystore}"
KEY_ALIAS="${PIXELBOARD_KEYSTORE_ALIAS:-pixelboard-by-sukant}"
SIGNER_NAME="${PIXELBOARD_SIGNER_NAME:-Sukant Codes}"
KEYTOOL_BIN="$(dirname "$JAVA_BIN")/keytool"
if [[ ! -x "$KEYTOOL_BIN" ]]; then
    KEYTOOL_BIN="$(command -v keytool || true)"
fi
if [[ -z "$KEYTOOL_BIN" || ! -x "$KEYTOOL_BIN" ]]; then
    echo "❌ keytool is required to create or inspect the release keystore."
    exit 1
fi

if [[ -z "${PIXELBOARD_STORE_PASSWORD:-}" ]]; then
    if [[ ! -t 0 ]]; then
        echo "❌ Set PIXELBOARD_STORE_PASSWORD in non-interactive builds."
        exit 1
    fi
    read -rsp "Create/enter your release keystore password: " PIXELBOARD_STORE_PASSWORD
    echo
    read -rsp "Confirm keystore password: " STORE_PASSWORD_CONFIRM
    echo
    if [[ "$PIXELBOARD_STORE_PASSWORD" != "$STORE_PASSWORD_CONFIRM" ]]; then
        echo "❌ Keystore passwords do not match."
        exit 1
    fi
fi
if [[ -z "${PIXELBOARD_KEY_PASSWORD:-}" ]]; then
    if [[ ! -t 0 ]]; then
        echo "❌ Set PIXELBOARD_KEY_PASSWORD in non-interactive builds."
        exit 1
    fi
    read -rsp "Create/enter your private-key password: " PIXELBOARD_KEY_PASSWORD
    echo
fi
export PIXELBOARD_STORE_PASSWORD PIXELBOARD_KEY_PASSWORD PIXELBOARD_KEYSTORE_ALIAS="$KEY_ALIAS"

if [[ ! -f "$KEYSTORE_PATH" ]]; then
    echo "🔑 Creating your private PixelBoard By Sukant release keystore..."
    mkdir -p "$(dirname "$KEYSTORE_PATH")"
    "$KEYTOOL_BIN" -genkeypair \
        -keystore "$KEYSTORE_PATH" \
        -storetype JKS \
        -alias "$KEY_ALIAS" \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -storepass "$PIXELBOARD_STORE_PASSWORD" \
        -keypass "$PIXELBOARD_KEY_PASSWORD" \
        -dname "CN=Sukant Codes, OU=PixelBoard By Sukant, O=Sukant Codes, L=Unknown, ST=Unknown, C=IN"
    chmod 600 "$KEYSTORE_PATH"
else
    "$KEYTOOL_BIN" -list -keystore "$KEYSTORE_PATH" -alias "$KEY_ALIAS" \
        -storepass "$PIXELBOARD_STORE_PASSWORD" >/dev/null
fi

BUILD_STAGE=$(mktemp -d "$SCRIPT_DIR/output/.pixelboard-build.XXXXXX")
trap 'rm -rf "$BUILD_STAGE"' EXIT

if [[ "$INPUT_APK" == *.apkm ]]; then
    if [[ ! -f tools/APKEditor.jar ]]; then
        echo "APKEditor is required to merge .apkm files. Place APKEditor.jar in tools/."
        exit 1
    fi
    # APKEditor extracts beside the archive, so give it a copy in our build directory.
    cp "$INPUT_APK" "$BUILD_STAGE/input.apkm"
    "$JAVA_BIN" -jar tools/APKEditor.jar m \
        -i "$BUILD_STAGE/input.apkm" \
        -o "$BUILD_STAGE/merged.apk" \
        -validate-modules
    if [[ ! -s "$BUILD_STAGE/merged.apk" ]]; then
        echo "Failed to merge $INPUT_APK."
        exit 1
    fi
    INPUT_APK="$BUILD_STAGE/merged.apk"
fi

SIGNING_CERTIFICATE_SHA256=$(
    "$KEYTOOL_BIN" -exportcert \
        -keystore "$KEYSTORE_PATH" -alias "$KEY_ALIAS" -storepass "$PIXELBOARD_STORE_PASSWORD" |
        python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())'
)
python3 - options.json "$BUILD_STAGE/options.json" "$SIGNING_CERTIFICATE_SHA256" <<'PY'
import json
import sys

source, output, digest = sys.argv[1:]
with open(source) as file:
    profiles = json.load(file)
for profile in profiles:
    patch = profile["patches"].get("Package Rename")
    if patch is not None:
        patch.setdefault("options", {})["signing_certificate_sha256"] = digest
with open(output, "w") as file:
    json.dump(profiles, file)
PY

# The upstream updater is certificate-pinned to the original PixelBoard release key.
# Keep it disabled for this fork until its update verifier is explicitly migrated to this key.
PIXELBOARD_RELEASE_CERTIFICATE_SHA256="07e18f42ec4f5f179dd25b8efab17c992a1fabf7e2deb37e4c4972e9e830e63d"
INCLUDE_UPDATER=false
if [[ "$SIGNING_CERTIFICATE_SHA256" == "$PIXELBOARD_RELEASE_CERTIFICATE_SHA256" ]]; then
    INCLUDE_UPDATER=true
else
    echo "ℹ️ Updater omitted: this custom signing certificate is not the upstream pinned release certificate."
fi

"$JAVA_BIN" "-Dpixelboard.includeUpdater=$INCLUDE_UPDATER" -jar tools/patcher.jar patch \
    --patches="$MPP_PATH" \
    --options-file="$BUILD_STAGE/options.json" \
    --striplibs=arm64-v8a \
    --signer="$SIGNER_NAME" \
    --keystore="$KEYSTORE_PATH" \
    --keystore-password="$PIXELBOARD_STORE_PASSWORD" \
    --keystore-entry-alias="$KEY_ALIAS" \
    --keystore-entry-password="$PIXELBOARD_KEY_PASSWORD" \
    --temporary-files-path="tools/patcher-data/tmp" \
    -o="$BUILD_STAGE/PixelBoard.apk" \
    -r="$BUILD_STAGE/patching-result.json" \
    "$INPUT_APK"

python3 - "$BUILD_STAGE/patching-result.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as file:
    result = json.load(file)
required = {"Advanced Voice Typing", "AI Writing Tools", "Package Rename"}
applied = {patch["name"] for patch in result["appliedPatches"]}
missing = required - applied
if missing or result["failedPatches"] or not all(step["success"] for step in result["patchingSteps"]):
    sys.exit(
        f"PixelBoard patching failed for {result['packageVersion']}. "
        f"Required patches missing: {', '.join(sorted(missing)) or 'none'}."
    )
PY

python3 tools/sanitize_apk_resources.py "$BUILD_STAGE/PixelBoard.apk" "$INPUT_APK" "$KEYSTORE_PATH"
mv "$BUILD_STAGE/PixelBoard.apk" output/PixelBoard.apk
mv "$BUILD_STAGE/patching-result.json" output/patching-result.json

if [[ -f "output/patching-result.json" ]]; then
    GBOARD_VER=$(grep -o '"packageVersion":"[^"]*"' output/patching-result.json | cut -d'"' -f4 | cut -d'-' -f1)
    GBOARD_SHORT_VER=$(echo "$GBOARD_VER" | cut -d'.' -f1-3)
    if [[ -n "$GBOARD_VER" ]]; then
        cp output/PixelBoard.apk "output/PixelBoard-${GBOARD_VER}.apk"
        echo "📦 Versioned APK saved to: output/PixelBoard-${GBOARD_VER}.apk"
    fi
    if [[ -n "$GBOARD_SHORT_VER" ]] && [[ "$GBOARD_SHORT_VER" != "$GBOARD_VER" ]]; then
        cp output/PixelBoard.apk "output/PixelBoard-${GBOARD_SHORT_VER}.apk"
        echo "📦 Short-versioned APK saved to: output/PixelBoard-${GBOARD_SHORT_VER}.apk"
    fi
fi
if [[ -n "${PATCH_VERSION:-}" ]]; then
    cp output/PixelBoard.apk "output/PixelBoard-${PATCH_VERSION}.apk"
fi

echo "🎉 Successfully built output/PixelBoard.apk!"
