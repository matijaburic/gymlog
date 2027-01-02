# Explicit personal workout sharing (#84 candidate)

Personal workouts remain canonical under `users/{ownerUid}/workouts/{id}`.
Linking an existing trainer does not automatically disclose them. On a successful
personal workout completion the user may share with their chosen linked trainer
or leave the workout private. History offers individual or bulk selection, with
existing shares checked and the ability to withdraw them. A completed workout is
saved independently of sharing: offline or rejected sharing is not reported as
successful, and may be confirmed later from History. There is no automatic
background retry or default disclosure. A user who is also a trainer can share
only their own personal workouts, never another client's history.

## Authorization and storage

A share uses two create-only metadata documents in one transaction:

- `users/{ownerUid}/workouts/{workoutId}/trainerShares/{trainerUid}`
- `trainerProfiles/{trainerUid}/coachingSubjects/{clientId}/personalWorkoutShares/{workoutId}`

Both carry the same exact owner/trainer/subject/invite/workout identity and
server timestamp. Rules require an active verified trainer and linked subject,
admission and both default-off `personalWorkoutSharing` capabilities. Both
writes require the reciprocal `getAfter` identity and an existing completed
personal record, not a tombstone. Only the authenticated personal owner may
create or remove the pair, with no updates or unilateral coach writes. A share
is a grant to read that specific canonical workout document, including its
notes and existing edit envelope; trainers cannot enumerate personal workouts,
read personal measurements, or write grants or personal results. Another
relationship has no access; revocation, archiving or capability withdrawal
stops trainer reads immediately on the server. Withdraw a share without deleting
the personal workout. The existing personal edit/delete semantics stay intact;
sharing does not create independent divergent measurement copies. Trainer views
show the current decoded actual result and skip canonical deletion tombstones.

Each canonical workout has at most one active share per trainer UID, bound to
one exact roster profile and invite. Sharing to a second profile owned by that
same trainer fails rather than silently retargeting the existing grant.
Acknowledged retries are idempotent. Batch history sharing applies each record
as its own atomic pair; partial completion is reported and the user may reload
confirmed state. The adapter checks the confirmed current personal session
against the chosen local completed data before granting access. No real data is
needed for review or tests. No indexes, new billed services or Functions.

## Presentation and compatibility

Trainer History, Progress and the read-only previous result panel fetch the explicit share index and canonical
records from the server with the current access activation; no foreign shared
personal data enters trainer local persistence, editable coaching history,
assignment completion, sync/upload or feedback. The view uses a namespaced
identity while preserving the original dates and values. Repeated grants do not
duplicate analytics; if exact matching history already occupies the same
original ID, do not count it twice. Separate nonidentical records remain
distinct. Custom exercise metadata is reconstructed from authorized results.
Read the index again after pagination to detect sharing changes before display.
Refresh the view on re-entry/resume or deliberately, and clear shared values
on account/scope/background transition. If server access fails, own existing
coaching history remains available and progress indicates missing shared rows.
No physical revocation can retract data that was already legitimately read.

Existing personal and coaching wire schemas do not change; older builds ignore
new grant documents and cannot view the new shares in the trainer UI. Deploy
reviewed Rules, then upgraded Android/Web readers and pilot capabilities for
specific admitted accounts only. No production mutations or real history import
until owner approval. Separate final review of authorization and synthetic
Android/native and actual Chrome/Firebase round trip before rollout.

## Focused review corrections (P85-01 through P85-03)

The user may view their own immutable relationship receipts and own share
metadata even if the personal sharing capability or relationship was revoked.
Withdrawal requires verified ownership of the exact paired grant, not current
creation eligibility. UI distinguishes creation from withdrawal: disabled or
revoked targets cannot acquire new grants, but selected existing grants can be
withdrawn. A new workout completion rechecks the sole relationship before
claiming a private result; when already shared it offers a separate explicit
withdrawal. With multiple or unconfirmed relationships, closing the dialog
means declining new sharing, not asserting global privacy. For multiple trainers,
the account owner confirms the exact original invitation code and a recognizable
name before new sharing. The label is stored under the owner's private
`personalShareLabels/{inviteId}` document, never grants access, and is not shared
with trainers. Existing grants can always be withdrawn even without a label.
The open Progress picker consumes the live access-scoped catalog and masks it
on background/account retirement; invalidating shared history removes shared-only
exercise names even while the modal is open. None of these corrections changes
the personal workout wire schema or canonical data.
