#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Withdraw a review submission (CANCEL = comma-separated ids) so its events become editable drafts again.

Used when Elija wants an already submitted event changed. Waits until App Store Connect has
finished cancelling. env: KEY_ID, ISSUER_ID, P8, CANCEL. Appends to report.txt.
"""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import campaign_upload as cu  # noqa: E402

for sid in [x.strip() for x in os.environ["CANCEL"].split(",") if x.strip()]:
  try:
    st = cu.call("GET", f"/v1/reviewSubmissions/{sid}").json()["data"]["attributes"].get("state")
    cu.log("submission", sid, st)
    if st in ("WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"):
        r = cu.call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"canceled": True}}})
        cu.log("cancel", r.status_code)
        for _ in range(24):
            time.sleep(10)
            st = cu.call("GET", f"/v1/reviewSubmissions/{sid}").json()["data"]["attributes"].get("state")
            if st not in ("CANCELING",): break
        cu.log("submission now", st)
  except Exception as ex:
    cu.log("ERROR", repr(ex))
open("report.txt", "a").write("\n".join(cu.out) + "\n")
