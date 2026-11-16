---
description: Draft a Northwind change-request ticket for the current branch. Read-only; prints the draft in chat and changes nothing.
disable-model-invocation: true
argument-hint: "[one-line summary of the change]"
allowed-tools: Read Grep Glob Bash(git diff *) Bash(git log *) Bash(git status *)
disallowed-tools: Write Edit NotebookEdit
---

# Draft a change request

Draft a change-request ticket for this change: $ARGUMENTS

Work read-only. Do not create files, open tickets, push branches, or call any
ticketing tool. Print the draft in chat so the engineer can paste it into the
change system themselves.

## Gather facts

1. Run `git status` and `git log --oneline origin/main..HEAD` to see what is on
   this branch. If `origin/main` does not exist, use the last 10 commits.
2. Run `git diff --stat origin/main...HEAD` and read the most important diffs.
3. Note anything that touches payment flows, cardholder data, authentication,
   network rules, or infrastructure. These raise the risk level.

## Risk level

- **High**: touches the cardholder data environment, authentication, encryption,
  firewall or network rules, or database schema in a payment service.
- **Medium**: changes runtime behavior of a production service outside those areas.
- **Low**: documentation, tests, internal tooling, or config with no production effect.

Changes rated High need a second approver from the security team under
Northwind's PCI DSS change control process.

## Output

Print exactly this template, filled in. Write "unknown" rather than guessing.

```
Title:
Summary:
Risk level: Low / Medium / High, because ...
Systems affected:
Touches cardholder data environment: yes / no / unknown
Implementation steps:
Test evidence:
Rollback plan:
Approvers needed:
```
