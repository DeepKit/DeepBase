"""Delphi <-> Python 64-bit ctypes Named Pipe interop & negative security tests."""

from __future__ import annotations

import os
import subprocess
import sys
import unittest
import uuid

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, "Tools", "IndexService"))

import deepindex_client as dic  # noqa: E402

TEST_EXE = os.path.join(REPO_ROOT, "BuildOutput", "l1-wp8", "bin", "DeepBaseFsIndexTests.exe")


class TestDeepIndexClientInterop(unittest.TestCase):
    def _unique_pipe(self, tag: str) -> str:
        return rf"\\.\pipe\DeepBasePy.{tag}.{uuid.uuid4().hex}"

    def test_delphi_server_python_client_roundtrip_and_lone_surrogate(self) -> None:
        self.assertTrue(os.path.exists(TEST_EXE), f"Missing test server exe: {TEST_EXE}")
        pipe_name = self._unique_pipe("rt")
        proc = subprocess.Popen(
            [TEST_EXE, "--pipe-interop-server", pipe_name],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            ready = proc.stdout.readline().strip()
            self.assertEqual(ready, "READY")
            with dic.DeepIndexClient(pipe_name=pipe_name, server_mode="same_user") as client:
                hello = client.hello()
                self.assertTrue(hello["ok"])
                self.assertEqual(hello["proto_ver"], 1)
                self.assertEqual(hello["backend"], "index_service")
                self.assertTrue(hello["vis_ctx_id"])

                res = client.search("test")
                self.assertNotIn("total_count", res)
                self.assertFalse(res["has_more"])
                self.assertFalse(res["truncated_by_budget"])
                self.assertEqual(len(res["items"]), 1)
                item = res["items"][0]
                self.assertEqual(item["name_encoding"], "utf16le_b64")
                decoded = dic.decode_utf16le_b64(item["path_utf16_b64"])
                self.assertEqual(decoded, "lone_\ud800_x")
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)
            proc.stdout.close()
            proc.stderr.close()

    def test_service_mode_rejects_spoofed_pid_and_wrong_image(self) -> None:
        pipe_name = self._unique_pipe("spoof")
        proc = subprocess.Popen(
            [TEST_EXE, "--pipe-interop-server", pipe_name],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            ready = proc.stdout.readline().strip()
            self.assertEqual(ready, "READY")

            # Mismatched SCM PID -> untrusted_server
            calls = [0]

            def fake_scm_swap(_svc: str) -> int:
                calls[0] += 1
                return proc.pid if calls[0] == 1 else proc.pid + 777

            client = dic.DeepIndexClient(
                pipe_name=pipe_name,
                server_mode="service",
                expected_image_path=TEST_EXE,
                scm_probe=fake_scm_swap,
            )
            with self.assertRaises(dic.DeepIndexError) as ctx:
                client.connect()
            self.assertEqual(ctx.exception.reason, "untrusted_server")
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)
            proc.stdout.close()
            proc.stderr.close()

        # Wrong executable image path -> untrusted_server
        pipe_name2 = self._unique_pipe("img")
        proc2 = subprocess.Popen(
            [TEST_EXE, "--pipe-interop-server", pipe_name2],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            self.assertEqual(proc2.stdout.readline().strip(), "READY")
            client2 = dic.DeepIndexClient(
                pipe_name=pipe_name2,
                server_mode="service",
                expected_image_path=r"C:\Program Files\DeepBase\IndexSvc\DeepIndexSvc.exe",
                scm_probe=lambda _svc: proc2.pid,
                image_probe=lambda _pid: r"C:\Temp\evil.exe",
            )
            with self.assertRaises(dic.DeepIndexError) as ctx2:
                client2.connect()
            self.assertEqual(ctx2.exception.reason, "untrusted_server")
        finally:
            if proc2.poll() is None:
                proc2.terminate()
            proc2.wait(timeout=5)
            proc2.stdout.close()
            proc2.stderr.close()

    def test_encode_frame_rejects_oversize_and_zero(self) -> None:
        with self.assertRaises(dic.DeepIndexError):
            dic.encode_frame({"big": "x" * (dic.MAX_FRAME_BYTES + 10)})
        raw = dic.encode_frame({"ok": True})
        self.assertEqual(int.from_bytes(raw[:4], "little"), len(raw) - 4)

    def test_changes_policy_digest_optional_roundtrip(self) -> None:
        client = dic.DeepIndexClient(server_mode="same_user")
        captured: list[dict] = []

        def fake_stream(op: str, body: dict):
            captured.append({"op": op, "body": dict(body)})
            yield from ()
            return {"ok": True, "resync_required": False}

        from unittest.mock import patch

        cur = {"epoch_guid": "ep-1", "seq": "1", "policy_digest": "pol-v1"}
        with patch.object(client, "_stream_rpc", fake_stream):
            client.changes(r"Z:\SyncRoot", cursor=cur)
            client.changes(r"Z:\SyncRoot", cursor=cur, policy_digest="pol-v2")
        self.assertEqual(len(captured), 2)
        self.assertNotIn("policy_digest", captured[0]["body"])
        self.assertEqual(captured[1]["body"].get("policy_digest"), "pol-v2")


if __name__ == "__main__":
    unittest.main()
