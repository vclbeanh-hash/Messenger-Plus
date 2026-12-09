# MSGPNotifyBridge

The notification-extension half of Messenger Plus's sideload compatibility
layer. `build.py` builds it as a standalone dylib and injects it into
`MessengerNotificationServiceExtension.appex` inside the IPA. The main tweak,
`MessengerPlus.dylib`, never loads into the extension, and this dylib never
loads into the main app.

## Why the extension needs its own dylib

A push notification for Messenger carries no readable text. iOS wakes the
notification service extension, which opens the account session, reads the
message out of the Msys store in Messenger's App Group, and rewrites the
notification before the user sees it. Everything that makes this possible is
granted by Meta's code signature:

| Meta grants | A re-signed build holds instead |
|---|---|
| `group.com.facebook.*` App Groups | `group.<team>.*` groups from the signer's profile |
| `T84QZS65DQ.platformFamily` keychain group | `<team>.*` keychain groups |
| `com.apple.developer.usernotifications.filtering` | nothing; Apple grants this per account |

Without the bridge the extension finds no session and no store, and the user
sees the generic push text. With it, the extension resolves the same redirected
containers and keychain group the main app uses, and the one entitlement that
cannot be redirected is worked around at delivery time.

## What it does

### 1. App Group redirect

`-[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]` and
`-[NSUserDefaults _initWithSuiteName:container:]` are exchanged for versions
that map any Meta group to a directory inside the signer's own App Group
container: `<signer group>/<requested group>/`. The main app applies the
identical mapping in `src/PluginsInject/SideloadFix.xm`, so both processes read
and write one container. Groups the signature really holds are left alone.

The group is chosen deterministically from the process's own entitlements,
read through `SecTask` when `LSBundleProxy` has not answered yet, which is the
normal state of a push-woken extension. Without that fallback the extension
pinned itself to its private Documents directory and the two processes never
met (`src/PluginsInject/Paths.mm`).

### 2. Shared-container warm-up

Messenger's own notification dedup keeps a file-backed ring buffer of shown
message ids in the App Group. The constructor resolves the shared container
before Messenger's code runs, so that buffer can never land in the private
fallback during the first milliseconds of the process.

### 3. Keychain redirect

Shared with the main app: `src/PluginsInject/PluginsInject.mm` probes the
access group the signature actually allows and `SecRebinds.xm` pins every
`SecItem*` call to it. Both processes therefore read the session the main app
wrote.

### 4. Duplicate-notification collapse

For an end-to-end encrypted thread Messenger does not rewrite the push. The
extension decrypts the message, posts its text as a **local** notification
through `UNUserNotificationCenter`, and hands the push back with empty
content, which is how an extension holding the filtering entitlement tells
iOS to hide a notification. A re-signed build has no such entitlement, so iOS
falls back to the push's own text: "Sent a message." or an empty body under
the sender's name. Meta also re-sends these pushes several times per message,
so the user saw the real text plus two stubs.

The bridge wraps the extension's principal class
(`didReceiveNotificationRequest:withContentHandler:`, read from
`NSExtensionPrincipalClass`) and watches what Messenger hands back:

- Non-empty content is passed through untouched.
- Empty content is Messenger asking for the push to be hidden. iOS would show
  the original, so the bridge hands back a silent copy of it instead
  (`sound = nil`, `interruptionLevel = passive`: no banner, no sound, no
  screen wake) and removes it by identifier at 0.1, 0.3, 1 and 3 seconds.
  Delivery is asynchronous, so an attempt that runs before the notification
  exists is a no-op and the next one catches it.

`-[UNUserNotificationCenter addNotificationRequest:withCompletionHandler:]`
is also exchanged. Whenever the extension posts a real body, delivered stubs
for the same thread or sender are removed, and a stub removes itself when a
real sibling is already shown. The rule lives in
`src/Features/Notifications/MSGPNotificationDedup.m`, which the main tweak
compiles too, so both processes collapse the same way.

The only thing that would remove the stubs before they are ever displayed is
the filtering entitlement, and Apple issues it per developer account on
request. No redirect can supply it.

## Constraints

- An extension runs under a hard memory limit of about 24 MB and a 30-second
  window. The dylib links Foundation, Security, MobileCoreServices and
  UserNotifications only: no UIKit, no settings or feature code.
- No injection framework. Hooks are plain `method_exchangeImplementations`
  on categories, so the dylib has no dependency on anything in
  `Messenger.app/Frameworks`, where an appex has no guaranteed rpath.
- A once-guard shared across images (`msgpClaimProcessOnce`) protects the
  exchanges: the extension can end up with two copies of the dylib, and
  exchanging the same pair twice puts the originals back.
- The App Group mapping in this file and in `SideloadFix.xm` must stay
  identical. Change one, change the other.
- `MobileCoreServices` is linked only so `LSBundleProxy` exists in the
  extension; the main app gets it from CoreServices for free.

## Build and injection

```bash
make -C MSGPNotifyBridge/src              # -> .theos/obj/debug/arm64/MSGPNotifyBridge.dylib
make -C MSGPNotifyBridge/src MSGP_DIAG=1  # diagnostic build, see below
```

The Makefile is deliberately not a target of the root Makefile: a second
target there would be packaged into the .deb, and cyan would inject this
dylib into the main binary as well.

`build.py` runs the injection after cyan has placed the tweak in the IPA:

1. Copies the dylib next to the extension binary inside the `.appex`.
2. Adds `@executable_path/MSGPNotifyBridge.dylib` as a weak load command with
   cyan's `insert_dylib`.
3. Re-signs the extension binary with `ldid`, re-applying the entitlements it
   captured from the original, so the appex keeps working where the signer's
   profile does grant Meta's groups.
4. `zsign` later re-signs the whole bundle for the device; the extension then
   carries the profile's App Groups and keychain groups, which is what the
   redirects map onto.

A jailbroken device takes the `.deb` with stock Messenger and does not need the
bridge: the original extension keeps its entitlements.

## Diagnostics

`MSGP_DIAG=1` (what `build.py --debug` sets) compiles the tweak's trace
backend into the dylib. Every line is written to the shared App Group trace
file that Settings → Logs exports, and mirrored to `os_log` under the
subsystem `com.shajon.msgplus`. The extension's lines carry an `[NSE]` marker.

The reliable way to watch the extension is the unified log over USB:

```bash
idevicesyslog -u <udid> | grep -E "MSGPNotifyBridge|NotificationServiceExtension\] Forwarding"
```

A healthy end-to-end message looks like this (times relative):

```
[NSE] [notify] NSE RAN id=<collapse id> title='<sender>' body='Sent a message.'
usernotificationsd: Forwarding addRequest            <- extension posts the real text
[NSE] [notify] NSE RESULT id=<collapse id> after 2.3s: title='(null)' body='(null)'
usernotificationsd: Forwarding removeDeliveredNotifications   <- 0.1 s later
```

`NSE RESULT` with a real title and body means Messenger rewrote the push
itself, the legacy path, and nothing is collapsed. A `NSE TIME EXPIRED` line
means the extension never answered and iOS delivered the original payload.

## Known limits

- Only the English fallback body `"Sent a message."` is recognised as a stub
  when matching already-delivered notifications. The content-handler path does
  not depend on the string.
- A stub is on screen for roughly a tenth of a second, silently, before it is
  removed. This is the floor without the filtering entitlement.
- Meta re-sends the fallback push repeatedly while a message stays
  unacknowledged. Each re-delivery is collapsed the same way, but each costs an
  extension wake-up.
