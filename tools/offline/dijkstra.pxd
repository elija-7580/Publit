# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
# Optional Cython declarations for the unchanged Python reference on national feeds.
from libc.stdint cimport int64_t
cimport cython

@cython.locals(when=int64_t, infinity=int64_t, base=int64_t, instant=int64_t, at=int64_t,
               best=int64_t, board=int, origin=int, target=int, budget=int, sign=int,
               reverse=bint, ready=int, used=int, here=int, n=int, other=int, seconds=int,
               p=int, call=int, trip=int, d=int, j=int, end=int, seen=int64_t[:, :, :], pending=int64_t[:, :])
cpdef earliest(object q, object walks, int[:] stop, int[:] arr, int[:] dep, int[:] flags,
               int[:] offset, int[:] owner, int[:] by_stop, int[:] begin, int[:] service, int64_t[:, :] bases)
