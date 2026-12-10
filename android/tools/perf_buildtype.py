#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Adds a "perf" build type to app/build.gradle.kts for the performance workflow (android-perf.yml):
the release build (R8, not debuggable, test key) that reads the demo data server on the emulator host,
like the screenshot build. Written into the file only on CI, so it also works for an older checkout
(the comparison with main) and never reaches a published build. Idempotent."""
import pathlib, sys

path = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "app/build.gradle.kts")
text = path.read_text()
if 'create("perf")' in text:
    sys.exit(0)
block = '''
        create("perf") {
            initWith(getByName("release"))
            applicationIdSuffix = ".perf"
            versionNameSuffix = "-perf"
            signingConfig = signingConfigs.getByName("test")
            matchingFallbacks += listOf("release")
            buildConfigField("String", "DEMO_API", "\\"http://10.0.2.2:8765\\"")
        }
    }
    sourceSets.getByName("perf") {
        manifest.srcFile("src/screenshots/AndroidManifest.xml")
        res.srcDir("src/screenshots/res")
    }
'''
anchor = "    compileOptions {"
head, sep, tail = text.partition(anchor)
assert sep, "compileOptions block not found"
# Close buildTypes ourselves: drop its closing brace right before compileOptions.
head = head.rstrip()
assert head.endswith("}"), "buildTypes block does not end before compileOptions"
head = head[: -1].rstrip() + "\n"
path.write_text(head + block + "\n" + sep + tail)
print("perf build type added")
