# Backup

All user data is small Codable JSON in UserDefaults (`@Stored`), plus plain `@AppStorage` values (Bool, number, String). Backed up = every key with prefix
`world.` `calendar.` `timers.` `sleep.` `tools.` `app.` `boards.` `care.` (`BackupSnapshot.keyPrefixes`; board cards live in Reminders, only board settings here) — new keys travel automatically.
Except `BackupSnapshot.deviceKeys` (running nap, its system alarm id, Health asked, live timers): never saved, restored or cleared.
Same for `<key>.corrupt` (bytes `StoreCodec` set aside because they no longer decode).

## Tiers

| Tier | Where | When | Retention |
|---|---|---|---|
| 1. This iPhone (`LocalBackups`) | app Documents → Files → On My iPhone → Every Time | app-background, max hourly, only if changed; before every import/restore | `BackupRetention` |
| 2. iCloud Drive (`CloudDrive`, `AutoBackup`) | `iCloud.com.example.everytime/Documents` → Files → iCloud Drive → Every Time | one switch, on by default; flip-on at once; foreground/background, max hourly, only if changed; "Back up now" | `BackupRetention` |

- Retention (`BackupRetention`): all from the last 48 h, newest per day for 7 days, newest per month for 93 days, always the newest 3; foreign files never touched.
- Every save is its own timestamped file — nothing overwrites an earlier backup.
- Writes verified by reading back before pruning; iCloud writes/deletes go through `NSFileCoordinator`.
- Change gate = SHA-256 of the snapshot entries, recorded only after a verified write. Empty snapshots never written.
- `CloudDriveStatus`: entitlement (embedded.mobileprovision) checked before `ubiquityIdentityToken`.
- `FirstRunRestore`: no user content (items in `countedKeys` lists; settings and tab pins don't count) + flag unset → newest iCloud archive with user content applied silently, once. Flag also set when local content exists or iCloud holds no archive. iCloud uploads wait for content until then.
- Browse: Settings → iCloud Drive / Copies on this iPhone → list with per-backup counts → detail (counts vs now, restore, share).
- Restore/import (`BackupRestore`): current data saved to tier 1 first; aborts if that fails. Notifications, widget and watch refreshed after.

## Known limits

- Two iPhones on one Apple ID write to the same folder; the newest file wins on reinstall.
- Changes made less than an hour after the last backup wait for the next foreground/background.

## Format

```
20260925140233Z-auto-every-time.zip           automatic (tier 1 + 2), UTC
20260925140233Z-before-import-every-time.zip  before an import/restore (tier 1), UTC
20260925-daily-every-time.zip                 export, and older automatic copies (local day)
└── snapshot.json   {version, createdAt, appVersion, entries: {key: <embedded JSON>}, settings: {key: <plain value>}}
```

Older names without `Z` are local time; ordering and retention use the parsed instant. Store-only zip (`ZipArchive`). Decoding is hand-written; newer versions and empty snapshots are refused.

## Restore

Replaces the `@Stored` keys (absent keys revert to defaults) and writes the carried settings in their native type;
plain values the backup lacks (older files have no `settings`) are kept. `@AppStorage` views refresh themselves.
Deviation from "restore creates a new dataset": there is no database to swap, so the before-import zip is the undo.

## Signing

iCloud needs a paid team and the container registered in Xcode; free-team builds show "isn't signed for iCloud".
