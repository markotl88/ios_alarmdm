# 3.1.4 build 10 — 2026-12-12

## Sadržaj

Development je već sadržao sve postojeće grane. U build su uključene iPhone Duo izmene sa uklonjenim pragom od 700 pt i privacy policy WebView iz commita 26f5b66. Broj build-a podignut je sa 9 na 10 u Debug i Release konfiguraciji; marketing verzija ostaje 3.1.4. Release grana usklađena je sa development granom. Tag v3.1.4 nije pomeran.

## Provere

- Obe privacy policy stranice (/privacy/ i /privacy/en/) vraćaju HTTP 200, sa odgovarajućim naslovima na srpskom i engleskom.
- Potpisani archive: ARCHIVE SUCCEEDED.
- Proveren archive Info.plist: com.msorg.daskoimladja, 3.1.4, build 10, iphoneos27.2.
- AlarmDMTests na iPhone Duo simulatoru: 159/159 PASS, TEST SUCCEEDED.

Archive: /Users/markostajic/Library/Developer/Xcode/Archives/2026-12-12/AlarmDM-3.1.4-build10.xcarchive

Logovi: /tmp/alarmdm-archive-3.1.4-build10.log, /tmp/alarmdm-build10-tests.log i /tmp/alarmdm-upload-3.1.4-build10.log.

## Upload

Upload je pokrenut, ali Apple prijava za release nalog vraća kod 1100: Your session has expired. Please log in. Potrebna je obnovljena prijava u Xcode Accounts pre potvrde uspešnog upload-a. Ovaj zapis ne potvrđuje upload, processing niti novu App Review prijavu.

Postojeća prijava build-a 9 nije menjana. Lokalni untracked Xcode Cloud manifest nije uključen u commit.
