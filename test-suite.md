---
goal: Test suite for the whole bootstrap process (Tart locally, GitHub Actions in CI)
status: open
current: 4.1
created: 2026-12-04T19:00:00Z
updated: 2026-12-04T21:00:00Z
---
- [x] 1 Unattended mode
  - [x] 1.1 bootstrap.sh overrides, env file, state dir, module errexit
  - [x] 1.2 init.sh overrides for repository, ref, path, and updates
  - [x] 1.3 Modules: helpers for every brew install, errexit-safe, dotfile links, prompt overrides
- [x] 2 Static checks
  - [x] 2.1 Lint: pre-commit hook revisions, shellcheck on every script, Makefile
  - [x] 2.2 Homebrew package health check
- [x] 3 Unit tests with bats-core under /bin/bash 3.2
- [ ] 4 End-to-end run
  - [ ] 4.1 Test profile, dotfile fixtures, run and verify scripts
  - [ ] 4.2 Tart script and a passing local Tart run
  - [ ] 4.3 GitHub Actions workflows, green on the pull request
- [ ] 5 README: unattended mode and Testing
