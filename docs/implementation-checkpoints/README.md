# Implementation Checkpoints

Each checkpoint is a resumable implementation record for agentic and human work.
Create a new numbered checkpoint whenever implementation work changes behavior,
adds/removes a package surface, or reaches a meaningful test milestone.

## Required checkpoint format

Use `NNN-short-name.md` and include:

1. **Status** — implementation stage and date.
2. **Goal** — the user outcome this work was meant to provide.
3. **Decisions** — confirmed scope and architecture decisions.
4. **Changed files** — implementation and documentation files, with purpose.
5. **Implemented behavior** — concise, observable behavior that exists now.
6. **Not implemented** — explicitly excluded or unfinished behavior.
7. **Safety model** — backup, preview, apply, confirmation, and rollback behavior.
8. **Known risks** — defects, limits, or compatibility concerns.
9. **Validation** — commands/test evidence actually run.
10. **Resume point** — the next concrete task and the files to inspect/edit.
11. **Documentation updates** — all docs that must accompany the work.

## Editing rule

Never describe implementation only in chat. For every implementation change:

- update the relevant checkpoint,
- update the project/feature documentation,
- add or update tests for behavior changed,
- leave a precise Resume point for the next agent.

## Index

- [001 — Unified Networks/VLAN POC](001-unified-networks-vlan-poc.md)

The 001 checkpoint is the first hardware-tested milestone; remaining VLAN modes
and firewall/Wi-Fi behavior require separate test checkpoints.
