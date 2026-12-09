# Drugi review iOS 3.1.4 i Firebase — 2026-12-09

## Ishod

NEEDS FIXES. R1 i R2 su rešeni i Release build prolazi. R3 i R4 su delimično rešeni, ali ostaju dva P2 nalaza ispod. Nije izvršen push ni deploy. Izvorni kod nije menjan u ovom prolazu; ovaj izveštaj je jedina nova izmena.

Pregledani commitovi:
- iOS `49f281d82e0b3f2d491fb00f7419674c616e2984`, grana `release/3.1.4`.
- Firebase `48627e415aa7c40c19234ff815e691471f7cea41`, grana `development`.

Ovo je dopuna prethodnog izveštaja `REVIEW-3.1.4-2026-12-09.md`; njegov ishod opisuje prethodni commit.

## R3 — P2: Odjava nema pouzdan put nakon restarta sa ugašenim flagom

Lokacije: `AlarmDM/AlarmDM/PushNotifications.swift:118–119`, `:198` i `:218`.

Ako je instalacija već pretplaćena, flag se ugasi i proces se završi pre uspešne odjave (ili odjava ne uspe), sledeće pokretanje ima sačuvan false flag i `hasAPNsToken = false`. `refresh()` tada ne zove `registerForRemoteNotifications()`, a `synchronize()` se odmah vraća na proveri `hasAPNsToken`. Ni FCM delegate ne menja taj uslov. Ponavljanje refresh-a pri povratku u aplikaciju zato ne rešava stanje. Isključivanje auto-init-a u synchronize-u takođe ostaje iza tog uslova.

Prethodne topic pretplate mogu ostati aktivne; foreground provera sprečava baner u otvorenoj aplikaciji, ali ne blokira sistemski prikaz notifikacije u pozadini. Potreban je pouzdan put za usklađivanje postojeće registracije i ponavljanje nedovršene odjave i dok je feature ugašen. Ne oslanjati se na slučajnu APNs registraciju drugog podsistema; globalno ukidanje APNs registracije zahteva pažnju zbog CloudKit-a.

Nalaz je utvrđen čitanjem toka; stvarna FCM/APNs isporuka na uređaju nije testirana.

## R4 — P2: Operacije koje već imaju client nastavljaju posle povlačenja flaga

Lokacije: `AlarmDM/AlarmDM/Player/RadioClient.swift:569–579`, dodatno `:425–437` i `:647–674`.

Getter `client` proverava flag samo pri dobijanju instance. Već pokrenuti Task zadržava lokalni RadioClient. U takeBack-u flag može postati false dok se čeka odgovor positionOnTheRadio; nakon odgovora kod ipak šalje novu pause komandu i poziva carryOnHere. Zaustavljanje tajmera ne zaustavlja ovaj Task.

Slično, zakašnjeli play odgovor poziva pauseHere pre follow provere, a već poslati status odgovor može upisati progres nakon stopFollowing. Nova provera u follow sprečava novi tajmer, ali ne sprečava prethodne sporedne efekte.

Potrebno je poništiti aktivne operacije pri povlačenju flaga i proveriti da je operacija još važeća nakon await-a i pre slanja sledeće komande ili promene plejera/progresa. Generacija operacije uz otkazivanje omogućava odbacivanje starih odgovora i nakon brzog ponovnog uključivanja flaga. Povlačenje flaga samo po sebi ne treba da utišava radio.

Nalaz je utvrđen čitanjem toka; nije testiran na fizičkom radiju.

## Provere

- iOS Release, generic iOS destination, CODE_SIGNING_ALLOWED=NO: BUILD SUCCEEDED.
- iOS Debug, iPhone 17 Pro simulator, AlarmDMTests: 159 testova, 0 grešaka; TEST SUCCEEDED.
- Firebase lint: PASS.
- Firebase featureFlags, episodePush i pushNotifications testovi: 14/14 PASS.
- git diff --check za oba skupa ispravki: PASS.
- Nema novih backend blokera u pregledanoj izmeni dokumentacije.

Postojeći zeleni testovi ne pokrivaju navedene prekide asinhronih operacija i restart pri nedovršenoj odjavi. Release build bez potpisivanja ne potvrđuje provisioning ili APNs isporuku na uređaju.

Logovi ovog prolaza: `/tmp/alarmdm-review2-release.log`, `/tmp/alarmdm-review2-tests.log`.
