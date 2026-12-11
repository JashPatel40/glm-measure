# Security policy

## Reporting a vulnerability
Do not open a public issue. Report it privately to the repository owner, JashPatel40, through GitHub. No public contact address is published.

Include what you found, how to reproduce it, and the app version. Do not include real keys, customer data or Bluetooth device addresses.

You will get an acknowledgement, and the owner will agree a fix and disclosure timeline with you.

## What counts
- Secrets or signing material committed to the repository
- Anything that exposes stored readings, inspection records or backups to another app or user
- Bluetooth behaviour that could activate the laser or change tool state without an operator action
- Backup or restore paths that could overwrite or destroy records

## What this repository protects
| Item | Rule |
|---|---|
| Signing keys and passwords | Never committed. Builds read them from repository secrets or the owner's environment. |
| Bluetooth device addresses and captures | Stay on the developer's machine. A validator blocks them in commits. |
| Stored readings | Raw values are preserved; restore merges and never replaces. |
| Dependencies | Exact versions pinned; updates arrive as individual, tested pull requests. |

## If a secret is committed
1. Treat it as compromised. Rotate or revoke it first.
2. Remove it from the tree in a pull request.
3. Tell the owner. The value stays in git history; rewriting history needs the owner's approval.
