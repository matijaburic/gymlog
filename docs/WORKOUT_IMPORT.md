# Historical workout import (#59)

## First candidate: private text conversion and atomic local import

The first slice is a pure parsing/normalization layer and a store-bound import
plan, with synthetic fixtures only. It is not yet exposed in the app. A
subsequent slice adds the interactive preview, persistent owner-scoped custom
catalog, explicit target confirmation, guarded provider and synchronization
compatibility tests. Do not release this foundation as a complete feature.

A date header must be an explicit Croatian day.month.year or ISO date. A
malformed or missing date cannot inherit the prior workout date. The date is
represented at local noon only to preserve a civil date in existing date-only
history; no actual training time is asserted. Exact normalized catalog names
and aliases match only if unambiguous. Unknown or retired names and unsupported
measurement syntax remain visible for correction.

Examples below are fictional:

```text
14.10.2020.
Bench press 40x8,7,6
Čučanj 40x8 45x7,6.5
Air bike 3x30 s
Bočni plank 1.15 min; 45 s
Farmer's carry 48 kg 30 m; 24 kg 45 s
```

A comma can mean a series separator or a fractional decimal. Explicitly
select the convention for compact legacy repetitions; an unconfirmed
unspaced comma is not guessed. A decimal point with separate semicolon set
separators is unambiguous. The owner's confirmed `1.15 min` denotes 75
seconds; ambiguous `1.5 min` is rejected. Repetition and duration validation
reuse the existing measurement rules. Carry weight represents total explicit
weight; no equipment count, laterality or carry position is invented. Timed
or weighted patterns outside the supported grammar require correction; no
unsupported row is silently omitted. Historical body and fitness assessment
records are not treated as workout exercises.

The CSV preview uses semicolon separation with canonical dates, exercise IDs,
names, individual ordered sets, weight, reps, seconds and distance; empty
measurements are empty cells. Exercise text is quoted and spreadsheet formula
prefixes are neutralized. Source text stays in local preview and private
exercise notes; no network parsing, telemetry or public real data.

An import plan validates each session against the existing strict workout wire
schema. A deterministic SHA-256-derived 128-bit workout ID is based on the
canonical dated measured contents, not exercise aliases or provenance. Set IDs
are unique within each workout. Duplicate rows for an exercise on a date
preserve their recorded order in that session. An identical existing
deterministic ID is acknowledged without a write. A different existing record
on the same date, unresolved sync conflicts, or a tombstoned deterministic ID
blocks the whole batch; the preview must resolve the conflict before retrying.
No existing workout or active draft is overwritten.

The atomic import uses the existing store compare-and-swap transaction with
every affected ID expected absent, bounded to 100 workouts. Newly committed
rows are only local or pending sync. The future UI must capture the exact
access activation and workspace, explicitly confirm the target, revalidate
before/after reads and before committing, invalidate history only for the
same still-active scope, and use the normal scoped sync. A concurrent change
to another workout ID may create a same-date conflict across devices; do not
claim a global uniqueness transaction. The later UI must show potential
duplicates and prevent import into an unrestored cloud account.

No cloud rules, storage version, deployment, release or production data
changes are in this foundational candidate.
