#!/bin/bash
# Ставит Slyx на подключённый iPhone или iPad.
# Нужны: Xcode с входом в Apple ID (бесплатно), кабель и скачанный из GitHub файл evidence-ipa.
# Программа из GitHub уже собрана: здесь она только подписывается твоим Apple ID и ставится.
main() {
set -uo pipefail
home="$HOME/Slyx-iPhone"
raw=https://raw.githubusercontent.com/Slyx-App/Slyx-iOS/main/tools/ios/mac
test=${SLYX_TEST:-}
stop() { echo; echo "✋ $1"; exit 1; }

echo "1 из 5. Проверяю Xcode"
app=$(ls -d /Applications/Xcode*.app 2>/dev/null | tail -1)
[ -n "$app" ] || stop "Xcode не найден. Открой App Store, найди Xcode и нажми «Загрузить»."
export DEVELOPER_DIR="$app/Contents/Developer"
xcodebuild -version 2>&1 | head -1
xcodebuild -checkFirstLaunchStatus 2>/dev/null || stop "Открой программу Xcode один раз, согласись с условиями, отметь iOS и дождись загрузки. Потом повтори команду."

echo "2 из 5. Ищу файл приложения в «Загрузках»"
mkdir -p "$home"
rm -rf "$home/work" && mkdir -p "$home/work/stub/Stub.xcodeproj"
ipa=${SLYX_IPA:-$(ls -t "$HOME"/Downloads/Slyx-unsigned*.ipa "$HOME"/Downloads/evidence-ipa*/Slyx-unsigned*.ipa 2>/dev/null | head -1)}
if [ -z "$ipa" ]; then
  zip=$(ls -t "$HOME"/Downloads/evidence-ipa*.zip 2>/dev/null | head -1)
  [ -n "$zip" ] || stop "В «Загрузках» нет Slyx-unsigned.ipa или evidence-ipa.zip. Скачай evidence-ipa с GitHub и повтори команду. Если Mac спросил доступ к «Загрузкам», разреши."
  ditto -x -k "$zip" "$home/work/zip" || stop "Архив скачался не целиком. Скачай ещё раз."
  ipa="$home/work/zip/Slyx-unsigned.ipa"
fi
ditto -x -k "$ipa" "$home/work/ipa" || stop "Файл приложения повреждён. Скачай ещё раз."
slyx="$home/work/ipa/Payload/Slyx.app"
[ -d "$slyx" ] || stop "Внутри файла нет Slyx.app."

echo "3 из 5. Ищу Apple ID и iPhone"
udid="" team=""
if [ -z "$test" ]; then
  team=${SLYX_TEAM:-$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c "
import plistlib,sys
found=[]
def walk(v):
    if isinstance(v,dict):
        if isinstance(v.get('teamID'),str): found.append((not v.get('isFreeProvisioningTeam',False),v['teamID']))
        v=list(v.values())
    if isinstance(v,list):
        for x in v: walk(x)
walk(plistlib.loads(sys.stdin.buffer.read()))
print(sorted(found)[0][1] if found else '')" 2>/dev/null)}
  [ -n "$team" ] || team=$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p')
  [ -n "$team" ] || stop "В Xcode не вижу твой Apple ID. Открой Xcode → меню Xcode → Settings → Apple Accounts → нажми на аккаунт и дождись строки Personal Team."
  xcrun devicectl list devices --json-output "$home/devices.json" > /dev/null 2>&1
  found=$(python3 - "$home/devices.json" <<'P'
import json,sys
for d in json.load(open(sys.argv[1]))['result']['devices']:
    h,c,p=d.get('hardwareProperties',{}),d.get('connectionProperties',{}),d.get('deviceProperties',{})
    if h.get('platform')=='iOS' and h.get('reality','physical')=='physical' and c.get('pairingState')=='paired' and c.get('tunnelState')!='unavailable':
        print(h['udid'],p.get('developerModeStatus','?'),p.get('name','iPhone').replace(' ','_'),sep='\t')
P
)
  [ -n "$found" ] || stop "Не вижу iPhone. Подключи кабелем, разблокируй, нажми «Доверять» и повтори команду."
  IFS=$'\t' read -r udid mode name <<< "$(echo "$found" | head -1)"
  [ "$mode" = disabled ] && stop "Включи на iPhone: Настройки → Конфиденциальность и безопасность → Режим разработчика. Он перезагрузится. Потом повтори команду."
  echo "   $(echo "$name" | tr '_' ' ')"
fi

echo "4 из 5. Получаю бесплатную подпись"
stub="$home/work/stub"
here=$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd)
for f in Stub.swift Stub.xcodeproj/project.pbxproj; do
  if [ -n "$test" ]; then cp "$here/$f" "$stub/$f"; else curl -fsSL "$raw/$f" -o "$stub/$f"; fi || stop "Не скачалось. Проверь интернет."
done
# У каждого Apple ID свой идентификатор и он не меняется: при переустановке данные остаются.
id="app.slyx.player.$(echo "${team:-test}" | tr 'A-Z' 'a-z')"
if [ -n "$test" ]; then
  sign=(CODE_SIGNING_ALLOWED=NO -destination generic/platform=iOS)
else
  sign=(-destination "id=$udid" -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$team")
fi
xcodebuild -project "$stub/Stub.xcodeproj" -scheme Stub -configuration Release -derivedDataPath "$home/work/build" "${sign[@]}" PRODUCT_BUNDLE_IDENTIFIER="$id" build > "$home/log.txt" 2>&1 \
  || { grep -E "error:|Error" "$home/log.txt" | sort -u | tail -8; stop "Xcode не выдал подпись. Пришли мне строки выше."; }
built="$home/work/build/Build/Products/Release-iphoneos/Stub.app"

echo "5 из 5. Подписываю и ставлю. Если Mac спросит пароль от «Связки ключей», введи пароль от Mac и нажми «Разрешать всегда»"
hash="-" extra=()
if [ -z "$test" ]; then
  (cd "$home/work" && codesign -d --extract-certificates=cert "$built" > /dev/null 2>&1)
  hash=$(openssl x509 -inform DER -in "$home/work/cert0" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
  [ -n "$hash" ] || stop "Не нашёл сертификат подписи."
  codesign -d --entitlements - --xml "$built" > "$home/work/ent.plist" 2>/dev/null
  cp "$built/embedded.mobileprovision" "$slyx/" || stop "Xcode не создал профиль подписи."
  extra=(--entitlements "$home/work/ent.plist")
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" "$slyx/Info.plist" || stop "Не смог изменить Info.plist."
for f in "$slyx"/Frameworks/*.framework "$slyx"/Frameworks/*.dylib; do
  [ -e "$f" ] || continue
  codesign -f -s "$hash" "$f" >> "$home/log.txt" 2>&1 || stop "Не подписалось: $(basename "$f")"
done
codesign -f -s "$hash" ${extra[@]+"${extra[@]}"} "$slyx" >> "$home/log.txt" 2>&1 || { tail -5 "$home/log.txt"; stop "Не подписалось приложение."; }
codesign --verify --deep --strict "$slyx" >> "$home/log.txt" 2>&1 || { tail -5 "$home/log.txt"; stop "Проверка подписи не прошла."; }
[ -n "$test" ] && { echo "✅ проверка сценария пройдена ($id)"; exit 0; }

xcrun devicectl device install app --device "$udid" "$slyx" >> "$home/log.txt" 2>&1 \
  || { grep -E "error|Error" "$home/log.txt" | sort -u | tail -8; stop "Не установилось. Пришли мне строки выше."; }
echo "✅ Slyx установлен"
xcrun devicectl device process launch --device "$udid" "$id" >> "$home/log.txt" 2>&1 \
  || echo "   Не открывается? На iPhone: Настройки → Основные → VPN и управление устройством → твой Apple ID → Доверять."
echo "Бесплатная подпись живёт 7 дней. Потом повтори эту же команду, плейлисты останутся."
}
main "$@"
