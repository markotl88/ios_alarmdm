# Push notifications — 3.1.4

## App behavior

Ostalo → Obaveštenja contains independent opt-in switches for announcements and
new episodes. Both default to off. iOS permission is requested only after a user
turns a switch on. Denied permission links to the system notification settings.
The app retries subscription reconciliation on foreground entry; failures are
shown beside a retry button. Changing subscriptions requires connectivity, so an
already queued push can still arrive after turning a category off.

Firebase Core and Messaging are linked through Swift Package Manager. The bundled
GoogleService-Info.plist belongs to the existing Firebase iOS app for
`com.msorg.daskoimladja` in `dasko-i-mladja`. It is public client configuration,
not an APNs signing key. Debug uses `GoogleService-Info-Development.plist` for
`com.msorg.daskoimladja.develop`, registered as a separate Firebase iOS app.
Configure development APNs credentials for that app too. Never put a `.p8` key in this repository or application.

| Build | Announcements topic | New episodes topic |
| --- | --- | --- |
| Release / TestFlight | `ios_announcements` | `ios_episodes` |
| Debug | `ios_dev_announcements` | `ios_dev_episodes` |

A foreground push shows a banner only for its enabled category. Tapping an episode
notification opens that show's episode list and never starts audio. A plain
announcement opens the app. Payload data for episodes: `kind=episode`,
`showType=<Show raw value>`, `episodeURL=<media URL>`.

## Apple/Firebase prerequisite — still requires verification

The existing entitlement includes APNs, and background remote notifications are
already enabled for CloudKit. Xcode's distribution signing supplies the production
APNs entitlement; do not hardcode a production entitlement for debug builds.

1. In Apple Developer → Certificates, Identifiers & Profiles → Keys, create an
   APNs-enabled key if a suitable key does not already exist. Configure the
   environment and app topic as offered by Apple. The bundle ID is
   `com.msorg.daskoimladja`; the Xcode team is `2QB89332G7`.
2. Download the `.p8` key once and store it privately outside Git. Record its Key ID.
3. Firebase → Project settings → Cloud Messaging → iOS app configuration →
   APNs authentication key: upload it with the matching Key ID and Team ID.
   Configure development and production credentials as required by the key scope.
4. Install a signed build on a physical iPhone, opt in, and send a test notification.
   A successful simulator build does not verify APNs delivery.

References: [Apple key creation](https://developer.apple.com/help/account/keys/create-a-private-key),
[Firebase iOS setup](https://firebase.google.com/docs/cloud-messaging/ios/get-started).

## Manual announcements

Use Firebase Console → Messaging to create a notification, supply its title/body,
and target topic `ios_announcements`. Set custom data `kind=announcement`.
For development tests use `ios_dev_announcements`; do not test on the production
subscriber topic. Topic choices appear after a device successfully subscribes.
No notification campaign has been sent during implementation.

## Test on one device

A topic is not "just me": `ios_dev_*` reaches every debug install subscribed to
it, which is only one phone for as long as that happens to be true. To address
one device, send to its FCM registration token instead.

Debug builds show the token in Ostalo → Obaveštenja, under the switches, as
"Kopiraj FCM token" — tap to copy. It also goes to the log (`[network] fcm
token: …`), which is how to read it off a device with no cable. The token only
exists after a switch is on and permission is granted, because nothing
registers before that.

Then Firebase Console → Messaging → compose → **Send test message** → paste the
token. Two things to get right:

- Upload the APNs key to **both** Firebase iOS apps. A `.p8` covers development
  and production, but each Firebase app carries its own APNs configuration, and
  the debug build is the `com.msorg.daskoimladja.develop` app.
- A foreground push is shown only for a category that is switched on:
  `willPresent` reads `kind`, and a test message with no `kind` is treated as an
  announcement. So either turn "Najave i obaveštenja" on, or lock the phone
  before sending, or the banner is suppressed and the test looks like a
  delivery failure when it is not.

## Automatic new episodes

Backend source: `~/Documents/ios-alarmdm-firebase/AlarmFirebaseCloudFunctions`.
The prepared `notifyNewEpisodes` scheduled function checks RSS every 15 minutes.
It uses Firestore collections `pushState` and `pushEpisodes` to establish a first-run
baseline and track delivery. It sends only episodes published after that baseline
and within the last 24 hours, ignoring old archive/backfill entries. A failed send
can retry after its five-minute lease expires. APNs collapse IDs reduce duplicates,
but a crash between successful delivery and recording success can still duplicate
a push; FCM does not provide an exactly-once transaction with Firestore.

The database and scheduled function have NOT been deployed. Creation of the
persistent database needs approval. See backend `PUSH-NOTIFICATIONS.md` for exact
commands. Existing catalog endpoints remain unaffected.

Before App Store submission, review the App Privacy disclosure for Firebase's
installation/device identifiers used for delivery, and the SDK's bundled privacy
manifests. Firebase Analytics is not linked by this integration.
