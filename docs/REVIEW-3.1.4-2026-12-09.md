# Review iOS 3.1.4 i Firebase feature flagova — 2026-12-09

## Ishod

**NEEDS FIXES — nije spremno za push kao odobrena celina.** Pronađena su dva
problema koji blokiraju build i dva problema u primeni feature flagova. Nijedan
repozitorijum nije pushovan niti je urađen Firebase deploy. Izvorni kod nije menjan;
ovaj izveštaj je jedina promena u radnom stablu nastala tokom review-a.

## Obuhvat

Zahtev: pregledati iOS i Firebase izmene iz priloženog razgovora i pushovati ako su
ispravne. Naknadni zahtev: nastaviti i napraviti izveštaj. Tekst priloga korišćen je
kao opis zahteva i implementacije, ne kao nalog za deploy ili brisanje lock fajlova.

- iOS: `release/3.1.4`, `9bd3bb18a9a03035ca1d55c5a03521274a6e69a8`.
  Poređenje sa `origin/release/3.1.4` na `ba39cbf50a02370bb1c548601445c9b353b982a0`.
  Grana je 11 commitova ispred origin-a, uključujući merge fizičkog radija.
- Firebase: `development`, `e3213be944a01117c0d04d80ac268facb8c93106`.
  Poređenje sa `origin/development` na `d98a1a839f42d9362df0765f481fea9b22cc732e`.
  Grana je tri commita ispred origin-a.
- Git reference su osvežene sa origin-a. Oba radna stabla bila su čista.
- Pregledani su getFlags, pravila izbora grupe, iOS identitet i keširanje flagova,
  mesta prikazivanja funkcija, integracija fizičkog radija i postojeći push servis
  na koji novi flag treba da deluje. Android nije obuhvaćen.

## Nalazi

### R1 — P1: RadioClient i ShowCatalog imaju iste Xcode identifikatore

Lokacija: `AlarmDM/AlarmDM.xcodeproj/project.pbxproj:73` i `:182`.

Novi RadioClient koristi `AA00000000000000000001FB` za PBXBuildFile i
`AA00000000000000000001FC` za PBXFileReference. Isti identifikatori već pripadaju
ShowCatalog-u. Referenca je tako povezana sa Player i Store grupama, uz duplirane
objekte u projektnoj datoteci.

Stvarni Release build pada sa:

```
Build input file cannot be found: '.../AlarmDM/AlarmDM/Store/RadioClient.swift'
```

RadioClient postoji u `Player/RadioClient.swift`. Ovo blokira kompilaciju projekta,
a ne samo izvođenje feature-a. Potrebno je dodeliti jedinstvene identifikatore
radiju i dosledno ažurirati njegove reference, ostavljajući ShowCatalog ispravnim.

### R2 — P1: Release kod koristi radio stanje deklarisano samo pod DEBUG

Lokacija: `AlarmDM/AlarmDM/Views/SettingsView/SettingsView.swift:113–115`.

`isCheckingRadio` i `radioCheck` nalaze se unutar `#if DEBUG`, ali `radioSection` i
`checkRadio()` koriste ih bez tog uslova. Feature flag se proverava tokom rada i ne
može da ukloni ove compile-time reference iz Release build-a.

Da R1 ne bi sakrio sledeću grešku, napravljena je izolovana kopija tačnog HEAD-a u
`/tmp/alarmdm-review-20261209`. Samo u toj kopiji izmenjena su dva identifikatora
RadioClient-a. Sledeći Release build potvrdio je osam grešaka tipa
`cannot find 'isCheckingRadio' in scope` / `cannot find 'radioCheck' in scope`, na
linijama 292, 298, 300, 314, 315, 322, 324 i 326.

Pošto radio treba da postoji i u App Store buildu za izabrani uređaj, njegovo UI
stanje treba da bude dostupno i u Release konfiguraciji.

### R3 — P1: Push flag skriva UI, ali ostavlja isporuku aktivnom

Lokacija nove provere: `AlarmDM/AlarmDM/Views/SettingsView/SettingsView.swift:152–154`.
Povezani kod: `PushNotifications.swift`, `refresh()`, `synchronize()` i
`willPresent`; `AppDelegate.swift` poziva `PushNotifications.shared.start()` bezuslovno.

Scenario: uređaj u grupi A uključi najave ili epizode, zatim bude prebačen u B sa
`push: false`, ili mu se flag isključi. Sekcija podešavanja nestaje, ali sačuvane
vrednosti `push.announcements` / `push.episodes` ostaju true. Push servis ne čita niti
posmatra FeatureFlags; nastavlja registraciju i pretplate na iste FCM teme. Korisnik
može nastaviti da dobija obaveštenja, a više nema vidljiv prekidač da ih isključi.
Isti scenario važi za ranije testne instalacije koje već imaju uključene pretplate.

Potrebno je povezati efektivnu push dozvolu sa flagom, uskladiti topic pretplate pri
promeni flaga i usloviti prikaz u foreground-u. Sačuvana korisnička želja može ostati
odvojena od trenutne dostupnosti funkcije. Već poslata ili u redu čekanja obaveštenja
ne mogu se retroaktivno povući; nalaz se odnosi na trajno ostavljene pretplate.

### R4 — P2: Povlačenje radio flaga ne zaustavlja postojeće radio operacije

Lokacija: `AlarmDM/AlarmDM/Player/RadioClient.swift:300`, `:313–317`, `:387–403`,
`:527` i `:601–602`.

`isConfigured` čita flag i koristi se za deo UI-ja i početni `start()`. Međutim,
`client`, `send`, `check`, `takeBack` i `askWhereItGot` nisu uslovljeni flagom.
RadioCaster ne posmatra promenu FeatureFlags.

Scenario: predaj epizodu fizičkom radiju, pa isključi `radio` na serveru. Posle
uspešnog osvežavanja flaga, već pokrenuti timer i dalje šalje status zahteve i
upisuje napredak; automatski povratak reprodukcije može i dalje poslati pause
radiju. FullscreenPlayerView posmatra RadioCaster, ali ne FeatureFlags, pa samo
promena flaga ne garantuje ni trenutno uklanjanje već prikazanog dugmeta.

Potrebno je povezati životni ciklus RadioCaster-a sa flagom: zaustaviti lokalno
praćenje kada se pristup povuče, proveriti flag na operacijama i odbaciti zakašnjele
odgovore prethodnih operacija. To ne podrazumeva gašenje zvuka na fizičkom radiju.

## Provere i rezultati

- Firebase `npm --prefix functions run lint`: PASS.
- `node --test functions/featureFlags.test.js functions/episodePush.test.js functions/pushNotifications.test.js`:
  **14 testova, 0 neuspeha**. Osam proverava feature flag pravila, šest episode push logiku.
- iOS `git diff --check origin/release/3.1.4..HEAD`: PASS.
- Stvarni iOS Release build za `generic/platform=iOS`, bez potpisivanja: FAIL zbog R1.
- Izolovani Release build nakon privremenog uklanjanja samo R1: FAIL zbog R2.
- Originalni iOS i Firebase HEAD ostali su nepromenjeni.

Build komanda za originalni projekat:

```sh
xcodebuild -project AlarmDM/AlarmDM.xcodeproj -scheme AlarmDM \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/alarmdm-push-build build CODE_SIGNING_ALLOWED=NO
```

Logovi: `/tmp/alarmdm-release-review.log` i
`/tmp/alarmdm-release-review-isolated.log`. To su privremeni lokalni fajlovi.

## Granice zaključka i sledeća provera

Nisu izvršeni iOS unit testovi na ovoj reviziji jer projekat ne prolazi build.
Nije testirana stvarna APNs isporuka, fizički ESP32 radio, Firestore konfiguracija
ni deployovan HTTP getFlags endpoint. R3 i R4 potvrđeni su pregledom toka koda,
ne simuliranjem stvarnih uređaja.

U pregledanim Firebase izmenama nije identifikovan dodatni blocker; prolazak čistih
unit testova ipak ne potvrđuje produkcionu konfiguraciju ni end-to-end integraciju.

Posle ispravki treba ponoviti Debug i Release build, iOS testove, i dodati provere
A→B / true→false prelaza za obe funkcije, uključujući već aktivne pretplate,
pokrenuto praćenje radija i zakašnjele mrežne odgovore. Tek zatim ponovo oceniti
celinu za push. Ovaj izveštaj ne odobrava release ili deploy.
