#!/bin/bash
# Deterministic cross-platform simulator/emulator gate. Physical-device/profile
# benchmarks and manual share/permission matrices have dedicated drivers;
# adding a test file must never opt those procedures into unattended CI.
# Metal parity has a separate mandatory iOS job and performance gate.
set -euo pipefail
tests=(
  integration_test/editor_features_device_test.dart
  integration_test/editor_performance_test.dart
  integration_test/editor_whitebox_device_test.dart
  integration_test/face_retouch_device_test.dart
  integration_test/ios_native_webp_test.dart
  integration_test/settings_recovery_ui_test.dart
  integration_test/tone_filter_device_test.dart
)
for target in "${tests[@]}"; do
  if [ ! -f "$target" ]; then
    echo "Missing required CI integration test: $target" >&2
    exit 1
  fi
done
if [ "${1:-}" = '--list' ]; then
  printf '%s\n' "${tests[@]}"
  exit 0
fi
device="${1:?device ID required}"
log="${2:?log path required}"
: > "$log"

# 가장 긴 파일이 7분쯤 걸린다(iOS 첫 빌드 포함).
limit() {
  python3 scripts/run_with_limit.py "$@"
}
run_test() {
  limit "${DEVICE_TEST_LIMIT_SECONDS:-900}" \
    flutter test "$1" -d "$device" --reporter expanded 2>&1 | tee -a "$log"
}
restart_device() {
  if [[ "$device" == emulator-* ]]; then
    limit 60 adb -s "$device" reboot || true
    limit 60 adb -s "$device" wait-for-disconnect || true
    limit 300 adb -s "$device" wait-for-device shell \
      'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'
  else
    xcrun simctl shutdown "$device" || true
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" -b
  fi
}

# 에뮬레이터가 화면을 그리지 못하면 테스트가 끝나지 않아 작업 제한 시간까지 기다린 적이 있다.
# 시간을 넘긴 때만 기기를 다시 켜고 한 번 더 실행한다. 테스트 실패는 다시 실행하지 않는다.
failed=0
for target in "${tests[@]}"; do
  status=0
  run_test "$target" || status=$?
  if [ "$status" -eq 124 ]; then
    echo "::warning::${target}: 끝나지 않아 기기를 다시 켜고 한 번 더 실행합니다."
    restart_device
    status=0
    run_test "$target" || status=$?
  fi
  [ "$status" -eq 0 ] || failed=1
done
exit "$failed"
