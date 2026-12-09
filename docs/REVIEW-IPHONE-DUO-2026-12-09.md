# Review feature/iphone-duo — 2026-12-09

Pregledan commit: 7f800b2, četiri commita u odnosu na release/3.1.4 (71eebb4).

## Git operacije

release/3.1.4 je fast-forward spojen u development. Annotated tag v3.1.4 pokazuje na 71eebb4. Development i tag su zajedno pushovani i potvrđeni na origin-u. Radna grana je vraćena na feature/iphone-duo. Duo grana nije mergeovana niti pushovana. Postojeći untracked xcodecloud/manifest.json nije menjan.

## P2 — Prelazak preko praga širine odbacuje otvorenu navigaciju

Lokacija: AlarmDM/AlarmDM/Views/Root/RootView.swift:197–200; povezano sa shell grananjem na 210–215 i NavigationStack instancama u screen.

Novi prag od 700 pt može prebaciti wideShell u compactShell dok horizontalSizeClass ostaje regular. Time se NavigationStack uklanja iz jedne grane SwiftUI stabla i pravi nova instanca u drugoj. RootView čuva samo izabrani tab; ne čuva NavigationPath niti odabranu emisiju. ShowListView koristi NavigationLink(destination:), čije stanje pripada uklonjenom stack-u.

Scenario: na regular širini iznad 700 otvoriti Emisije → konkretnu emisiju, zatim smanjiti prozor/raspoloživu širinu ispod 700 uz istu size class. Aktivna lista epizoda se gubi i nova grana počinje na ShowView. Vraćanje širine ne vraća prethodnu destinaciju. Ovo je novi slučaj gubitka stanja: release je pri istoj regular size class zadržavao istu shell granu.

Sačuvati rutiranje izvan grana rasporeda i vezati oba stack-a za stabilno stanje, ili održati identitet navigacionog kontejnera pri promeni rasporeda. Test treba da otvori emisiju, pređe 700 → 699 → 700 i potvrdi da je ista destinacija ostala aktivna.

Nalaz je izveden iz strukture koda, nije reprodukovan interaktivnim sklapanjem simulatora. Apple dokumentuje vezu stanja sa identitetom pogleda i internu navigaciju destination linkova:
- https://developer.apple.com/videos/play/wwdc2021/10022/
- https://developer.apple.com/documentation/swiftui/understanding-the-navigation-stack

## Provere i ograničenja

- Release build za generic iOS, bez potpisivanja: PASS.
- AlarmDMTests na iPhone 17 Pro simulatoru: 159/159 PASS.
- git diff --check: PASS.
- Projekat uključuje WideLayout.swift u Sources; build potvrđuje reference.
- String katalog: redosled i extractionState za DEBUG tekstove promenjeni, bez promenjenih prevoda.
- Pregledani build instaliran i pokrenut na iPhone Duo simulatoru (iOS 27.2); snimak aktivnog ekrana: /tmp/duo-outer-review.png.
- Interaktivna promena položaja, navigacija i Dynamic Type nisu provereni: CUA Simulator helper nije uspeo da se pokrene (No such file or directory). Snimak ekrana nije zamena za test prelaza.
- Nema novih testova koji pokrivaju promenu širine ili životni vek navigacije.

Izvorni kod nije menjan. Ovaj izveštaj je nova lokalna datoteka.

Logovi: /tmp/alarmdm-duo-release.log i /tmp/alarmdm-duo-tests.log.

## Prethodni Firebase deploy

Postojeći deploy log potvrđuje uspešno kreiranje getFlags i notifyNewEpisodes i objavu Firestore pravila. Kreirana je default baza u us-central1. CLI je prijavio problem sa čišćenjem build image-a posle uspešnog deploy-a. Provera prve zakazane isporuke/baseline dokumenta nije završena u ovom review-u.
