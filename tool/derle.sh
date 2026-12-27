#!/bin/bash
# openTO66: Mac'te imzasız IPA üretir ve Masaüstü'ne koyar.
# Bütün çalışma dosyaları ~/openTO66-derleme klasöründedir; yönetici parolası istemez.
# İndirilenler'de "openTO66-arac-gorselleri" (zip veya klasör) varsa araç
# görsellerini yalnızca bu Mac'teki kopyaya ekler; hiçbir yere yüklemez.
set -euo pipefail

FLUTTER_VERSION="3.47.4"
REPO="${OPENTO66_REPO:-https://github.com/mehmet13571357/opento66.git}"
BRANCH="${OPENTO66_BRANCH:-main}"
WORK="$HOME/openTO66-derleme"
OUT="$HOME/Desktop/openTO66-imzasiz.ipa"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
stop() { printf '\nDURDU: %s\n' "$1" >&2; exit 1; }
step() { printf '\n== %s\n' "$1"; }

step "1/6 Xcode denetleniyor"
[ "$(uname -s)" = "Darwin" ] || stop "Bu betik yalnızca Mac'te çalışır."
if ! xcodebuild -version 2>/dev/null; then
  # Seçili araç yolu Xcode değilse bu oturum için Xcode'u kullan.
  [ -d /Applications/Xcode.app ] || stop "Xcode, Uygulamalar klasöründe değil. Xcode.app dosyasını Uygulamalar'a taşıyın."
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  xcodebuild -version || stop "Xcode hazır değil. Xcode'u bir kez açıp lisansı kabul edin."
fi
xcodebuild -checkFirstLaunchStatus 2>/dev/null ||
  stop "Xcode'u bir kez açın, lisansı kabul edip ek bileşenlerin kurulmasını bekleyin."
for sdk in iphoneos watchos; do
  xcrun --sdk "$sdk" --show-sdk-path >/dev/null 2>&1 ||
    stop "$sdk eksik. Xcode > Settings > Components bölümünden iOS ve watchOS'u indirin."
done
free_gb=$(df -g "$HOME" | awk 'NR==2 {print $4}')
[ "$free_gb" -ge 12 ] || stop "Diskte $free_gb GB boş yer var; en az 12 GB gerekir."

mkdir -p "$WORK"
cd "$WORK"

step "2/6 Flutter"
if [ ! -x flutter/bin/flutter ]; then
  rm -rf flutter.yeni
  git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git flutter.yeni
  mv flutter.yeni flutter
fi
export PATH="$WORK/flutter/bin:$PATH"

step "3/6 CocoaPods"
if [ -n "${OPENTO66_KENDI_POD:-}" ] || ! pod --version >/dev/null 2>&1; then
  export GEM_HOME="$WORK/gems" GEM_PATH="$WORK/gems"
  export PATH="$GEM_HOME/bin:$PATH"
  if ! "$GEM_HOME/bin/pod" --version >/dev/null 2>&1; then
    # macOS'in kendi Ruby'si 2.6'dır; onunla çalışan son sürümler sabitlenir.
    for g in ffi:1.15.5 minitest:5.15.0 concurrent-ruby:1.3.4 zeitwerk:2.6.18 \
      activesupport:6.1.7.10 public_suffix:4.0.7 ethon:0.16.0 typhoeus:1.4.1 \
      cocoapods:1.16.2; do
      echo "  ${g%%:*}"
      /usr/bin/gem install "${g%%:*}" -v "${g##*:}" --no-document --quiet >>"$WORK/gems.log" 2>&1 ||
        { tail -20 "$WORK/gems.log"; stop "CocoaPods kurulamadı (${g%%:*}). Bu ekranın görüntüsünü gönderin."; }
    done
  fi
fi
echo "CocoaPods $(pod --version)"

step "4/6 Uygulama kodu"
[ -d uygulama/.git ] || git clone --quiet --depth 1 --branch "$BRANCH" "$REPO" uygulama
cd uygulama
git fetch --quiet --depth 1 "$REPO" "$BRANCH"
git reset --quiet --hard FETCH_HEAD
git clean -fdq

add_images() {
  local dl="$HOME/Downloads" src="" mark n c
  ls "$dl" >/dev/null 2>&1 || stop "Terminal'in İndirilenler klasörüne erişmesine izin verin."
  mark=$(find "$dl" -maxdepth 3 -name PROMPT.md -path '*openTO66-arac-gorselleri*' 2>/dev/null | head -1)
  if [ -z "$mark" ]; then
    local zip
    zip=$(find "$dl" -maxdepth 1 -name 'openTO66-arac-gorselleri*.zip' 2>/dev/null | head -1)
    if [ -z "$zip" ]; then
      echo "Araç görselleri İndirilenler'de yok; geçici çizimlerle derleniyor."
      return 0
    fi
    rm -rf "$WORK/gorseller"
    mkdir -p "$WORK/gorseller"
    unzip -oq "$zip" -d "$WORK/gorseller"
    mark=$(find "$WORK/gorseller" -maxdepth 2 -name PROMPT.md | head -1)
  fi
  src=$(dirname "$mark")
  n=$(find "$src/assets/car360" -name '*.webp' | wc -l | tr -d ' ')
  [ "$n" = 1043 ] || stop "Görsel paketi eksik: 1043 yerine $n kare var. Zip'i yeniden indirin."

  cp -R "$src/assets/." assets/
  cp -R "$src/ios/." ios/
  cp "$src/lib/src/widgets/car_stage.dart" lib/src/widgets/car_stage.dart

  local list=""
  for c in gri siyah beyaz lacivert kirmizi yesil bej; do list="$list    - assets/car360/suv/$c/\n"; done
  for c in gri siyah beyaz lacivert mavi yesil adacayi; do list="$list    - assets/car360/sedan/$c/\n"; done
  LIST="$list" perl -0pi -e 'my $l=$ENV{LIST}; $l =~ s/\\n/\n/g; s/(    - assets\/cars\/\n)/$1$l/' pubspec.yaml
  perl -0pi -e 's/CarStage\(model: model, color: color\)/CarStage(model: model, color: color, interactive: false)/' lib/src/ui/splash_screen.dart
  perl -0pi -e 's/CarStage\(model: model, color: spec, height: 190\)/CarStage(model: model, color: spec, height: 190, bleed: 0, interactive: false)/' lib/src/ui/vehicles_screen.dart
  perl -0pi -e 's/(CarStage\(\n\s+model: model,\n\s+color: color,\n)(\s+)(pose: ref\.watch\(carPoseProvider\),\n)/$1$2intro: true,\n$2$3/' lib/src/ui/vehicle_detail_screen.dart

  [ "$(grep -c 'assets/car360/' pubspec.yaml)" = 14 ] &&
    grep -q 'interactive: false' lib/src/ui/splash_screen.dart &&
    grep -q 'bleed: 0, interactive: false' lib/src/ui/vehicles_screen.dart &&
    grep -q 'intro: true' lib/src/ui/vehicle_detail_screen.dart ||
    stop "Araç görselleri koda eklenemedi. Bu ekranın görüntüsünü gönderin."
  echo "Araç görselleri eklendi ($n kare)."
}
add_images

step "5/6 Derleniyor (uzun sürer; Mac'i prize takın, kapağını kapatmayın)"
flutter pub get
caffeinate -i flutter build ios --release --no-codesign

step "6/6 IPA paketleniyor"
APP="build/ios/iphoneos/Runner.app"
[ -d "$APP" ] || stop "Derleme bitti ama Runner.app bulunamadı."
PKG="$(mktemp -d)"
mkdir "$PKG/Payload"
cp -R "$APP" "$PKG/Payload/"
(cd "$PKG" && zip -qry paket.ipa Payload)
mkdir -p "$(dirname "$OUT")"
mv -f "$PKG/paket.ipa" "$OUT"

printf '\nTAMAM: %s (%s)\n' "$OUT" "$(du -h "$OUT" | cut -f1 | tr -d ' ')"
