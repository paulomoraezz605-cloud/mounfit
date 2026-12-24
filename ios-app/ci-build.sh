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
echo "== Partes nativas (assinatura pela Apple, StoreKit 2) =="
cp native/AppleIAPPlugin.swift native/MainViewController.swift ios/App/App/
gem list -i xcodeproj >/dev/null 2>&1 || sudo gem install xcodeproj --no-document
ruby native/add_native.rb
# A tela principal do Capacitor pode vir de um storyboard ou de codigo Swift, conforme a versao.
for f in $(grep -rl 'customClass="CAPBridgeViewController"' ios/App/App --include=*.storyboard 2>/dev/null); do
  sed -i '' 's/customClass="CAPBridgeViewController" customModule="Capacitor"/customClass="MainViewController" customModule="App" customModuleProvider="target"/' "$f"; echo "ajustado: $f"
done
for f in $(grep -rl "CAPBridgeViewController" ios/App/App --include=*.swift 2>/dev/null | grep -v MainViewController.swift); do
  sed -i '' 's/CAPBridgeViewController()/MainViewController()/g; s/: CAPBridgeViewController {/: MainViewController {/g' "$f"; echo "ajustado: $f"
done
if ! grep -rq "MainViewController" ios/App/App --include=*.storyboard --include=*.swift --exclude=MainViewController.swift; then
  echo "ERRO: nao achei onde trocar a tela principal."; exit 1
fi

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
if [ -z "${ASC_KEY_P8:-}" ]; then
  echo "== Modo teste: roteiro automatico so no simulador (nao vai para a loja) =="
  cat >> www/index.html <<'JS'
<script>
(function(){const at=(t,f)=>setTimeout(()=>{try{f()}catch(e){console.log('TESTE',e)}},t*1000);
at(12,()=>initApp());
at(24,()=>{const v={'ob-name':'Ana','ob-age':'40','ob-weight':'85','ob-height':'165'};for(const k in v)document.getElementById(k).value=v[k];document.getElementById('ob-gender').value='F';obValidateProfile();});
at(36,()=>obNext(4));
at(48,()=>obFinish());
at(60,()=>showPaywall(null,false,{ends_at:'2020-01-01'}));
})();
</script>
JS
fi
npx cap sync ios

if [ -n "${ASC_KEY_P8:-}" ]; then
  echo "== Gerar e enviar para o App Store Connect (TestFlight) =="
  mkdir -p ~/private_keys build/sign
  KEYF=~/private_keys/AuthKey_${ASC_KEY_ID}.p8
  printf '%s\n' "$ASC_KEY_P8" > "$KEYF"
  AUTH=(-authenticationKeyPath "$KEYF" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  PROFILE_NAME="MounFit CI AppStore"

  echo "-- certificado e perfil de distribuicao (API da Apple)"
  python3 -m pip install --quiet --break-system-packages pyjwt cryptography 2>/dev/null || python3 -m pip install --quiet pyjwt cryptography
  ASC_KEY_PATH="$KEYF" PROFILE_NAME="$PROFILE_NAME" SIGN_DIR=build/sign python3 native/asc_sign.txt
  UUID=$(cat build/sign/profile_uuid.txt)

  echo "-- chaveiro temporario"
  KC="$PWD/build/sign/ci.keychain-db"; KCP="mf$RANDOM$RANDOM"
  security create-keychain -p "$KCP" "$KC"
  security set-keychain-settings -lut 3600 "$KC"
  security unlock-keychain -p "$KCP" "$KC"
  security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
  curl -fsSL -o build/sign/wwdr.cer https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer || true
  [ -s build/sign/wwdr.cer ] && security import build/sign/wwdr.cer -k "$KC" -T /usr/bin/codesign || true
  openssl x509 -inform DER -in build/sign/dist.cer -out build/sign/dist.pem
  openssl pkcs12 -export -inkey build/sign/dist.key -in build/sign/dist.pem -out build/sign/dist.p12 -passout pass:"$KCP" -name "MounFit CI"
  security import build/sign/dist.p12 -k "$KC" -P "$KCP" -T /usr/bin/codesign -T /usr/bin/security
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCP" "$KC" >/dev/null
  security find-identity -v -p codesigning "$KC"
  for d in ~/Library/MobileDevice/Provisioning\ Profiles ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles; do
    mkdir -p "$d"; cp build/sign/profile.mobileprovision "$d/$UUID.mobileprovision"
  done
  SIGN_PROFILE="$PROFILE_NAME" TEAM_ID="$TEAM_ID" ruby native/add_native.rb

  xcodebuild -project ios/App/App.xcodeproj -scheme App -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/App.xcarchive \
    OTHER_CODE_SIGN_FLAGS="--keychain $KC" archive | tail -40
  cat > build/ExportOptions.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>Apple Distribution</string>
<key>provisioningProfiles</key><dict><key>br.com.mounfit.app</key><string>$PROFILE_NAME</string></dict>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PL
  xcodebuild -exportArchive -archivePath build/App.xcarchive -exportOptionsPlist build/ExportOptions.plist \
    -exportPath build/export "${AUTH[@]}" | tail -40
  rm -f "$KEYF" build/sign/dist.key build/sign/dist.p12
  security delete-keychain "$KC" || true
  mkdir -p shots && echo "enviado build ${BUILD_NUMBER:-?}" > shots/upload.txt
  codesign -d --entitlements :- build/App.xcarchive/Products/Applications/App.app > shots/entitlements.txt 2>&1 || true
  echo "OK ENVIADO"
  exit 0
fi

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
n=0
for nome in 01-login 02-boas-vindas 03-metas 04-mounjaro 05-inicio 06-sem-assinatura; do
  sleep $([ $n -eq 0 ] && echo 8 || echo 12); n=$((n+1))
  xcrun simctl io "$UDID" screenshot "shots/$nome.png"
done
xcrun simctl list devices | grep "$UDID" > shots/aparelho.txt
xcodebuild -version > shots/xcode.txt
echo "OK"
