# Documentation

Start with [ONBOARDING.md](ONBOARDING.md) if you are new, or [../CONTRIBUTING.md](../CONTRIBUTING.md) for the rules.

## Index
| Folder or file | What it answers |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | How the code is organised and how a reading flows through it |
| [BOSCH_PROTOCOL.md](BOSCH_PROTOCOL.md) | What the tool sends and receives, and what is verified |
| [DATABASE.md](DATABASE.md) | How readings and inspections are stored and updated |
| [MEASUREMENT_MODES.md](MEASUREMENT_MODES.md) | Which measuring modes are supported or still unverified |
| [HARDWARE_TESTING.md](HARDWARE_TESTING.md) | How to validate with a physical tool |
| [DEVICE_AUTHORIZATION.md](DEVICE_AUTHORIZATION.md) | Plan for authorising tablets |
| [KNOWN_ISSUES.md](KNOWN_ISSUES.md) | Limitations and open risks |
| [DECISIONS.md](DECISIONS.md), [adr/](adr/0000-template.md), [ADR 0001: device drivers](adr/0001-device-driver-contract.md) | Why choices were made |
| [GIT_WORKFLOW.md](GIT_WORKFLOW.md) | Branches, commits, pull requests, merging |
| [RELEASE_PROCESS.md](RELEASE_PROCESS.md) | Phases and gates from commit to release, and rollback |
| [PROTECTED_AREAS.md](PROTECTED_AREAS.md) | Files that need extra evidence, and why |
| [DEFINITION_OF_DONE.md](DEFINITION_OF_DONE.md) | Checklists for done |
| [GITHUB_SETTINGS.md](GITHUB_SETTINGS.md) | Settings applied on GitHub, and what the plan allows |
| [evidence/](evidence/TEMPLATE.md) | Verification notes for releases and migrations |

## Rules for these documents
- One source of truth per topic. Link instead of copying.
- Name real files in backticks; `dart run tool/validate_all.dart` warns when a linked or named file does not exist, so documents cannot silently drift (the ERP repository's deployment docs still describe a branch layout it no longer uses).
- Put the date and the evidence a statement rests on next to claims about hardware.
- Permanent documentation lives here. Temporary notes, captures and drafts stay out of git.
