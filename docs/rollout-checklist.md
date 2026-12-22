# Rollout checklist

One page. Tick each box before moving to the next phase.

## Before day 1

- [ ] Security, platform and a PCI DSS owner agree on the tiers in `managed-settings/`.
- [ ] Replace synthetic values: org UUID, `*.northwind.example` hosts, AWS account ID.
- [ ] Host `marketplace/` as its own git repo. Every engineer can clone it.
- [ ] Package the policy for MDM: macOS profile, Windows HKLM `Settings` value, Linux file.
- [ ] Package the two hook files for `/opt/northwind/claude-guard/` (see `hooks/README.md`).
- [ ] `bash scripts/test-all.sh` passes, and CI is green.
- [ ] Monitoring stack is up and receives data from one test machine.
- [ ] Confirm no cardholder data is on developer machines or in repos.

## Phase 1: pilot (10 users, week 1)

- [ ] Deploy `pilot.json` to the pilot group.
- [ ] Each user runs `/status` and sees `Enterprise managed settings`.
- [ ] Guardrail test: a test card number in a prompt is blocked on every machine, and one in the output of a failing command is masked.
- [ ] Sessions, cost and tokens show on the dashboard for all 10 users.
- [ ] Collect friction: which deny and ask rules got in the way, and why.
- [ ] **Exit:** no policy bypass found, no guardrail false positive left unexplained.

## Phase 2: team (about 40 users, weeks 2 to 3)

- [ ] Deploy `standard.json`. Windows users are on WSL2.
- [ ] Sandbox runs on every machine (`failIfUnavailable` would stop it otherwise).
- [ ] Network allowlist covers your git host and package registry, nothing else.
- [ ] MCP allowlist has only reviewed servers, by URL or exact command.
- [ ] Bedrock users: merged Bedrock policy deployed (see `bedrock/README.md`), `/status` shows Bedrock and the right region.
- [ ] **Exit:** fewer than one support ticket per user per week, sandbox denials reviewed.

## Phase 3: org (200 users, weeks 3 to 4)

- [ ] Deploy `standard.json` to all engineering groups.
- [ ] Deploy `locked-down.json` to engineers who work on CDE-adjacent repos.
- [ ] Onboarding note sent: what is blocked, why, and where to ask (#platform-ai).
- [ ] Events (tool decisions, hook runs) reach the SIEM.
- [ ] **Exit:** all 200 users active, policy source confirmed fleet-wide, no open security findings.

## Phase 4: steady state (day 30 on)

- [ ] Monthly: review denied and rejected actions, adjust rules, re-run validator.
- [ ] Monthly: raise `requiredMinimumVersion` to a tested release.
- [ ] Pin the marketplace to a reviewed commit SHA.
- [ ] Quarterly: re-read the docs pages in `docs/sources.md` for changed keys.
- [ ] Quarterly: review IAM and remove unused Bedrock access.
