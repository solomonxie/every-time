# Sync code review (2026-12-20)

Scope: `EveryTime/Features/Labor/Join/` (about 2,900 lines), four read-only reviewers. Items marked DONE were fixed in the same session; the rest are open for discussion.
Status key: DONE = built; OPEN = not started.

## Findings

1. DONE High. A peer marked "Left" never recovers. `received()` drops their records, `gone()` removes their link, `invite()` on an active group skips zones with `leftAt`. Fix: `leftAt` is display only; clear it when records arrive; `invite()` re-queues saved zone links. (JoinSync 652, 711-718, 479)
2. DONE High. One failed save in a shared zone (`zoneNotFound`, `userDeletedZone`, `permissionFailure`) is treated as "they left". Fix: only a real shared-database zone deletion counts. (JoinCloudStore 500-509)
3. OPEN High. The mass-delete limit (`maxDeletesAtOnce = 10`) blocks "Delete day" with 11 or more items and normal batches; they come back on the next merge. Fix: block only a real wipe (for example more than half of the log) and write the held-back state back at once. (JoinChanges 39-47)
4. DONE High. Records that arrive while a peer is wrongly "Left" are dropped after the sync cursor moved on; they never come back. Fix: refetch the zone when "Left" clears. (JoinSync 651-653)
5. OPEN High. `confirm` compares my profile with another log's saved history and can send up to 10 tombstones, deleting the other person's entries. Fix: `since = group.profileID == profile.id ? group.synced : []`, and never send deletions when joining. (JoinSync 336)
6. OPEN High. Un-ending a sleep while shared loops: the merge rule copies the end back (`JoinMerge` 27-31), the phone re-sends on every change. Fix: plain last-writer-wins. Rule is also not associative (phones can disagree for good).
7. OPEN Medium. Saved engine state and record fields are not tied to an account or to Development/Production. Debug over TestFlight, sign-out then sign-in, or a restored backup leaves stale links; screen says joined, nothing syncs. Fix: save the user record ID and compare on start. (JoinCloudStore 73-78, 424-434; JoinSync 620-621)
8. OPEN Medium. Sends only queue; CKSyncEngine sends when it decides, and a closed app may never send. Fix: debounced explicit `sendChanges()` after local changes plus a background task. (JoinSync 757)
9. OPEN Medium. After `encryptedDataReset`/zone re-creation the share link stays dead (`shareURL` stays set) and the zone is only partly refilled. Fix: `.zoneReset` clears `shareURL`, runs `ensureShares(force:)`, resends everything and peer records.
10. PARTLY (no longer cleared on every sync; still not removed from the list) Medium. Permanently failed handshake links are retried on every sync (`failedURLs` is memory only and cleared on each `.synced`). Fix: remove the link from `peerURLs` on permanent failure.
11. OPEN Medium. A failed refetch still marks the invitation loaded; Combine is enabled with nothing from the other side, and my copy wins. Fix: `refetch` reports failure. (JoinSync 295-296)
12. OPEN Medium. Edits just before "Stop sharing" are dropped (`record()` returns nil once inactive). Fix: serve entries while `leaving`; `finishLeaving` waits for the send.
13. OPEN Medium. The pre-join backup is the first copy ever and is kept forever; Undo join can wipe months of data and overwrites per-phone medicines. Fix: key by group, replace on each join, clear on leave, keep current `meds`.
14. OPEN Medium. Profile meta from a newer app is unreadable and freezes renames and due-date edits on the older phone. Fix: tolerant `JoinProfileMeta` decoding.
15. DONE Low. One unreadable field drops every saved group (synthesized Codable on `ZoneState`, `ZoneMemo`, `JoinZone`); the next save overwrites. Fix: tolerant `init(from:)`, decode groups one by one.
16. OPEN Low. Others: second tapped link silently replaces the first (the first stays accepted); dismissing during an accept does not stick; an accept that loses run state is dropped; `Pending.peers` keeps every version of a peer record; fresh "Joined labor" gets an empty pre-join copy; unserialized user actions can undo an accept; restored backup can bring back a left group; extra groups deactivated without leaving the share.
17. OPEN Low. Merge ties ignore `createdBy`; CloudKit dates may be millisecond precision, so equal stamps can resolve differently (round to ms).
18. OPEN Low. Name field can clear a name that arrived while the screen was open; after I stop sharing everyone else shows "Left" and my row says "Everything"; sync times show no date; backup gate copy unclear; `closeOlderRunning` comment does not match code.
19. OPEN Low. VoiceOver: AuthorDot label wrong or doubled; repeats chip has no label; Combine button loses its name while loading.
20. OPEN Low. Newer-app fields are dropped when this build edits an entry (unknown keys not preserved).
21. OPEN Low. `failedURLs`, `pending`, `waitingLink` not cleared on account switch; profile() invents a labor when none exist, so a deleted labor could be recreated.

## Simplifications

22. OPEN Replace `active`, `retired`, `leaving` with one phase enum; add `isLive`.
23. OPEN Delete `accepted`; derive from zone links, keep `peerURLs` as the to-accept queue.
24. OPEN One `deactivate(i, at:)` helper for `markLeft`, `gone(mine)`, `switchedAccount`; one `announce(groupID)` for peer-record fan-out; one serial-task helper for refresh, accept, confirm, decline, leave, handshakes.
25. OPEN Remove the `parked` list (about 30 lines); JoinSync already tracks `unsent` and resends. Remove `known` cache (keep system fields only), the `mine:` flag in zone mapping, `ck["id"]`; one transient-error set shared by `report`, `isTransient`, `sendFailed`; shrink `sendFailed` to four cases.
26. OPEN Make the store queue sends durably while stopped (CKSyncEngine persists pending changes); removes `unsent`, `peerUnsent`, `.saved` bookkeeping, `resendUnsent`.
27. OPEN `ensureShares`: always call the idempotent `store.share`, run `took()` only when the URL changes; drop the `shareURL == nil` heuristic.
28. OPEN Drop re-merges of already merged lists (`JoinChanges` 19, `JoinDuplicates.find`, `applying`); build `JoinDuplicates.Timed` from `entry.time/logKind/end`; one helper for closing older running items.
29. OPEN Dead code: `reinvite`, `dropWaitingInvite`, `JoinState.invitation` (heavy work on every render), `JoinCopy.firstName`, `JoinMarks.repeatCount`, `ZoneState.lastSynced` of my own zone, `ZoneMemo` wrapper (use `Set<JoinZone>`).
30. OPEN Decode profiles once per received batch; push local changes only for the affected group.
31. OPEN Move the backup / iCloud gate copy into `JoinCopy`; `isModalInPresentation` instead of a delegate; one `defaults` source for `JoinBackup`.

## Missing tests

Permission error then re-invite (1, 4); "Delete day" with 11 or more items and 11 deletes in one debounce (3); un-ending a sleep (6); non-associative running-end merges (6); joining into an empty log (5); account or environment switch (7); zoneReset, signedOut, switchedAccount; Undo join after a second join, meds kept (13); meta with an unknown `LaborStage` (14); ties differing only in `createdBy` (17); `JoinState` after I leave (18); `fill`/`decode` round trips.

## Open questions

- Should un-ending a sleep or contraction work while shared?
- Should the delete guard ever block a user-initiated bulk delete?
- Should Undo join stay offered after Stop sharing or after a later join?
- Do Development and Production give different user record IDs (decides whether the account fingerprint also catches environment switches)?
- Does CKSyncEngine keep a re-queued save when the earlier save of the same record is in flight? If not, a newer edit can be lost.
- Should `publicPermission = .readWrite` be disclosed in the invite copy? Anyone holding the link can join and write.
- On joining, `confirm` drops my own profile meta (name, settings): intended for a re-join?
