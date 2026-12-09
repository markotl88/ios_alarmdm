# Treći review iOS 3.1.4 i Firebase — 2026-12-09

## Ishod

NEEDS FIXES: ostaje jedan P2 nalaz u push toku. Nije izvršen push ni deploy. Izvorni kod nije menjan; dodat je ovaj izveštaj.

Pregledani commitovi:
- iOS: cbe84a75fa404023bc93c014814719caa633c941 (release/3.1.4).
- Firebase: 56d29a3e64a3f0c23477f6853f06eb53eff72de9 (development).

R1/R2 ostaju rešeni. Radio ispravka dodaje otkazivanje zadataka i generaciju za odbacivanje odgovora; u ovom prolazu nema dodatnog radio nalaza. Stvarni radio i APNs isporuka nisu testirani.

## P2 — Zapis o pretplati briše se na osnovu nove želje, a ne izvršenih operacija

Lokacija: AlarmDM/AlarmDM/PushNotifications.swift:254.

Petlja na liniji 247 snima parove wantsAnnouncements/wantsEpisodes pre prvog await-a. Na kraju iste iteracije linija 254 ponovo čita trenutno wantsPush/allowed. Ako se flag ugasi tokom subscribe poziva, petlja može završiti pretplate iz starog stanja i zatim zapisati subscribed=false prema novom stanju, iako odjava još nije završena.

Konkretan redosled:
1. Oba topic-a su uključena; subscribed se upisuje kao true.
2. Tokom prve pretplate push flag postaje false; refresh/synchronize zakazuje još jedan prolaz.
3. Prvi prolaz završava obe pretplate i upisuje subscribed=false.
4. Sledeći prolaz pokušava odjavu, ali dobija mrežnu grešku. Catch ostavlja subscribed=false.
5. Posle restarta sa false flagom needsTeardown je false, pa se ponovo gubi put do APNs registracije i odjave, iako postoje udaljene pretplate.

Ispravka: obraditi konzistentan snapshot željenog stanja po prolazu. Konzervativni zapis o mogućoj pretplati sme se obrisati samo kada je taj prolaz uspešno odjavio oba topic-a. Promena želje tokom await-a treba da zakaže novi prolaz, a ne da prepiše rezultat starog. Sačuvati zapis pri grešci odjave.

## Reprodukcija

Napravljen je privremeni Swift harness sa synchronize() metodom preuzetom iz pregledanog izvornog fajla (samo pristup private promenjen za poziv iz testa). Firebase Messaging je zamenjen kontrolisanim fake-om: prva pretplata obara flag i traži ponovnu sinhronizaciju, a odjava baca grešku. Nije kontaktiran FCM niti poslata notifikacija.

Rezultat izvršavanja:

```
remote topics: ["announcements", "episodes"]
unsubscribe attempts: 1
persisted subscription intent: false
REPRODUCED: failed teardown loses retry marker
```

Harness proverava tok i vrednost koja bi bila upisana u UserDefaults; ne simulira stvarni restart ili trajnost UserDefaults upisa. Fajl: /tmp/alarmdm-review3-push-regression.swift. Ovo je reprodukcija problema, ne trajni regression test u iOS test targetu.

## Provere

- Release build, generic iOS, CODE_SIGNING_ALLOWED=NO: BUILD SUCCEEDED.
- AlarmDMTests na iPhone 17 Pro simulatoru: 159/159 PASS.
- Backend lint: PASS.
- Backend testovi: 14/14 PASS.
- git diff --check za nove ispravke u oba repozitorijuma: PASS.
- Backend promena dokumentacije nema novog blokera.

Logovi: /tmp/alarmdm-review3-release.log i /tmp/alarmdm-review3-tests.log.

## Testabilnost

Vredi dodati ubrizgavanje zavisnosti i trajne testove prelaza. Ovde je moguće izvršiti iOS test target, što potvrđuje ovaj prolaz. Prioritet je test navedenog redosleda, zatim restart sa nedovršenom odjavom i radio flag off/on tokom odgovora. Postojeći zeleni testovi ne dokazuju te scenarije. Za push je koristan mali adapter za registraciju/topic operacije i izolovani defaults/flags, bez stvarne Firebase mreže.
