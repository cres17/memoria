#!/usr/bin/env python3
"""명령을 실행하다가 정한 시간(초)을 넘기면 딸린 프로세스까지 끝낸다. 이때 종료 코드는 124다.

macOS에는 timeout 명령이 없고, 부모만 끝내면 자식이 출력을 붙잡고 있어 뒤에 이은 명령이 멈춘다.
"""
import os
import signal
import subprocess
import sys


def main() -> int:
    process = subprocess.Popen(sys.argv[2:], start_new_session=True)
    try:
        return process.wait(float(sys.argv[1]))
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        return 124


if __name__ == "__main__":
    sys.exit(main())
