# Trainer/client architecture — Phase 6 proposal

## Initial roster slice

The role belongs to the trainer's verified Firebase UID, not to the client
or an email address. Existing `/users/{uid}/workouts`, `healthRecords`,
local account storage and workout schemas are unchanged. The feature is
default-off via the administrator-owned `syncAccess/{uid}.trainerRoster`
rollout boolean; existing admission is independently required. An eligible
user explicitly opts into trainer mode by creating only the immutable
`trainerProfiles/{uid}` role document (schema 1, ownerUid, role, createdAt).
Rules reject any foreign UID and any extra privilege fields. The pilot
capability is a rollout control, not a per-trainer approval requirement.
Personal workouts continue to use their existing owner path and scope.

A coaching subject is a private `trainerProfiles/{uid}/clients/{clientId}`
document. `clientId` is a secure random 128-bit identifier, not email or
Firebase UID. The schema contains trainerUid, id, name, optional contact
and notes, archived, revision, createdAt and updatedAt. No account link or
shared access exists in this slice. Text must be canonical nonempty Unicode text (trim-equivalent boundary
validation, allowing interior whitespace and multiline notes); absent optional
fields are null. Unknown envelopes fail closed. Exact
revision compare-and-swap transactions prevent blind concurrent overwrite;
an identical retry of a previously committed proposal is acknowledged.
Archive/restore is reversible, with no physical delete. Reads are paged
at 50 and require server responses; no roster collection is read until
the trainer opens Klijenti. The SDK persistent cache is disabled and no
client profile is written to the personal database; successful server reads
may still refresh the SDK in-memory cache. The entire roster/form is scoped to an active verified
account activation; changing or losing account access hides it. In this
slice roster availability and mutations require an online server; personal
offline behavior stays unchanged. A failed operation must never claim
success. No new claims, indexes, functions or paid resources.

## Following slices (not implemented)

- New Auth registration with explicit role choice; verify email and preserve
  requested role for the verified account rather than assigning privileges
  to an email or device. Decide separately when general admission opens.
- Introduce stable client workload namespaces disjoint from personal data,
  with explicit selector in all screens including draft and prefill.
  Preserve author identity; write new scoped records only. Use separate
  local scope keys (environment, project, trainer UID, client ID) and
  durable revision/intent model. Partition recovery and reject late writes
  after account or client transitions. Review exact schema/rules before
  adopting workout/health models. Avoid role-wide reads and data copying.
- Linking: use an unguessable cryptographic token (at least 128 bits), strict
  expiry, one-time consumption, authenticated verified account, explicit
  consent and atomic claim. Trainer must never assign another person's UID
  or read account lists. No matching by email/name, no silent merging.
  Consider mutual confirmation and separate relationship ACL documents.
  Existing client profile ID and training record IDs stay stable.
- Confirm durable coaching-history access/ownership on revocation and
  archived client export, separate trainer-private notes from shared
  records, and reject multi-account/replayed/revoked claims. A client
  accessing their own shared history must not give their trainer access to
  unrelated personal history. Plan support for multiple relationships
  without granting privileges by trainer role alone.
- Verify that rules-only transactional pairing is sufficient on Spark
  before selecting it. Otherwise obtain separate approval for a trusted
  backend and any paid plan. No insecure workaround.

## Rollout

Independent review, emulator adversarial tests and Android/Web validation
first. Deploy proposed rules separately only with approval; keep gate
absent/false. Use synthetic eligible verified accounts and check isolation,
enrollment, concurrent updates, retries, archive/restore and denial on
revocation. Upgrade clients before enabling the pilot capability. Keep all
real client details and contact data private. Stop new roster access by
disabling the gate; never delete existing profiles or modify personal
workouts on rollback. No new APK, release, rule deployment or actual client
creation is authorized by this design.

## Phase 6B candidate — unlinked coaching workspaces (#51)

This is the next reviewable slice on the Phase 6A branch, not yet deployed.
A trainer selects an active client from Klijenti, or explicitly returns to
Moji treninzi. A persistent visible banner identifies the selected subject.
The authenticated actor remains the trainer's actual UID. Changing subject
drains the current draft using the existing transition barrier; a failed
draft save blocks the switch instead of discarding it. Each selection is a
new activation with its own local store, provider key and bound backend.
The personal account access remains unchanged, and personal account
sign-out drains the currently selected subject. Personal sync resumes when
returning to the personal workspace.

### Identity, storage and authorization

- Subject identity is the tuple (trainer UID, private roster client ID)
  and is not an Auth user. The stable roster client ID is preserved. Store
  keys are JSON arrays `[environment, project, trainerUid, "coaching-v1",
  clientId]`; health uses the existing disjoint `health-v1:` prefix.
  These cannot collide with personal three-element account keys, local-only
  keys, a different client, different actor, environment or project. No
  local store schema upgrade or migration of existing personal rows.
- Separate rollout flag `syncAccess/{uid}.coachingWorkspace` is default
  off, in addition to verified email, admitted account, roster capability,
  exact trainer role and active client. This flag controls the pilot slice,
  not manual trainer-role approval. Opening a workspace runs a server-only
  transaction reading those documents and creating a stable subject ACL
  document only if absent.
- Private contact and notes stay in
  `trainerProfiles/{trainerUid}/clients/{clientId}`; shareable workout
  and health history resides under
  `trainerProfiles/{trainerUid}/coachingSubjects/{clientId}/workouts` and
  `healthRecords`. The unlinked subject ACL includes schemaVersion=1,
  trainerUid, clientId, state=unlinked, linkedUid=null, createdAt. It is
  immutable within this slice, no listing, no delete and no client-controlled
  link. Old trainer readers fail closed on a non-unlinked ACL. A subject
  cannot exist through a client write unless the exact owned active roster
  client exists and both pilot flags allow it. Archiving the roster client
  pauses subject reads/writes; restoring reopens the unchanged history.
- The scoped adapter binds subject path to the exact authenticated trainer
  UID; no personal path fallback. Existing wire versions and validation
  (fractional and advanced sets, edit/deletion tombstones, health units)
  are reused under the new isolated paths. At this stage the wire ownerUid
  is the original authenticated trainer/author, and the subject is in the
  path, not encoded as a fake account. Later client linking must preserve
  that original UID, explicitly model author and actor for mixed-author
  history, and evolve the reader/ACL; do not rewrite old ownerUid, record IDs
  or historical measurement bytes. The current reader must not interpret a
  linked subject as an unlinked trainer workspace.
- Rule creation/update branches dispatch by exact wire version to stay
  within Firestore's expression limit; personal rules are untouched.
  Physical document deletion remains forbidden. Strict archive/revocation
  rules deny stale client writes. Subject permission errors invalidate only
  that workspace, showing a generic unavailable state until the trainer
  deliberately returns to personal or reopens an authorized client.

### Offline and future linked subjects

A trainer must open or reopen a coaching workspace online through the
live authorization transaction. While an authorized unlinked workspace
is open, local draft and pending workout/health intents survive network
failure; sync retries within that subject. If the account refresh becomes
offline/unavailable, the coaching activation is closed and must be
explicitly re-opened online; personal local-only/offline behavior remains
unchanged. Unsynced records remain durable in their own namespace. Revoking
a remote flag and archiving immediately prevent subsequent server access;
an already displayed unlinked local view is not a guarantee of instantaneous
remote revocation. No online-only shared client data or invitations are
introduced here. For subsequent linking, require a fresh authorized reader
and an explicit shared-data access/retention policy, including earlier
offline copies and existing unlinked pending writes. Do not promise
retroactive erasure from a trainer's previously authorized device.

### Verification and rollout

Rules emulator: two trainers/two client IDs, equal workout IDs across
personal and coaching paths, all actual measurements (fractional, advanced,
health and KF1), exact edit/revision/tombstone semantics, no cross-trainer
or collection-group access, archived/gated/linked-old-reader denial.
Flutter: actual compact entry, subject switch, independent draft and
prefill/history/health, loss of subject access without personal fallback,
account switch. Review exact diff and validate Web and Android-compatible
Flutter tests. No production rules, flags, signup, linking, real clients,
signed APK or release without explicit approval.

A retired scope stops displaying protected data and making remote calls
immediately. Accepted draft edits still drain to the exact original local
scope; reopening that scope waits for the drain. A storage failure blocks
reopening with a retry message, not an overwrite or deletion. Explicit
server access denial when reopening the active subject revokes that subject;
denial of another client leaves the existing authorized subject unchanged.

While an accepted local save is outstanding or failed after retirement, the
trainer sees an account-scoped generic save warning on every tab, even
after selecting personal workouts. Other signed-in actors see no such
warning. Retry uses only the original local store. Reopening the exact
subject performs its local drain before fetching live server authorization.

## Phase 6C candidate – verified registration (#53)

Email/password account creation in Profile offers personal or trainer role
selection. Auth creates the account and verification is sent for that exact
UID; if sending fails, the account exists and the user may deliberately
resend verification. A device-local preference stores only the requested
role, keyed by environment, project and returned UID (not email). No raw
passwords or contact details are persisted by this preference. Creation uses
the existing deliberate account transition and waits for accepted local
draft writes; local-only history is not copied into a new account implicitly.

This slice does not change any Firestore rules or admission. A new account
must still verify email and be admitted to the closed pilot. Selecting
trainer simply requests the existing gated self-role operation when that
exact account has trainerRoster access; the role is never a grant of access
to other accounts. If the device preference is unavailable, the ordinary
manual opt-in remains available. No account is created in production for
testing. Separate consent-based linking comes next.

## Phase 6D candidate — consent-based account linking (#54)

A client need not register. A trainer may create a private profile and record
workouts indefinitely. The trainer can later request a connection code for
that existing stable subject. The code is cryptographically random (128
bits), expires after one hour, is displayed only in the current trainer
panel, and is never automatically sent or persisted by the app. The trainer
can cancel the displayed code. A second outstanding code cannot replace an
already linked subject. The recipient signs in to their own verified and
admitted account, enters the code, previews it, and deliberately confirms.

A distinct administrator-controlled, default-off `syncAccess/{uid}.coachingLink`
capability gates the feature for both participants. The closed pilot and
verified email requirements remain in place. No role grants cross-account
access. No identity matching by email, name or contact. The global
`coachingInvites/{token}` documents cannot be listed or physically deleted
by clients. Possession of an unexpired open token authorizes only preview
of its minimal metadata, not client names, roster contacts, notes or
history. Invitation creation and claim are live server transactions. Rules
validate the exact three mutually dependent writes using before/after
document state: consume the exact token, promote the stable unlinked
subject to schema 2 with immutable linked UID and original creation date,
and create the exact claimant's immutable
`users/{uid}/coachingMemberships/{token}` receipt. Replay, partial writes,
foreign UID, different subject, expiry, cancellation and closed capability
fail. An existing exact receipt confirms an ambiguous retry without
claiming again.

The linked client sees a separate read-only Profile view of the trainer-
authored history, previous results/progress, measurements and fitness
tests. Existing recorded units, dates, fractional reps, gaps and record
originals remain intact. Private roster contacts/notes stay private.
Personal workouts/measurements still use their original namespace; neither
party can access the other's personal history by choosing a trainer role
or linking. The trainer continues logging for an active linked subject
using the existing stable local key and nested paths. Current wire
`ownerUid` remains the original trainer/author, not the linked client's
UID. No new mixed-author shared edits are introduced; those need an
explicit immutable author/actor model. The client can still log personal
workouts separately.

Shared client reads are server-only (no durable client cache, no local
repository or sync queue) and scoped to the exact link receipt and current
auth activation. The viewer clears data on account switch, close, app
backgrounding, unavailable capability or failed refresh; reload requires
live server authorization. It is not a permanent live listener or a promise
of instantaneous UI removal when the connection drops. Explicit
client-confirmed revocation transitions the ACL once to revoked. The
client retains authorized previously synced history; subsequent trainer
reads/writes are denied even if the trainer still has an old activation.
Unsent trainer drafts remain in the trainer's isolated local namespace and
cannot upload after revocation. Retroactive deletion of earlier authorized
local trainer copies cannot be guaranteed. Older trainers must not reopen
schema-2 ACLs using an unlinked reader; compatible readers must be shipped
before enabling links. No rules/gates, actual invitations, client records,
APK or paid resources are authorized by the candidate.

Trainer link status is fetched only on explicit request from the client
row. The trainer may read the revoked ACL's minimal status metadata for
that existing own profile, but not any revoked workout or health records.

Client revocation is reachable directly from the immutable membership even
when workout/health history is unavailable. A successful revocation result
is shown independently of history refresh; previously recorded history can
be viewed again when the server read recovers.
