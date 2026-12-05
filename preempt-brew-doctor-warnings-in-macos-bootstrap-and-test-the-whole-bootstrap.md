---
goal: Preempt brew doctor warnings in macos-bootstrap and test the whole bootstrap
status: open
current: 2
created: 2026-12-05T00:26:08.440Z
updated: 2026-12-05T00:57:48.837Z
---
- [x] 1 Module fixes: azure-cli cask, docker runtime menu, displayplacer from core, 1password-cli from cask, autoremove and cleanup, confirm override fix (main thread) · Note: on a Mac that already has packages, the new `brew autoremove` in modules/homebrew can remove a Homebrew Python that a virtualenv outside Homebrew uses (on this machine it removed python@3.13 and broke 1 venv); kept it as you approved over dropping it, because on a new Mac nothing depends on it yet; to switch: delete the `brew autoremove` line in modules/homebrew/install.sh
- [r] 2 Unattended mode and test suite: lint, unit tests, Homebrew package health check, Tart runner, GitHub Actions workflow (waffles:implementer-hard; depends on 1)
- [ ] 3 Finish the Homebrew cleanup on this machine (main thread)
  - [x] 3.1 Move azure-cli to the cask, uninstall docker-machine, link the powershell formula, rebuild the aistrike-dev/automation venv that lost python@3.12
  - [x] 3.2 Upgrade Homebrew packages and remove unused ones (icu4c@77), after the test-suite builder no longer needs brew on this machine · Note: brew autoremove also removed ruby (vim no longer needs it) and python@3.13 (which broke the venv in /Volumes/Data/Code/.tmp/isri-import); chose to reinstall ruby 4.0 as a requested package over leaving macOS's Ruby 2.6 on PATH, because you chose to link Homebrew's ruby; rebuilt the isri-import venv on uv-managed Python 3.13 with the same package versions; to switch: brew uninstall ruby
  - [ ] 3.3 Yours: remove the duplicate PowerShell 7.5.0 cask, which installs a pkg that needs your sudo password · Run: brew uninstall --cask powershell · Why: the run has no sudo password; until then an older pwsh stays in /usr/local/bin, behind the Homebrew formula's /opt/homebrew/bin/pwsh on PATH
