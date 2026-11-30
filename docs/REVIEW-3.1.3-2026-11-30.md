# Distribution completed — 2026-11-30

- Reviewed app source commit: 55f70eb. Release review commit pushed: 135c2ab.
- Branch release/3.1.3 pushed to origin.
- Signed archive succeeded for com.msorg.daskoimladja, version 3.1.3, build 8, team 2QB89332G7.
- Archive saved in ~/Library/Developer/Xcode/Archives/2026-11-30/AlarmDM-3.1.3-build8-reviewed.xcarchive.
- App Store Connect upload succeeded at 23:29 Europe/Stockholm. xcodebuild reported “Upload succeeded”, “Uploaded AlarmDM” and “EXPORT SUCCEEDED”; uploaded package processing was reported. This does not claim processing has finished or App Review submission.
- Logs: /tmp/alarmdm-archive-3.1.3.log and /tmp/alarmdm-upload-3.1.3.log.
- Nonblocking Apple warning: built with iOS 26.2 SDK; uploads/submissions starting April 2027 require iOS 27 SDK/Xcode 27 or later.
- Android was not pushed or uploaded, per the user's separate developer-account verification constraint.

---

Release authorization update: the user explicitly approved iOS push/archive/upload independently of Android on 2026-11-30. Android lint no longer gates this iOS release. The iOS review remains REVIEWED; distribution validation is the next step.

# Verification 3 — 2026-11-30

Result: REVIEWED for the iOS fixes/regressions scope. User explicitly authorized this further verification with “sada” and “nastavi”. Reviewed release/3.1.3 at 55f70eb; previous review history remains below.

IOS-V2-1 closed: CarPlay retains showsTemplate, subscribes to ShowCatalog.didChange before requesting fresh counts, and updates sections in place. Connection explicitly refreshes the catalog. Existing navigation root and selected episode template are preserved. Subscriptions are removed on disconnect and recreated on reconnect. No new actionable regression found in the changed code.

Fresh simulator build and unit tests passed: 159 tests, zero failures, including the new catalog notification test. This test verifies the signal; CarPlay UI wiring was reviewed statically, not on a physical car. Log: /tmp/alarmdm-ios-review3.log. Source/asset hashes remained unchanged during review.

No push/archive/upload performed: the user's conditional approval requires the reviews/checks to pass, and Android still has five unresolved release lint errors. This is not an iOS code-review blocker; it is the remaining cross-repository release condition. Signed archive, distribution validation and upload remain unperformed.

---

# Earlier verification history

# Verification 2 — 2026-11-30

Result: NEEDS_USER_DECISION. This is the explicitly requested second review of the catalog/release changes, focused on prior findings and regressions from the fixes. No automatic third review is started. Conditional push/archive/upload was NOT executed because blocking findings remain.

Reviewed iOS release/3.1.3 at 3e6357799a39e303376e656422ebc82e5b364ca8 (8988801 and 3e63577 since the prior review). Implementation files were not edited during this review.

## Prior findings

- IOS-1 closed for phone catalog discovery: ShowCatalog uses authoritative getShows counts rather than PodcastEntity presence. Unknown/error catalog preserves the fallback or last good counts. Production endpoint returned 5,419 episodes across 16 show keys, including FALIŠ=8, Čitanjac=3 and Priče u magli=4. Local episode cache no longer controls membership.
- IOS-2 closed: show.other now has explicit Serbian “Ostale epizode” and English “Other episodes”.

## Regression finding

### IOS-V2-1 [P2] Refresh the already displayed CarPlay show list when catalog counts arrive

AlarmDM/AlarmDM/CarPlaySceneDelegate.swift:194–213 (especially :198); lifecycle :53–64; observeStore :380–392.

makeShowsTemplate takes a one-time snapshot of ShowCatalog. AppDelegate starts an asynchronous catalog request, but CarPlay neither retains/updates its shows template nor subscribes to ShowCatalog.didChange. Its existing store subscription only updates the radio and selected episode templates. With persisted counts that omit a show that has since published, connecting CarPlay before the network response builds a list without that show. A later successful response updates the phone list and stored counts, but the car list stays stale throughout that connection. A long-running app also does not refresh the catalog on CarPlay connection, so reconnecting alone may continue using old counts until a phone Shows visit or process restart.

Retain the shows template, observe catalog changes and update its sections in place (without replacing the navigation root). Refresh catalog on CarPlay connection. Cover cached-old-counts -> connection -> new server response, including a newly available show. This is a source-level lifecycle finding; not a physical CarPlay reproduction.

## Validation and release decision

- Fresh simulator build and unit test execution: 158 tests passed, zero failures, including four new ShowCatalog tests. Log: /tmp/alarmdm-ios-review2.log.
- Live getShows response/schema checked; related backend counting implementation inspected read-only.
- 273 source/asset hashes across both repositories were unchanged during review; both HEADs stayed fixed.
- Device CarPlay, production CloudKit, signed archive and App Store Connect upload were not exercised. No new unsigned Release build was needed after the blocking integration finding; this round's pass is the simulator build/tests.
- Push/archive/upload withheld under the user's “if everything is OK” condition. Android verification also remains blocked.

---

# Previous review — preserved history

# iOS 3.1.3 pre-release review — 2026-11-30

Result: CHANGES_REQUESTED.

Reviewed branch: release/3.1.3, HEAD b721b40bb279156a21c4b5786f982ec3d75c8aae, version 3.1.3 build 8. The latest commit is co-authored by Claude Opus 5. Code review scope: the five commits after development 760c35f plus the selected replacement artwork. This is not a full audit of all historical changes since origin/main.

The review was explicitly requested on 2026-11-30 after installing the selected n^(nd) artwork. No release upload, push, or behavior fixes were performed. Existing unrelated staged/uncommitted work was preserved. Source/assets were hashed during review to detect concurrent changes.

## Artwork installed

Replaced AlarmDM/AlarmDM/Assets.xcassets/Show/img_naucna_nedisciplina.imageset/img_naucna_nedisciplina.png with the final selected PNG (1254 × 1254, opaque, square corners). Existing image-set declaration and Show.imageName mapping already point to it. Original img_radio remains untouched.

## Findings

### IOS-1 [P1] Do not treat a partial episode cache as the complete show catalog

AlarmDM/AlarmDM/Views/ShowView/ShowView.swift:76–90; also CarPlaySceneDelegate.swift:199–200 and Store/PodcastRepository.swift:134–139.

After Radio fetches its first page, reload replaces the complete show list with only shows represented in local PodcastEntity rows. That cache is paginated, not a catalog of server availability. On a fresh installation, archived shows without a recent episode vanish and their show-specific network fetch cannot be reached through Emisije. Refreshing page 1 does not repair this. The same filtering is applied to CarPlay.

Confirmed with read-only live API requests: page=1 returned 100 of 5,419 episodes across 55 pages, covering only six show keys; show=falis&page=1 returned eight FALIŠ episodes, while FALIŠ was absent from page 1. Thus a legitimate, nonempty show is hidden after an ordinary first-page load. This is source/API evidence, not a physical-device UI reproduction.

Keep the full known catalog until authoritative server availability is known, or use a server catalog/count endpoint. Do not equate “not cached” with “does not exist.” Add regression coverage for one cached show and another valid uncached show.

### IOS-2 [P3] Update the actual localization for the renamed Other row

AlarmDM/AlarmDM/Model/Podcast.swift:84 and Localizable.xcstrings:1471–1483.

The new defaultValue “Ostale epizode” does not override the existing explicit sr-Latn translation “Ostalo” for show.other; English remains “Other”. The Serbian UI therefore still has the ambiguity the change intended to remove. Update the catalog value to “Ostale epizode” and its English equivalent.

## Validation

- Fresh unsigned Release build for generic iOS succeeded, including the asset catalog.
- Simulator unit tests: 154 passed, 0 failures. Initial launch hit a CoreSimulator clone error; the nonparallel retry succeeded. Log: /tmp/alarmdm-ios-review-tests-retry.log; result: /tmp/alarmdm-simulator-review/Logs/Test/Test-AlarmDM-2026.11.30_22-29-48-+0100.xcresult.
- Final hash verification found no concurrent changes in the 271 source/asset files tracked across both repositories during review.
- Asset dimensions/opacity and mapping checked; git diff --check passed for app changes.
- Physical-device playback, CarPlay, production CloudKit schema/sync, signed archive validation and App Store Connect validation were not performed. Build success is not release approval.
