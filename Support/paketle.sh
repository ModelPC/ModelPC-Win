#!/bin/zsh
# ModelPC Win'i derler, sürümünü yükseltir ve Dagitim/ klasörüne .dmg olarak paketler.
#
# Kullanım:  Support/paketle.sh [yama|ara|ana] [--kur]
#   yama (varsayılan)  1.2.3 → 1.2.4   (1.0 → 1.0.1)
#   ara                1.2.3 → 1.3
#   ana                1.2.3 → 2.0
#   --kur              Paketi ayrıca /Applications'a kurar ve uygulamayı yeniden açar.
# Derleme numarası (CFBundleVersion) her paketlemede 1 artar.
set -euo pipefail

ROOT="${0:A:h:h}"
PROJECT="$ROOT/ModelPC Win.xcodeproj"
PBX="$PROJECT/project.pbxproj"
OUTDIR="$ROOT/Dagitim"
BUILD="${TMPDIR:-/tmp}/modelpc-win-derleme"
BUNDLE_ID="com.modelpc.win"

kind="yama"; install=0
for arg in "$@"; do
  case "$arg" in
    yama|ara|ana) kind="$arg" ;;
    --kur) install=1 ;;
    *) echo "Bilinmeyen seçenek: $arg" >&2; exit 2 ;;
  esac
done

# 1) Sürümü yükselt
old_version=$(grep -m1 -oE 'MARKETING_VERSION = [0-9.]+;' "$PBX" | grep -oE '[0-9.]+[0-9]')
old_build=$(grep -m1 -oE 'CURRENT_PROJECT_VERSION = [0-9]+;' "$PBX" | grep -oE '[0-9]+')
parts=("${(@s:.:)old_version}")
major=${parts[1]:-1}; minor=${parts[2]:-0}; patch=${parts[3]:-0}
case "$kind" in
  ana)  new_version="$((major + 1)).0" ;;
  ara)  new_version="$major.$((minor + 1))" ;;
  yama) new_version="$major.$minor.$((patch + 1))" ;;
esac
new_build=$((old_build + 1))
cp "$PBX" "$BUILD.pbxproj.yedek" 2>/dev/null || { mkdir -p "${BUILD:h}"; cp "$PBX" "$BUILD.pbxproj.yedek"; }
sed -i '' -E "s/MARKETING_VERSION = [0-9.]+;/MARKETING_VERSION = $new_version;/g; s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $new_build;/g" "$PBX"
echo "Sürüm: $old_version ($old_build) → $new_version ($new_build)"

# Derleme başarısız olursa sürüm değişikliğini geri al.
restore() { cp "$BUILD.pbxproj.yedek" "$PBX"; echo "Derleme başarısız; sürüm $old_version ($old_build) olarak geri alındı." >&2; }
trap 'restore' ERR

# 2) Apple Silicon + Intel için Release derlemesi
log="$BUILD.log"
xcodebuild -project "$PROJECT" -scheme "ModelPC Win" -configuration Release -derivedDataPath "$BUILD" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build >"$log" 2>&1 || { grep -E "error:" "$log" | head -20 >&2; false; }
APP="$BUILD/Build/Products/Release/ModelPC Win.app"
echo "Derlendi: $(lipo -archs "$APP/Contents/MacOS/ModelPC Win")"

# 3) İmzala ve .dmg oluştur (Uygulamalar kısayoluyla sürükle-bırak kurulum)
stage=$(mktemp -d)
ditto "$APP" "$stage/ModelPC Win.app"
ln -s /Applications "$stage/Uygulamalar"
# --options runtime: Hardened Runtime'ı korur. --entitlements: izinleri yeniden ekler
# (Xcode'un hata ayıklama için eklediği get-task-allow da böylece düşer).
codesign --force --deep --options runtime --entitlements "$ROOT/Support/ModelPCWin.entitlements" \
  --sign - "$stage/ModelPC Win.app" 2>/dev/null
codesign --verify --deep --strict "$stage/ModelPC Win.app"
mkdir -p "$OUTDIR"
DMG="$OUTDIR/ModelPC-Win-$new_version.dmg"
hdiutil create -volname "ModelPC Win $new_version" -srcfolder "$stage" -fs HFS+ -format UDZO \
  -imagekey zlib-level=9 -ov "$DMG" >/dev/null
rm -rf "$stage"
hdiutil verify "$DMG" >/dev/null 2>&1
trap - ERR
echo "Paket: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
echo "SHA-256: $(shasum -a 256 "$DMG" | cut -d' ' -f1)"

# 4) İsteğe bağlı: bu Mac'e kur
if (( install )); then
  if pgrep -x "ModelPC Win" >/dev/null; then
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    for _ in {1..20}; do pgrep -x "ModelPC Win" >/dev/null || break; sleep 1; done
    if pgrep -x "ModelPC Win" >/dev/null; then
      echo "ModelPC Win kapatılamadı (açık bir pencere veya çalışan program olabilir). Paket hazır, kurulum yapılmadı." >&2
      exit 1
    fi
  fi
  mnt=$(mktemp -d)
  hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$DMG" >/dev/null
  rm -rf "/Applications/ModelPC Win.app"
  ditto "$mnt/ModelPC Win.app" "/Applications/ModelPC Win.app"
  hdiutil detach "$mnt" >/dev/null; rmdir "$mnt"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" 2>/dev/null || true
  open "/Applications/ModelPC Win.app"
  echo "Kuruldu ve açıldı: /Applications/ModelPC Win.app ($new_version)"
fi
