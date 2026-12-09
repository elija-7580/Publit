// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.core

import java.io.File
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Moves this finished temporary file over [target], replacing it in one step where the file system allows it.
 * `File.renameTo` returns false without replacing when the target exists on some file systems (Windows, where the
 * unit tests run), so a save after the first was lost there. Throws when the move fails, so a caller's
 * `runCatching` sees the failure instead of a false that nobody reads.
 */
fun File.moveOver(target: File) {
    try {
        Files.move(toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    } catch (_: AtomicMoveNotSupportedException) {
        Files.move(toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
    }
}
