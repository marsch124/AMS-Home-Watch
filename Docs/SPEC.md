# AMS Home Watch: specification (0.1.1)

## Roles
- One Mac is "the Mac at home" (chosen in the set-up sheet, kept on that Mac only). It looks and reports.
- Every other device only shows. The app never changes anything on the Mac at home.

## Looking and reporting (`App/Sources/Probe.swift`)
- Looks every 5 minutes; sends a report at least every 10 minutes, at once when something changed for the diary.
- One iCloud record `report` (type Report: `at`, `json`) is overwritten each time. Diary lines are records of type Event (`at`, `part`, `level`, `text`, `push`).
- Trouble that looks new (Claude or Obsidian closed, no internet) is looked at a second time 45 seconds later before it counts.
- Diary lines are kept on the Mac before sending, each with its own id, and leave that list only when iCloud has them. A retry sends the same lines, so nothing is doubled. Trouble already over when it can at last be told goes in the diary without a notification.
- Every iCloud call gives up after a minute; a look that never came back is given up after ten.
- The watching belongs to the app, not its window: closing the window changes nothing, and macOS may not end the app by itself.
- The report carries the Mac's own mark. If another Mac's report is found, this Mac sends nothing, shows "Two Macs at home" and offers "Make this the Mac at home". A Mac that stops being the one at home takes its own report away.
- Diary lines older than 30 days are removed once a day by the Mac at home.
- iCloud schema: `Docs/schema.ckdb`, deployed to Production.

## The eight checks (`Core/Sources/HomeWatchCore/Rules.swift`)
| Part | Fine | Look soon (amber) | Alarm (red) |
|---|---|---|---|
| Mac mini | on for a day or more | restarted in the last 24 hours; open at start is off; the app was built more than 75 days ago (a test version stops after 90) | |
| Internet | works | was away more than 4 minutes, ended in the last 24 hours | away now (only the Mac at home itself can show this) |
| Time Machine | newest backup within the limit | record cannot be read | older than the limit, none finished, no backup disk |
| Disk | 10 % or more free | under 10 % | under 5 % (better again only one point above a limit) |
| Sam | Claude and Obsidian open, notes found | notes folder not chosen or empty | either is closed |
| Photos | counted | cannot be read, empty, or more than 10 % fewer than a week ago | |
| Update | nothing waits | an update waits | |
| Heat | Mac's heat warning nominal or fair | serious | critical |

- The Time Machine record needs Full Disk Access, switched on once on the Mac at home.
- Sam: the folder is picked once; the newest change among its .md files is shown; how old it is raises no alarm.
- Not visible to the app: whether Obsidian is in step, whether all Photos originals are downloaded, degrees.

## Silence
- No report for longer than the limit (1 hour, 3 hours, 1 day; default 3 hours) = alarm. Rows then show the last known values with a question mark. Silence is counted by iCloud's clock, not the home Mac's.
- A device that has not heard from iCloud for 15 minutes says "Checking" or "Can't reach iCloud" in grey. It never shows green or red from an old copy.
- The iPhone and iPad keep one waiting local notification, moved forward with every report they hear of (iCloud's quiet nudge, a background refresh, or the app being opened). The nudge is one record, moved every 45 minutes with a 3-hour limit (20 minutes with 1 hour, 3 hours with 1 day), because iOS holds back more. If the device hears nothing for that long for any reason, it rings.

## Notifications
- At once (iCloud subscription on Event with `push == 1`): any alarm, a restart, an internet break.
- Morning line: once a day, written when there is internet, at or after the chosen time (default 08:00, the Mac at home's clock).
- Everything else goes in the diary only.

- What keeps an alarm from arriving (notifications refused, iCloud sign-up failed, background refresh off) stands on the Now page, each with its own line.

## Its own address (0.1.1)
- `amshomewatch://` opens the app on Now (iPhone, iPad, Mac). A page open in Settings stays. Anything after the address is ignored; it changes no data. AMS Walk Through uses it.

## Limits
- Kept in iCloud's small settings store, so all devices use the same ones. Backup age: 1 day, 3 days (default), 1 week.

## Test copies
- A Debug build or a copy with another bundle id never touches iCloud. `-sample:well|soon|alarm|silent|none|empty` shows invented values; `-tab:`, `-sheet:`, `-role:`, `-dark` choose the screen.
