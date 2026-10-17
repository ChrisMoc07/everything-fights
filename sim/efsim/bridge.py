"""Client for server/src/sim/bridge.ts: the real TypeScript matching engine, driven over stdin/stdout.

The simulator never re-implements matching. Every order, cancel and issuance goes through
the same Engine class the live exchange uses, so queue priority, partial fills, fees,
reservations and rejections in the simulation are exactly the production rules.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path
from typing import Any

SERVER_DIR = Path(__file__).resolve().parents[2] / "server"


class BridgeError(RuntimeError):
    pass


class EngineBridge:
    """One engine process. Reuse it across runs with reset()."""

    def __init__(self, server_dir: Path = SERVER_DIR):
        node = shutil.which("node")
        if node is None:
            raise BridgeError("Node.js is not on PATH; it is needed to run the matching engine.")
        if not (server_dir / "node_modules").exists():
            raise BridgeError(f"run `npm install` in {server_dir} first")
        self._proc = subprocess.Popen(
            [node, "--import", "tsx", "src/sim/bridge.ts"],
            cwd=server_dir,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
            env={**os.environ, "NODE_NO_WARNINGS": "1"},
        )
        self.calls = 0

    def _call(self, req: dict[str, Any]) -> dict[str, Any]:
        assert self._proc.stdin and self._proc.stdout
        self._proc.stdin.write(json.dumps(req, separators=(",", ":")) + "\n")
        self._proc.stdin.flush()
        line = self._proc.stdout.readline()
        self.calls += 1
        if not line:
            err = self._proc.stderr.read() if self._proc.stderr else ""
            raise BridgeError(f"engine process exited: {err[-2000:]}")
        out = json.loads(line)
        if isinstance(out, dict) and "error" in out:
            raise BridgeError(out["error"])
        return out

    def reset(self, fee_bps: int = 0) -> None:
        self._call({"op": "reset", "config": {"feeBps": fee_bps}})

    def execute(self, cmds: list[dict[str, Any]], depth: int = 5) -> dict[str, Any]:
        """Applies commands in order. Returns per-command results, new trades and every book."""
        return self._call({"op": "exec", "cmds": cmds, "depth": depth})

    def accounts(self, ids: list[str]) -> dict[str, Any]:
        return self._call({"op": "accounts", "ids": ids})["accounts"]

    def check(self) -> list[str]:
        """Runs every engine invariant (docs/matching-rules.md section 7)."""
        return self._call({"op": "check"})["violations"]

    def stats(self) -> dict[str, int]:
        return self._call({"op": "stats"})

    def close(self) -> None:
        if self._proc.poll() is None:
            self._proc.stdin.close()  # type: ignore[union-attr]
            try:
                self._proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self._proc.kill()

    def __enter__(self) -> "EngineBridge":
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()
