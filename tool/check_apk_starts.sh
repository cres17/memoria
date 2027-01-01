#!/usr/bin/env bash
# 켜 둔 기기에 APK를 설치해 첫 화면이 나오는지 확인한다.
#   bash tool/check_apk_starts.sh <apk>
#
# 릴리스 빌드는 R8이 코드를 줄이므로, 디버그 빌드의 테스트가 모두 통과해도 켜자마자 꺼질 수 있다.
set -euo pipefail

apk="$1"
package=com.memoria.photofilter

# 지금 화면에 보이는 글자.
labels() {
  adb shell uiautomator dump /sdcard/window.xml > /dev/null 2>&1 || return 0
  adb exec-out cat /sdcard/window.xml |
    grep -oE '(text|content-desc)="[^"]+"' || true
}

adb install -r "$apk"
adb logcat -c
adb shell am start -W -n "$package/.MainActivity"

for _ in $(seq 1 30); do
  sleep 2
  if ! adb shell pidof "$package" > /dev/null; then
    echo "::error::the app stopped right after launch"
    adb logcat -d -s AndroidRuntime:E flutter:E DEBUG:F libc:F | tail -60
    exit 1
  fi
  screen="$(labels)"
  if [[ "$screen" == *'톤 가져오기'* ]]; then
    echo "The home screen is up."
    exit 0
  fi
done

echo "::error::the home screen did not appear"
echo "On the screen:"
echo "$screen"
adb logcat -d -s AndroidRuntime:E flutter:E | tail -60
exit 1
