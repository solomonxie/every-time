# Labor page: stage control, catch-up, baby log

Demos: [demo/01-stage-control.html](demo/01-stage-control.html) · [demo/02-baby-log.html](demo/02-baby-log.html) (open in a browser; clock frozen).

## Problems today

- Stage bar: tap = preview, "We're here now" = saved at **now**. No back-dating, no going back, no fixing a stage time (only via the timeline row).
- Missed events can only be added as "now", then edited.
- After birth: one Fed button + Wet/Dirty. No feed type, amount, side, duration, sleep; time is always now.

## 1. Stage control

- Tap any stage → one sheet: **When?** Now / 10 min / 30 min / 1 h ago, ±1/±5 nudge. Skipping ahead fills the skipped stages with the same time.
- Reached stages show their time under the dot; tap → edit time, or **go back** ("Tapped by mistake", "Sent home").
- Time must sit after the previous stage and before the next one, never in the future.
- "What is this stage?" folds inside the sheet; the separate preview mode goes away.
- **+ Add something I missed**: kind (waters, bleeding, plug, rest, contraction, note) + when. Timeline stays sorted.
- Undo toast on every change.

## 2. Baby page (after Born)

| Part | Behavior |
|---|---|
| Header | Day, ‹ › to browse days; counts: feeds, wet/dirty, sleep, bottle ml + breast min |
| Tiles | Feed · Diaper · Sleep, each shows time since last. Sleep turns into **Wake up** while running |
| Feed sheet | Breast (side, minutes, optional timer) · Bottle (formula/pumped, ml presets, ± stepper) · Solids. Pre-filled from last: next side, same amount |
| Diaper sheet | Wet / Dirty / Both / Dry; colour when dirty; red/pale stool → call-pediatrician note, black = meconium note |
| Sleep sheet | Fell asleep + Woke up (Still asleep / time) |
| When | Every sheet: Now / 5 / 15 / 30 min / 1 h ago + nudge |
| Gaps | ≥3 h since last feed (≥4 h between feeds) → striped row "missed one?" → sheet at the gap's middle |
| Day strip | 3 lanes (feed, diaper, sleep) over 24 h; tap empty spot → add there |
| Rows | Tap = edit/delete |

Typical-range line (8–12 feeds, 6+ wet from day 5) is informational only.

## Data (proposed)

`LaborEvent` gains optional fields, old data decodes as before: `end: Date?` (sleep), `side`, `minutes`, `amountMl`, `milk`, `diaper`, `color`. `fed/wet/dirty` stay for stored data and map to Feed (kind unknown) / Diaper. Unit ml/oz in Settings.

## Open

- Mom's postpartum items (bleeding, pain meds, mood) as a second tab?
- Share/export summary for the pediatrician.

## More directions (demo/03–06)

| Demo | Idea | Strength | Cost |
|---|---|---|---|
| 03 time-travel | One-tap chips, no sheets; set "Logging at" once for a whole catch-up run | Fastest for bursts of missed entries | Chips hide detail ("More…") |
| 04 day ring | 24 h ring; tap the clock to backfill | Rhythm and gaps at a glance | Tap precision, less text |
| 05 type it | One line + live preview + history suggestions | Fastest with a keyboard or voice | Parser; surprises need the preview |
| 06 milestones (labor) | Stage derived from milestone rows, each with its own time | No mis-tap bar; backfill any step | Replaces the stage bar |

## Chosen redesign (redesign/ 1, 9–11, 14, 15, 17)

- Tabs Baby / Mom; Baby locked until birth is recorded.
- Tiles: one tap logs (Feed, Diaper, Sleep); details only via edit. Untyped diaper counts as wet.
- History table per tab: filter chips, add / edit / delete.
- Stages (from birth time): chip "Day N · Week W ▾" + one hint card; tiles and table never change.
  - Baby hints: Day 1–3 milk comes in; wk 1–2 birth weight, cord stump; wk 3–6 sleep, 6-week check-up.
  - Mom tiles by stage: d1–3 Bleeding / Meds / Pain; wk 2 Bleeding / Pain / Meds; wk 3+ Pain / Meds / Bleeding, 6-week visit note.
  - No mood tracking (old mood entries still show). Every history has "+" with presets and a free Note (time + text); Baby/Mom notes show in that tab and All, Labor notes in the timeline and All.
- Hints are informational, never block or warn. Checklist strip (16) not adopted.
- Sharing: see SHARING.md.
