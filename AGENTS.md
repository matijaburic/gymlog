# GymLog development guidelines

- Work only in this repository. Branch from `main` and submit focused pull requests.
  This guidance applies exclusively to `matijaburic/gymlog`. Leave ETK Football untouched.
- Keep code, comments and documentation in English. Use Croatian for all
  user-facing text, including tooltips and accessibility labels.
- Use stable Flutter and commit `pubspec.lock`. Keep Android and web working.
  Preserve the Android application ID `com.matijaburic.gymlog`.
- Organize changes under the relevant directory in `lib/features/`. Keep
  routing and themes in `lib/app/`, use Riverpod for state and GoRouter for
  navigation. Keep Firebase dependencies behind injectable interfaces.
- Preserve dark-by-default and light themes, generous touch targets, narrow
  phone layouts and responsive web views. Exercise the app through its normal
  entry point in addition to writing tests.
- This is a public repository. Never commit credentials, signing material,
  personal workout data, user exports or Firebase configuration. Review
  staged changes and artifacts. Never commit other sensitive information.
- Use empty states until actual data is available. Scope each feature or
  follow-up to its own GitHub issue.
- Run `flutter pub get --enforce-lockfile`, `dart format --output=none --set-exit-if-changed lib test`,
  `flutter analyze --no-pub` and `flutter test --no-pub` before submitting app changes. Build affected platforms locally where possible
  and report verification gaps. For documentation-only changes, check the diff
  for whitespace errors and verify links and consistency.
- Keep the APK and web workflows separate and manual. Avoid unnecessary runs.
  Never add automatic deployment or publishing.

## Project documentation and task preparation

- Maintain this file for mandatory rules, [Project Context](docs/PROJECT_CONTEXT.md)
  for architecture, requirements, decisions and preferences, and the
  [Roadmap](docs/ROADMAP.md) for merged work, current status and planned features.
  Every implementation PR must include the relevant documentation updates.
  Include them in the same PR to avoid standalone tasks and extra usage.
  Keep the roadmap current with the development phase, completed features,
  unresolved issues, pending approvals and the recommended next task. Record
  approved decisions in the project context. Describe the actual merged state
  and clearly mark pending work and plans. Update status as changes merge.
- Review the repository and project documentation before preparing a task.
  Prepare requirements directly for simple, unambiguous work. For complex work,
  delegate requirements preparation to ChatGPT and include all relevant project
  context. When delegating to a new ChatGPT conversation, include the repository
  link, current phase, relevant documentation, open PRs and latest approved
  requirements. Provide enough context to resume without previous conversation
  history. Preserve existing behavior and approved decisions. Ask the owner
  before making significant functional or design decisions.
- Track each development task in a GitHub issue and link it from the pull
  request. Communicate with the owner in Croatian. Write technical requirements
  and project documentation in English.

## Model and reasoning selection

Prefer Sol to conserve shared usage limits. Use Astra selectively when task
complexity justifies it. Report when model or reasoning selection is unavailable.

| Task | ChatGPT | Codex |
| --- | --- | --- |
| Trivial changes | Not required | Sol Low |
| Simple features | Instant or Dot | Sol Medium |
| Complex features | Sol High | Sol High |
| Architecture and algorithms | Sol High | Sol High |
| Security and data migrations | Sol High | High or Extra High |
| Difficult unresolved bugs | High or Extra High | High or Extra High |

## Implementation and review

- Submit complete technical requirements to Codex in English. Monitor progress
  and share direct links to the task and pull request.
- Review the implementation against the original requirements and verify the
  relevant automated tests and static analysis. Request targeted corrections as
  needed and an independent review for critical or complex changes.
- Avoid unnecessary builds, duplicate tasks and repeated review cycles.
  Escalate unresolved problems to the owner.

## Owner approval

Obtain explicit owner approval before merging pull requests, publishing
releases, deploying applications, creating paid cloud resources, removing
existing functionality, or significantly changing approved architecture or
visual identity.
