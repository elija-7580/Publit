#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
set -euo pipefail

mkdir -p "${1:?usage: build.sh OUTPUT_DIRECTORY}"
out=$(cd "$1" && pwd)
cd "$(dirname "$0")"
swiftc -O -whole-module-optimization ../../../Sources/Util/Geo.swift \
    ../../../Sources/Offline/Offline{Pack,Router}.swift main.swift -o "$out/swift-router"
gradle --no-daemon -p . bundle -PrunnerDir="$out/kotlin-router-libs" -Pkotlin.compiler.execution.strategy=in-process
cat > "$out/kotlin-router" <<'RUN'
#!/usr/bin/env bash
exec java -Dfile.encoding=UTF-8 -cp "$(dirname "$0")/kotlin-router-libs/*" OracleMainKt "$@"
RUN
chmod +x "$out/kotlin-router"
