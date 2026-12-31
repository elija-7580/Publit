# Publit beta distribution

Start with a tested commit and a fresh build number. The release workflows use their existing tags and manual triggers. A merge to main by itself leaves both stores untouched.

## Apple

The TestFlight upload runs the distribution tests first. After a successful upload, a Linux job waits up to 20 minutes for Apple to process the exact iOS version and build from project.yml. It uses the same external group that tested builds 185 and 189. Existing test notes stay intact. Empty English notes are filled from the shared changelog.

A manual internal-only upload or one with a ticket shop URL skips the external group. If processing takes longer or compliance is missing, resolve the issue in App Store Connect and rerun only the external job. Check for IN_BETA_TESTING before announcing availability. Waiting for review is a successful submission but testers cannot install the build yet.

## Google Play

The default pair of completed closed releases is copied to internal testing after both uploads succeed. Only the exact version codes from this run are eligible. Drafts, custom tracks, replay tags and manual closed-only uploads skip that step. If promotion fails, check both internal tracks before retrying. Do not rerun an already published bundle upload with the same code.

## Public releases

Public releases remain separate decisions. The beta jobs never submit to the public App Store or modify Google Play production.
