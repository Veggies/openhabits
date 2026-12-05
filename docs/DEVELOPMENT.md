# Working on OpenHabits

Everything for building, testing and understanding the code. For setting up a server, see [SERVER.md](SERVER.md).

## Building the apps

### iPhone, iPad and Mac

The Apple app is native SwiftUI, in `apps/apple`. The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). It needs Xcode 26 or newer and runs on iOS 26 and macOS 26 or newer.

```sh
cd apps/apple
xcodegen                         # makes OpenHabits.xcodeproj
open OpenHabits.xcodeproj        # then run the OpenHabits scheme
```

In debug builds, launching with `-sampleData YES` starts from a fresh, separate set of sample habits (your own data is left alone), and `-startTab progress` opens on a tab.

### Windows and Linux

The Flutter app is in `apps/client`, with Flutter pinned by [FVM](https://fvm.app) (`.fvmrc`). Each build has to be made on its own operating system.

```sh
cd apps/client
fvm flutter run -d windows       # or: linux
fvm flutter build windows        # release builds: windows, linux
```

The first launch walks through connecting to your server and building a first habit.

### In a web browser

The same Flutter app also builds for the web, which is the quickest way to try it from any computer, Macs included:

```sh
cd apps/client
fvm flutter run -d chrome        # hot reload works as usual
fvm flutter build web            # the files a web server hands out
```

The web app has no address to type in: it talks to the server behind it at `/api/`. With `flutter run`, `web_dev_config.yaml` sends `/api/` to a server on this computer at port 8080; change the port there if yours is elsewhere. Sign in with that server's account.

A few things work differently in a browser (`apps/client/lib/platform/web.dart`):

- Habits are kept in the browser's storage for that site, using SQLite built for WebAssembly (`web/sqlite3.wasm`, which must match the `sqlite3` package; `test/web_files_test.dart` checks). Clearing the site's data signs you out. Everything that has synced is safe on the server, but changes made offline that haven't synced yet are lost, so let it finish syncing first.
- It only opens in one tab at a time, since two tabs changing the same stored habits would overwrite each other. A second tab says so.
- There are no reminders, updates or `openhabits` commands, and no "use on this device only": a web app always has its server.

People install it as its own image, `openhabits-web` (`apps/client/Dockerfile`): nginx serving `flutter build web --no-web-resources-cdn`, with `/api/` and `/calendar/` sent on to the server (`apps/client/web_server.conf.template`). `docker compose --profile web up -d --build` runs it from source on port 8081, next to the server. `tool/web_image_check.sh` builds both images, runs them side by side and checks that the page loads and that signing in and the calendar link work through the web app; CI runs it too.

### Updates

Copies people download look for a new version once a day and show a bar at the bottom of the window. In Settings, under Updates, you can turn the check off, or have updates install by themselves.

- **Windows and Linux** (`apps/client/lib/data/updater.dart`) read [the releases list](https://api.github.com/repos/Veggies/openhabits/releases) and download this computer's file, checked against the SHA-256 that GitHub lists for it. On Windows the new installer runs quietly over the old one (`/RELAUNCH=1` opens the app again afterwards). On Linux the new files are swapped into the app's folder. A copy that can't do either, like the Windows zip, opens the release page instead. Only release builds look, because the Desktop workflow gives them their version with `--dart-define=OPENHABITS_VERSION=v…`, so `fvm flutter run` never does.
- **Mac, from GitHub or Homebrew** uses [Sparkle](https://sparkle-project.org). It's added by `apps/apple/project-direct.yml`, which `tool/release_mac.sh` builds with, and reads `deploy/macos/appcast.xml`, which that script writes. Each zip is signed with an EdDSA key kept in the keychain of the Mac that makes releases. To try it, run `xcodegen --spec project-direct.yml` instead of `xcodegen`.
- **iPhone, iPad and the Mac App Store** are updated by the App Store, so their builds (from plain `project.yml`) don't include any of this.

## How sync works

Every edit is a field-level `Change` (table, row, field, value, timestamp). The
timestamp is a hybrid logical clock, so edits are ordered correctly even when
device clocks disagree. Devices keep a full local SQLite copy and work offline;
edits are queued and sent to `POST /sync`, which returns everything newer than
the device's cursor in the same round trip.

Each answer also carries a `cursorTag`, a random tag for that point in the
server's history, and devices send it back as `sinceTag`. If the server was
restored from a backup that doesn't have the device's saved tag, it answers
`"rewound": true`, so the device sends everything again. This
still works when other devices have already counted the cursor back up past the
device's own. Devices also treat a cursor lower than their own as a restore,
which covers servers from before tags.

Conflicts resolve per field with last-write-wins (`packages/core/lib/src/merge.dart`):
renaming a habit on one device while changing its color on another keeps both
edits. Deleting sets a `_deleted` field, so deleting and restoring sync like any
other edit.

## Layout

```
fixtures       Shared test data every implementation is checked against
packages/core   Shared by client and server: sync clock, merge rule, models,
                habit logic
apps/server     Server (Dart, SQLite): setup page, accounts, sync, remote
                access
apps/apple      iPhone, iPad and Mac app (SwiftUI); HabitsCore is the Swift
                version of packages/core and the client's sync
apps/client     Flutter app (Windows, Linux, web browsers)
deploy/truenas  TrueNAS app config and catalog plan
```

## Tests

```sh
(cd packages/core && fvm dart test)
(cd apps/server && fvm dart test)
(cd apps/client && fvm flutter test)
(cd apps/apple/Packages/HabitsCore && swift test)
```

The Swift tests can also sync with a real server: start one with
`PORT=18080 DB_PATH=/tmp/test.sqlite OWNER_USERNAME=tester OWNER_PASSWORD=testpass123 fvm dart run bin/server.dart`
in `apps/server`, then run `HABITS_TEST_SERVER=http://localhost:18080 swift test`.


Shared test data lives in [`fixtures/`](../fixtures/README.md).
