#!/usr/bin/env python3
"""Run the desktop Doubao adapter fixtures using just Command Line Tools."""
import importlib.util
from pathlib import Path
import sys

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("core_tests", Path(__file__).with_name("test-core.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)
runner.TEST_SOURCE = runner.ROOT / "Tests/RelayCoreTests/DoubaoControlsTests.swift"
runner.BUILD = runner.ROOT / ".build/doubao-tests"
if __name__ == "__main__":
    raise SystemExit(runner.main())
