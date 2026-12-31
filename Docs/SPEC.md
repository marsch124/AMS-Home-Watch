# AMS Home Watch: specification (0.1)

## Roles
- One Mac is "the Mac at home" (chosen in the set-up sheet, kept on that Mac only). It looks and reports.
- Every other device only shows. The app never changes anything on the Mac at home.

## Looking and reporting (`App/Sources/Probe.swift`)
- Looks every 5 minutes; sends a report at least every 10 minutes, at once when something changed for the diary.
- One iCloud record `report` (type Report: `at`, `json`) is overwritten each time. Diary lines are records of type Event (`at`, `part`, `level`, `text`, `push`).
- A report that could not be sent is not marked as sent; the next look tries again with the same diary lines.
- Diary lines older than 30 days are removed once a day by the Mac at home.
- iCloud schema: `Docs/schema.ckdb`, deployed to Production.

## The eight checks (`Core/Sources/HomeWatchCore/Rules.swift`)
| Part | Fine | Look soon (amber) | Alarm (red) |
|---|---|---|---|
| Mac mini | on for a day or more | restarted in the last 24 hours | |
| Internet | works | was away more than 4 minutes, ended in the last 24 hours | |
| Time Machine | newest backup within the limit | record cannot be read | older than the limit, none finished, no backup disk |
| Disk | 10 % or more free | under 10 % | under 5 % |
| Sam | Claude and Obsidian open | cannot be read | either is closed |
| Photos | counted | cannot be read | |
| Update | nothing waits | an update waits | |
| Heat | Mac's heat warning nominal or fair | serious | critical |

- The Time Machine record needs Full Disk Access, switched on once on the Mac at home.
- Sam: the folder is picked once; the newest change among its .md files is shown, as information only.
- Not visible to the app: whether Obsidian is in step, whether all Photos originals are downloaded, degrees.

## Silence
- No report for longer than the limit (1 hour, 3 hours, 1 day; default 3 hours) = alarm. Rows then show the last known values with a question mark.
- The iPhone and iPad keep one waiting local notification, moved forward with every report they hear of (iCloud's quiet nudge, a background refresh, or the app being opened). If the device hears nothing for that long for any reason, it rings.

## Notifications
- At once (iCloud subscription on Event with `push == 1`): any alarm, a restart, an internet break.
- Morning line: once a day at the chosen time (default 08:00, the Mac at home's clock).
- Everything else goes in the diary only.

## Limits
- Kept in iCloud's small settings store, so all devices use the same ones. Backup age: 1 day, 3 days (default), 1 week.

## Test copies
- A Debug build or a copy with another bundle id never touches iCloud. `-sample:well|soon|alarm|silent|none|empty` shows invented values; `-tab:`, `-sheet:`, `-role:`, `-dark` choose the screen.
