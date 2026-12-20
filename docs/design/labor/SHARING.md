# Sharing: two people, one merged log

> **Sharing replaces owner/participant sharing.** Everyone is equal; two logs combine. Mock 30. Where it conflicts below (owner, "No longer shared", Share button), Sharing wins.

Both parents log from their own iPhone; entries appear on the other within seconds, no account, no server.

## Decision

**CloudKit shared zone (`CKShare`) with `CKSyncEngine`.** One parent taps *Invite partner*, sends the link in Messages, the other taps it and both phones read and write the same data through iCloud.

| Option | Live merge | Cost | Verdict |
|---|---|---|---|
| CloudKit share | yes, per entry | none (user's iCloud quota) | **chosen** |
| Shared iCloud Drive file | no, conflict copies | none | no |
| Own server | yes | hosting, auth, privacy duty | no |
| Nearby / AirDrop | manual | none | fallback export only |

## What syncs

Today a whole `LaborProfile` is one JSON value, so two phones would overwrite each other. Split it into records:

- **Profile**: name, due/birth date, settings, stage.
- **Entry**: one per contraction, event, feed, diaper, sleep, mom item (`id`, fields, `modifiedAt`, `modifiedBy`, `deleted`).
- Running things (sleep, breast timer) are an entry with `end = nil`; either phone's *Wake up* / *Done* closes it. Both show "Asleep since 2:48p".

Not synced: tab pins, other tools, device keys. Backup keeps working as before.

## Merge rules

- Per entry, latest `modifiedAt` wins; ties break on device id.
- Delete is a tombstone; Undo writes a newer edit that revives it.
- Two phones adding the same feed at once keep both; the history shows a "possible duplicate" chip to merge or delete.
- Offline: changes queue and send when online; banner "Offline · 3 waiting".
- Edits show "edited by Partner" once; no history of edits.

## People

- Entries carry a coloured initial of who logged them; names come from the share participant, editable in the sheet.
- Both can add, edit, delete. Only the owner can stop sharing.
- Partner leaves: their copy is removed after a confirm. Owner stops: partner keeps a frozen copy marked "No longer shared".
- Alerts: off by default; optional "Partner logged a feed" and "Partner is awake".

## Sharing model (equal peers)

- **Two zones, no owner:** each person writes only to their own private CloudKit zone for the feature, and shares it read-write with the others. Each phone subscribes to every zone and merges locally. Two shares (A→B and B→A) are created by one tap of *Join*.
- **No write conflicts:** a person only ever writes their own zone. Editing or deleting someone else's entry writes an override record (same entry id, newer `modifiedAt`, or tombstone) into the editor's own zone. Merge = per entry id, latest `modifiedAt` wins across all zones.
- **Sharing combines data:** preview counts (yours, theirs, possible duplicates, total), back up first, then union by id. Same id on both = once. Likely duplicates (same kind within a few minutes) are flagged, never auto-deleted.
- **Leaving or deleting the app never removes anyone's data:** every phone keeps a full local copy and in its backup. If a person leaves or their account disappears, their entries up to then stay in everyone else's log.
- **No special person:** anyone can invite, leave, add, edit, delete. Names/initials on rows only show who logged an entry.
- **Alarms stay per phone**, replanned from the merged log.

## Safety rules

- **Where:** all sharing lives in Settings → iCloud backup & sharing (mock 29 D). No Share button on the Baby page or any feature page; the Settings row for a feature opens its invite/manage screen (mock 28 A–B).
- **Per feature:** each shareable feature (Baby first) has its own share and its own CloudKit zone. Other tools (world clocks, Sleep time, weather…) are never in a share and have no button. Settings lists what is shared, per feature.
- **Backup required:** sharing needs iCloud backup on, on both phones. Invite is disabled with a "Turn on iCloud backup first" card; the join screen turns it on for the partner.
- **Every participant backs up:** each phone's auto backup includes the shared feature's data (last synced copy), so the log survives if the owner deletes the app or account.
- **Someone leaves / is gone:** everyone keeps the full merged log; the row reads "stopped sharing" with *Invite again*. Nothing to promote, because nobody owned it.
- **Backup off:** confirm sheet says sharing pauses on this phone; nothing is deleted locally, in the cloud zone, or on the other phone. Turning it on again resumes from the saved change token.
- **Removing the app:** data stays in the iCloud zone and each backup.

Mocks: redesign/28-share-flow, 29-share-safety.

## Testing

- Unit tests for the merge (union by id, latest wins, tombstones, offline queue) and for backup including shared data.
- Before any install: run two iOS simulators signed in to two Apple IDs, create a share, accept it, log on both, go offline/online, stop sharing, delete the owner app, toggle backup. Simulator use is allowed for this only.
- Then the physical device; TestFlight only after the CloudKit schema is deployed to production.

## Undo join

- Before combining, a copy of the labor is kept on this phone (first join only; later joins keep that copy).
- Sharing screen → *Undo join* (while the copy exists): leaves, then puts the copy back. Nothing is sent as deleted; entries anyone added since stay with the others. The copy is then dropped.

## Notes

- The share link grants read-write to anyone holding it (`publicPermission = .readWrite`). Deliberate: no participant list to manage; only send it to the partner.
- Development and Production CloudKit environments don't mix: two test phones must run the same build type (both Xcode or both TestFlight/App Store).
- Deploy the CloudKit schema (`JoinEntry`, `JoinPeer`) to Production before any TestFlight build.
- Restoring or importing a backup while joined lays the merged log back over the restored labor; nothing restored is sent as a deletion.
- Sharing needs iCloud Drive actually available (backup status ready), not only the backup switch.

## Limits

Both need iPhone, iCloud signed in, iOS 17+. A partner on Android or without iCloud can't join; the doctor-report PDF is the fallback.

## Build order

- [x] 1. Split profile into entry records, keep reading old data.
- [x] 2. CloudKit service on the existing iCloud container; `JoinSync` behind `join.enabled`, on at first invite or tapped link.
- [x] 3. Sharing UI per mock 30: Settings → Sharing (people, invite, private list, stop sharing, "X left this log"), backup gate, backup-off confirm, "Combine logs" sheet at the app root, initials on rows when 2+ people.
- [x] 4. "Looks like repeats" chip with keep both / delete one.
- [ ] 5. Notifications ("Partner logged a feed"), editable name, two-account simulator run, CloudKit schema deploy to production.

## Open

- Name shown to the partner: iCloud name or typed label?
- Keep a frozen copy when the partner leaves, or delete it?
