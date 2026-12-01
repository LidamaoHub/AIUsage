#!/usr/bin/env python3
"""Development-only PTY simulation; no real CLI, installer, or App UI is launched."""
import os
import pathlib
import pty
import select
import signal
import sys
import tempfile
import time
import unittest

HELPER = pathlib.Path(sys.argv.pop(1)).resolve()


class TerminalTests(unittest.TestCase):
    def run_helper(self, body, cancel=False, pre_cancel=False):
        with tempfile.TemporaryDirectory(prefix="quota-helper-test-") as value:
            root = pathlib.Path(value)
            (root / "work").mkdir()
            script = root / "fake-cli.sh"
            script.write_text("#!/bin/sh\n" + body)
            script.chmod(0o700)
            if pre_cancel:
                (root / "cancel").touch()
            pid, fd = pty.fork()
            if pid == 0:
                os.execv(str(HELPER), [str(HELPER), str(root), str(script)])
            done = False
            try:
                start = time.monotonic()
                while time.monotonic() - start < 6:
                    if cancel and (root / "work" / "child").exists():
                        (root / "cancel").touch()
                    if select.select([fd], [], [], 0.03)[0]:
                        try:
                            os.read(fd, 8192)
                        except OSError:
                            pass
                    if os.waitpid(pid, os.WNOHANG)[0] == pid:
                        done = True
                        break
                self.assertTrue(done, "Terminal helper did not finish")
                result = int((root / "result").read_text())
                if pre_cancel:
                    self.assertFalse((root / "work" / "ran").exists())
                if cancel:
                    child = int((root / "work" / "child").read_text())
                    alive = True
                    for _ in range(40):
                        try:
                            os.kill(child, 0)
                        except ProcessLookupError:
                            alive = False
                            break
                        time.sleep(0.025)
                    self.assertFalse(alive, "Action descendant survived cancellation")
                return result
            finally:
                if not done:
                    os.kill(pid, signal.SIGTERM)
                    os.waitpid(pid, 0)
                os.close(fd)

    def test_success_in_foreground_terminal(self):
        self.assertEqual(self.run_helper("test -t 0 || exit 4\necho simulated\nexit 0\n"), 0)

    def test_cancel_cleans_up_action_group(self):
        self.assertEqual(self.run_helper("sleep 30 &\necho $! > child\nwait\n", cancel=True), 130)

    def test_cancel_before_terminal_launch_starts_nothing(self):
        self.assertEqual(self.run_helper("touch ran\n", pre_cancel=True), 130)


unittest.main()
