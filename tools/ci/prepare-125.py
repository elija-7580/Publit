#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

"""Replay #471 against the 1.2 (125) UI. Run before xcodegen in a disposable worktree."""

import subprocess
import sys
from pathlib import Path

BUILD_125 = "095aaee6e2e452bb4f829910777023741623d8ec"
TEST = "Tests/UI/LiveBarLayoutTests.swift"
HOOKS = {
    "Sources/App/PublitApp.swift": "    init() {\n",
    "Sources/Stores/PlanModel.swift":
        "    func search(current: LatLon?, locationDenied: Bool = false, silent: Bool = false) async {\n",
}


def prepare(source, target):
    edits = {}
    for name, anchor in HOOKS.items():
        new = (source / name).read_text()
        old = (target / name).read_text()
        if new.count(anchor) != 1 or old.count(anchor) != 1 or "PUBLIT_LAYOUT_471" in old:
            raise SystemExit(f"Unexpected source for #471 hook in {name}")
        # Take only the single DEBUG block at the start of this function.
        block, end, _ = new.split(anchor, 1)[1].partition("        #endif\n")
        if not end or not block.startswith("        #if DEBUG") or block.count("#if") != 1 \
                or "#else" in block or block.count('"PUBLIT_LAYOUT_471"') != 1:
            raise SystemExit(f"Missing or ambiguous #471 hook in {name}")
        edits[target / name] = old.replace(anchor, anchor + block + end)
    with (target / TEST).open("x") as test:
        test.write((source / TEST).read_text())
    for path, contents in edits.items():
        path.write_text(contents)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: prepare-125.py <clean-build-125-worktree>")
    repo = Path(__file__).resolve().parents[2]
    old = Path(sys.argv[1]).resolve()
    git = ["git", "-C", str(old)]
    if old == repo or subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip() != BUILD_125:
        raise SystemExit("Expected a separate worktree of 1.2 (125)")
    subprocess.run(git + ["diff", "--quiet", "HEAD", "--", "Sources"], check=True)
    prepare(repo, old)
    subprocess.run(git + ["diff", "--stat", "HEAD", "--", "Sources"], check=True)
