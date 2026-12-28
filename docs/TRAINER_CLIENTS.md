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
