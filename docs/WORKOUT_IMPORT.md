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
canonical dated measured contents, not exercise aliases or provenance.
Before the first release, fingerprint v2 encodes every numerical measurement
as a tagged, fixed-width hexadecimal IEEE-754 binary64 value using big-endian
bytes. Whole values and fractional values are identical across native Dart
and JavaScript; missing measurements remain distinct from explicit zero.
The stored workout wire format is unchanged. Set IDs
are unique within each workout. Duplicate rows for an exercise on a date
preserve their recorded order in that session. An identical existing
deterministic ID is acknowledged without a write. A different existing record
on the same date, unresolved sync conflicts, or a tombstoned deterministic ID
blocks the whole batch; the preview must resolve the conflict before retrying.
No existing workout or active draft is overwritten.

The atomic import uses the existing store compare-and-swap transaction with
every affected ID expected absent, bounded to 100 workouts. In addition,
import compares the complete captured scoped history snapshot inside the
same SQLite or IndexedDB write transaction, including other workout IDs,
pending states and tombstones. A stale snapshot rejects the entire batch;
retry requires a fresh conflict preflight. Newly committed
rows are only local or pending sync. The future UI must capture the exact
access activation and workspace, explicitly confirm the target, revalidate
before/after reads and before committing, invalidate history only for the
same still-active scope, and use the normal scoped sync. A concurrent change
to another workout ID may create a same-date conflict across devices; do not
claim a global uniqueness transaction. The later UI must show potential
duplicates and prevent import into an unrestored cloud account.

No cloud rules, storage version, deployment, release or production data
changes are in this foundational candidate.

## Second candidate: private custom catalog and History import screen

The next stage is stacked on the parser foundation. It adds History →
**Uvezi treninge** for the current personal or selected coaching workspace.
The dialog shows the captured destination, lets the user paste the text,
select the comma convention, inspect every dated row and optionally inspect
or explicitly copy the normalized CSV. Rows with ambiguous or missing
values cannot be committed. A user can correct a line, map to an existing
exercise, or explicitly choose a new custom name, measurement profile
and muscle group. The chosen mapping is reused for matching unresolved
rows. The original source row remains in private exercise notes.

The correction syntax is one set per semicolon, with explicit named
measurements when simple legacy syntax is insufficient. Supported names:
`kg`, `reps`, `s` (seconds or mm:ss), `m`, `kmh`, `rpm`, `rest`
(seconds or mm:ss), `assist`, `band` (single token), `bpm`, `kcal`,
`box`, `jump`, `bells`, `side` (unilateral/bilateral) and `position`
(sides/overhead). Only fields applicable to the selected measurement profile
are accepted. For example, `s=30 kmh=12,5 rpm=45 rest=20; s=40 rpm=50`
preserves all actual interval values without inferring missing values.
CSV includes these measurements. More complex, unsupported notation,
diagnostics and KF1 rows remain unresolved until the user corrects or
separately records them. The app does not silently drop unsupported data.

### Immutable actor-scoped catalog

A local-only account stores custom definitions in a separate
`custom-exercise-v1:local-only` namespace. A signed-in actor uses
`custom-exercise-v1:<environment/project/uid key>`, not a client's scope,
so a trainer can reuse the same exercise for all authorized client workspaces.
A verified admitted actor with `syncAccess/{uid}.customExercises == true`
can read/create their private `users/{uid}/customExercises/{nameKey}`
documents. Rules deny unbounded lists, cross-account reads/writes, updates
and deletes. A linked client never reads the trainer catalog. The normalized
name hash is the immutable per-actor document key; the client validates
the complete versioned envelope and the name hash. Rules enforce bounded
structural identity and ownership (they cannot compute the Dart name hash).
A conflicting measurement profile or muscle group for the same normalized
name is rejected, not silently reclassified. Both local and remote creation
are idempotent for the same definition. Signed-in new definitions require
an acknowledged online transaction; previously confirmed definitions are
cached privately for offline use after an admitted catalog confirmation.
An explicit server denial, including a rejected creation request, withdraws
that exact actor's cached admission without deleting immutable definitions.
An earlier in-flight catalog result in the same activation cannot restore
admission after a denial; a fresh positive server confirmation is required. New application
versions must deploy the reviewed default-off rules and enable the capability
for the intended pilot accounts only after owner approval.

Exercise IDs encode version/profile/group/name hash only; workout records
keep their existing exerciseId/exerciseName fields. An authorized linked
history view reconstructs custom metadata solely from the records already
authorized for that particular link, not the trainer's private catalog or
the viewer's personal definitions. Older versions can still display the
saved exercise name in history, but may not support custom selection or
analytics until upgraded. Existing IDs and schemas are unchanged.

### Confirmation and recovery

The modal captures both the selected workout activation and the personal
actor activation. A changed/revoked access hides the entire modal data,
including pasted text, and blocks further writes. Signed-in imports require
a restored history for the selected scope; the local-only path stays
available offline. Confirming runs a preflight conflict check before
registering any new exercises, then confirms each new immutable definition
before the bounded atomic workout insertion. A failure after a definition
is created can leave that definition in the owner's catalog but cannot
partially insert the workout batch, overwrite existing workouts, or write
another workspace. Retry is idempotent. Scope-bound sync then uploads the
new ordinary workout records, applying the existing fractional/advanced
measurement capabilities and coaching permissions. Same-day records
already in the local recovered history are flagged; a simultaneous
different-ID write on another device is not globally date-unique.

Tests use synthetic data only. No production rollout or real import is
part of this candidate.
