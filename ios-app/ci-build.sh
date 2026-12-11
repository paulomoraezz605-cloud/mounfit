#!/bin/bash
# Monta e compila o MounFit para iPhone num Mac (GitHub Actions).
# Os arquivos do app vem da pasta principal do repositorio (o mesmo app do site).
set -euo pipefail
cd "$(dirname "$0")"

echo "== Xcode =="
XC=$(ls -d /Applications/Xcode_*.app 2>/dev/null | sort -V | tail -1 || true)
if [ -n "$XC" ]; then sudo xcode-select -s "$XC"; fi
xcodebuild -version

echo "== Dependencias =="
npm install --no-audit --no-fund

echo "== Arquivos do app =="
rm -rf www ios
mkdir www
cp ../index.html ../supabase.js ../icon-192.png ../icon-512.png ../apple-touch-icon.png ../privacidade.html ../manifest.webmanifest www/

echo "== Projeto iOS =="
npx cap add ios --packagemanager SPM
npx capacitor-assets generate --ios --iconBackgroundColor '#7c3aed' --splashBackgroundColor '#7c3aed' --splashBackgroundColorDark '#7c3aed'

PL=ios/App/App/Info.plist
pb(){ /usr/libexec/PlistBuddy -c "$1" "$PL"; }
pb "Set :CFBundleDevelopmentRegion pt-BR"
pb "Add :NSCameraUsageDescription string \"O MounFit usa a câmera para fotografar o seu prato e calcular a proteína da refeição.\""
pb "Add :NSPhotoLibraryUsageDescription string \"O MounFit abre as suas fotos para você escolher a foto do prato ou a sua foto de perfil.\""
pb "Add :NSLocationWhenInUseUsageDescription string \"O MounFit usa a sua localização durante caminhadas e corridas para medir a distância e o percurso. A localização fica só no seu aparelho.\""
pb "Add :ITSAppUsesNonExemptEncryption bool false"
pb "Set :UIRequiredDeviceCapabilities:0 arm64"
pb "Delete :UISupportedInterfaceOrientations"
pb "Add :UISupportedInterfaceOrientations array"
pb "Add :UISupportedInterfaceOrientations:0 string UIInterfaceOrientationPortrait"
pb "Delete :UISupportedInterfaceOrientations~ipad" || true
# So iPhone (o app foi feito para tela de celular)
sed -i '' 's/TARGETED_DEVICE_FAMILY = "1,2";/TARGETED_DEVICE_FAMILY = 1;/g' ios/App/App.xcodeproj/project.pbxproj
VER=$(node -p "require('./package.json').version")
sed -i '' "s/MARKETING_VERSION = [^;]*;/MARKETING_VERSION = $VER;/g; s/CURRENT_PROJECT_VERSION = [^;]*;/CURRENT_PROJECT_VERSION = ${BUILD_NUMBER:-1};/g" ios/App/App.xcodeproj/project.pbxproj
npx cap sync ios

echo "== Compilar para o simulador =="
xcodebuild -project ios/App/App.xcodeproj -scheme App -configuration Release \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build | tail -30

echo "== Abrir no simulador e fotografar a tela =="
mkdir -p shots
UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
devs=[x for k,v in d.items() if 'iOS' in k for x in v]
pref=[x for x in devs if 'Pro Max' in x['name']] or [x for x in devs if 'iPhone' in x['name']]
print(pref[-1]['udid'])")
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
APP=$(find build/Build/Products -name App.app -path '*iphonesimulator*' | head -1)
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" br.com.mounfit.app
sleep 15
xcrun simctl io "$UDID" screenshot shots/01-abertura.png
xcrun simctl list devices | grep "$UDID" > shots/aparelho.txt
xcodebuild -version > shots/xcode.txt
echo "OK"
