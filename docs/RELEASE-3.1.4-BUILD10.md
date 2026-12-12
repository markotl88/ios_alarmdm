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

Upload je uspešno završen 2026-12-12 u 15:01 Europe/Stockholm. Xcode je potvrdio: Upload succeeded, Uploaded AlarmDM i EXPORT SUCCEEDED. App Store Connect je prijavio Uploaded package is processing. Završetak obrade i nova App Review prijava nisu potvrđeni.

Početna upozorenja o isteklim sesijama starih Xcode naloga nisu blokirala završetak. Korisnik je potvrdio da je ispravan Apple nalog iosmarkostajic@gmail.com; ponovno prijavljivanje nije bilo potrebno za ovaj uspešan upload.

Postojeća prijava build-a 9 nije menjana. Lokalni untracked Xcode Cloud manifest nije uključen u commit.
