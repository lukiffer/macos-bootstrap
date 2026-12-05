---
goal: Preempt brew doctor warnings in macos-bootstrap and test the whole bootstrap
status: open
current: 1
created: 2026-12-05T00:26:08.440Z
updated: 2026-12-05T00:32:09.444Z
---
- [r] 1 Module fixes: azure-cli cask, docker runtime menu, displayplacer from core, 1password-cli from cask, autoremove and cleanup, confirm override fix (main thread)
- [ ] 2 Unattended mode and test suite: lint, unit tests, Homebrew package health check, Tart runner, GitHub Actions workflow (waffles:implementer-hard; depends on 1) <!-- agent=ac799469517ae06a0 -->
- [ ] 3 Finish the Homebrew cleanup on this machine (main thread)
  - [x] 3.1 Move azure-cli to the cask, uninstall docker-machine, link the powershell formula, rebuild the aistrike-dev/automation venv that lost python@3.12
  - [ ] 3.2 Upgrade Homebrew packages and remove unused ones (icu4c@77), after the test-suite builder no longer needs brew on this machine
  - [ ] 3.3 Yours: remove the duplicate PowerShell 7.5.0 cask, which installs a pkg that needs your sudo password · Run: brew uninstall --cask powershell · Why: the run has no sudo password; until then an older pwsh stays in /usr/local/bin, behind the Homebrew formula's /opt/homebrew/bin/pwsh on PATH
