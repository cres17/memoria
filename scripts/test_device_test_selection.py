"""Keep unattended CI separate from opt-in device evidence procedures."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class DeviceTestSelectionTest(unittest.TestCase):
    def test_ci_list_retains_feature_gate_and_excludes_manual_procedures(self):
        root = Path(__file__).resolve().parents[1]
        selected = subprocess.check_output(
            ["bash", "scripts/run_device_tests.sh", "--list"],
            cwd=root,
            text=True,
        ).splitlines()
        self.assertIn("integration_test/editor_features_device_test.dart", selected)
        self.assertEqual(len(selected), len(set(selected)))
        for target in selected:
            self.assertTrue((root / target).is_file(), target)
            source = (root / target).read_text()
            self.assertNotIn("requires a physical iOS device", source, target)
        manual = {
            "create_filter_blackbox_device_test",
            "direct_mvp_device_performance_test",
            "editor_4k_export_device_test",
            "ios_portrait_memory_device_test",
            "ios_share_completion_device_test",
            "photo_permission_matrix_device_test",
            "ios_gpu_ops_test",
        }
        self.assertTrue(manual.isdisjoint(Path(p).stem for p in selected))


class StuckDeviceTest(unittest.TestCase):
    """flutter와 기기 명령을 흉내 내, 멈춘 때만 기기를 다시 켜고 한 번 더 도는지 본다."""

    def run_with(self, flutter: str) -> tuple[int, str, str]:
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            for command, body in {"flutter": flutter, "adb": "exit 0"}.items():
                script = folder / command
                script.write_text(f'#!/bin/bash\necho "{command} $*" >> "$CALLS"\n{body}\n')
                script.chmod(0o755)
            calls, log = folder / "calls", folder / "log"
            done = subprocess.run(
                ["bash", "scripts/run_device_tests.sh", "emulator-5554", str(log)],
                cwd=root,
                env={**os.environ, "PATH": f"{folder}:{os.environ['PATH']}",
                     "CALLS": str(calls), "DEVICE_TEST_LIMIT_SECONDS": "2"},
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60,
            )
            return done.returncode, calls.read_text(), log.read_text()

    def test_restarts_the_device_once_when_a_test_never_ends(self):
        code, calls, log = self.run_with(
            'if [ "$(grep -c "^flutter" "$CALLS")" -eq 1 ]; then sleep 60 & wait; fi\n'
            'echo "DEVICE_PERF $2=1"')
        self.assertEqual(code, 0)
        self.assertEqual(calls.count(" reboot"), 1)
        self.assertEqual(calls.count("flutter test"), log.count("DEVICE_PERF") + 1)

    def test_reports_a_failure_without_running_it_again(self):
        code, calls, log = self.run_with(
            'echo "ran $2"; [[ "$2" != *whitebox* ]]')
        self.assertEqual(code, 1)
        self.assertNotIn("adb", calls)
        self.assertEqual(calls.count("flutter test"), log.count("ran "))


if __name__ == "__main__":
    unittest.main()
