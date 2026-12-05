# System Bootstrap Script for macOS

The goal of this project is to make it simple to restore your workflow from a base install of macOS.

Using this tool makes it easy to:
- Uninstall most bloatware included in macOS
- Install the Homebrew packages you need
- Install alternative shells (such as ZSH and Bash 5)
- Configure syncing your dotfiles
- Install applications
- Set user preferences

This tool uses [modules](./modules) to perform the above actions. These are all native bash scripts and rely only on
dependencies included in macOS or installed by a core module (e.g. Homebrew).

## Usage

```bash
bash -c "$(curl -sL https://raw.githubusercontent.com/lukiffer/macos-bootstrap/main/init.sh)"
```

The [`init.sh`](./init.sh) script will install macOS Command Line Tools (if they're not already installed), then clone
this repository to `~/.macos-bootstrap` and run [`bootstrap.sh`](./bootstrap.sh).

### Module Selection

By default, the bootstrap script will run through all modules in the prescribed order, providing a description of what
actions the module will perform and prompting you whether or not you want to execute the module.

After each module has run, it will drop a mutex file named `.macosbs-mutex--<module_name>` in the repository root
directory (`~/.macos-bootstrap`). The file says whether the module ran (`ran`) or you opted out (`opted-out`). You can
`touch` a file of the same name to skip/ignore a specific module. When a module fails, the bootstrap stops and names the
module; it writes no mutex file for it, so running the bootstrap again continues from that module.

If you want to re-run a module, simply remove the mutex file – but be careful, not all modules are setup to gracefully
handle duplicate runs.

### Unattended mode

Environment variables can answer every prompt, so a run needs no input. Set them in the environment, or put them in an
env file, a shell script of `NAME=value` lines. A `MACOSBS__` variable that is already set in the environment wins over
the same variable in the file, so `MACOSBS__RUN_XCODE=true ./bootstrap.sh` runs the Xcode module whatever the file says.

The file is the one that `MACOSBS__ENV_FILE` names, or else `.macos-bootstrap.env` in the repository
(`~/.macos-bootstrap/.macos-bootstrap.env`). On a first run, keep the file outside `~/.macos-bootstrap` and name it with
`MACOSBS__ENV_FILE`: `init.sh` clones into `~/.macos-bootstrap`, and `git clone` fails when that directory already has
files in it.

```bash
# ~/macos-bootstrap.env
MACOSBS__RUN_ALL=true
MACOSBS__RUN_XCODE=false
MACOSBS__USE_ICLOUD_DOTFILES=true
MACOSBS__DOCKER_RUNTIME=colima
```

```bash
MACOSBS__ENV_FILE=~/macos-bootstrap.env bash -c "$(curl -sL https://raw.githubusercontent.com/lukiffer/macos-bootstrap/main/init.sh)"
```

| Variable | Values | Answers |
| --- | --- | --- |
| `MACOSBS__RUN_<MODULE>` | `true`, `false` | Whether to run the module. `<MODULE>` is the module name in upper case with `_` for `-`, e.g. `MACOSBS__RUN_AWS_CLI`. |
| `MACOSBS__RUN_ALL` | `true`, `false` | Whether to run each module that has no `MACOSBS__RUN_<MODULE>`. |
| `MACOSBS__DOTFILES_BASE_PATH` | a path | The directory that holds your dotfiles; the dotfile modules link to it. |
| `MACOSBS__USE_ICLOUD_DOTFILES` | `true`, `false` | Whether the dotfiles are in iCloud Drive (`false`: they stay in your home directory). Not used with `MACOSBS__DOTFILES_BASE_PATH`. |
| `MACOSBS__HOMEBREW_NONINTERACTIVE` | `true` | The Homebrew installer's "Press RETURN to continue". |
| `MACOSBS__UPGRADE_HOMEBREW_PACKAGES` | `true`, `false` | Whether the homebrew module upgrades the installed packages. |
| `MACOSBS__ZSH_CHANGE_SHELL` | `false` | Keeps the Oh My Zsh installer from changing your login shell (which asks for your password). |
| `MACOSBS__DOCKER_RUNTIME` | `colima`, `docker-desktop`, `none` | The container runtime that the docker module installs. |
| `MACOSBS__HOMEBREW_ASK` | `true` | Keeps Homebrew's confirmation prompt for `brew install`. By default the bootstrap sets `HOMEBREW_NO_ASK=1`, because you already chose to run the module. |
| `MACOSBS__ENV_FILE` | a path | The env file to load. Set it in the environment. |
| `MACOSBS__STATE_PATH` | a path | Where the mutex files go (default `~/.macos-bootstrap`). It can be set in the env file. |

A value other than the ones listed stops the bootstrap with an error. The modules that install Mac App Store apps
(`mas install`) need you to be signed in to the App Store.

`init.sh` takes these:

| Variable | Default | Effect |
| --- | --- | --- |
| `MACOSBS__REPOSITORY_URL` | this repository on GitHub | What to clone: a URL, a `file://` URL, or a local path (e.g. your fork). |
| `MACOSBS__REPOSITORY_REF` | `main` | The branch, tag, or commit to check out. |
| `MACOSBS__REPOSITORY_PATH` | `~/.macos-bootstrap` | Where to clone it. An existing clone there is used as it is. |
| `MACOSBS__SKIP_UPDATES` | unset | `true` skips installing macOS updates. |

## Testing

Each part of the test suite runs with one command, locally and in CI:

| Command | What it does | Needs |
| --- | --- | --- |
| `make lint` | ShellCheck on every script, then the [pre-commit](https://pre-commit.com) hooks. | `shellcheck`, `pre-commit` |
| `make unit` | Unit tests with [bats-core](https://github.com/bats-core/bats-core) (`test/unit/`). On macOS they run with `/bin/bash` 3.2, the bash that runs the bootstrap on a new Mac. Without `bats` on the PATH, it downloads bats-core to `test/.cache/`. | `git` |
| `make packages` | Checks every Homebrew package the modules install against Homebrew's API: it fails on a missing, deprecated, disabled, renamed, or alias name, a formula that is really a cask (or the reverse), a package from a tap that is not installed with `install_homebrew_tap_package`, and on a `brew install`, `brew tap`, or `brew trust` in a module. Runs on macOS and Linux. | `curl`, `jq` |
| `make e2e-tart` | Runs the whole process, from `init.sh`, in a new macOS virtual machine, then verifies it (see below). | A Mac with Apple Silicon, about 100 GB of free disk |
| `make test` | `lint`, `unit`, and `packages`. | |

Modules install Homebrew packages only through the helpers in [`modules/@utils/utils.sh`](./modules/@utils/utils.sh)
(`install_homebrew_package`, `install_homebrew_cask`, `install_homebrew_tap_package`), so that `make packages` sees
every package.

### End-to-end run

[`test/e2e/run.sh`](./test/e2e/run.sh) runs `init.sh` on the machine it runs on, with no input, against a copy of
this repository. The test profile [`test/e2e/profile.env`](./test/e2e/profile.env) answers every prompt, and the
dotfile modules link to a copy of [`test/e2e/fixtures/dotfiles`](./test/e2e/fixtures/dotfiles). The profile runs
every module except the 8 that install Mac App Store apps (`xcode`, `kaleidoscope`, `integrity-pro`,
`microsoft-remote-desktop`, `synalyze-it-pro`, `menubar-clock`, `magnet`, `slack`), which need a signed-in Apple ID.
It runs `init.sh` the way this README does, as `bash -c "$(cat init.sh)"`. Before it starts, it creates a placeholder
app for each of GarageBand, Keynote, Numbers, Pages, and iMovie that the machine lacks (a new Mac and a CI runner have
none), so that the check of `macos-remove-builtin-apps` sees a removal. Then [`test/e2e/verify.sh`](./test/e2e/verify.sh)
checks the end state of each module that ran, and `brew doctor`: on a machine that had no Homebrew formulae before the
run, every warning fails, except the one about macOS's own root certificates in `/etc/ssl/cert.pem`, which no module
changes; on one that had some, a warning fails when it names a package that the run installed.

Because it changes the whole machine, `run.sh` runs only with `--yes-this-machine`, in a throwaway machine:

- **Locally, in [Tart](https://tart.run):** `make e2e-tart` (or `test/e2e/tart.sh`) installs Tart from the
  `openai/tools` Homebrew tap when it is missing (trusting only `tart` and its dependency `softnet`), clones a clean
  "vanilla" macOS image (`ghcr.io/cirruslabs/macos-golden-gate-vanilla:latest`; set `MACOSBS_TART_IMAGE` for another),
  starts it without a display, and runs the bootstrap over SSH against a snapshot of your working tree, uncommitted
  changes included. The only change to the virtual machine before the run is passwordless `sudo`. Logs go to
  `test/e2e/.artifacts/<time>/`, and the virtual machine is deleted afterwards. `make e2e-tart ARGS=--keep` keeps it
  for debugging. The first run downloads the image (about 35 GB); a run then takes about 15 minutes.
- **In CI:** on a GitHub-hosted `macos-latest` runner (see below). The runner is not a new Mac: it already has the
  Command Line Tools, Rosetta, Homebrew with about 130 formulae, Google Chrome, and its own `.zshrc`, `.gitconfig`,
  and `.ssh` (the dotfile modules move them aside). [`test/e2e/github-actions/`](./test/e2e/github-actions) holds the
  runner's addition to the test profile (no `brew upgrade` of the preinstalled packages) and its preparation.
  `run.sh` records what Homebrew had before the run, and `verify.sh` only notes `brew doctor` warnings that name
  only packages that the runner image brought.

### CI

| Workflow | Runs on | Jobs |
| --- | --- | --- |
| [Test](./.github/workflows/test.yml) | pull requests, pushes to `main`, manually | lint (Linux), unit tests (macOS), end-to-end run (macOS) |
| [Homebrew packages](./.github/workflows/homebrew-packages.yml) | pull requests, pushes to `main`, manually, and every Monday | `make packages` |

The weekly run catches upstream changes (a package that Homebrew renames, deprecates, or removes) that break the
modules without a commit to this repository. GitHub-hosted runners cannot run virtual machines, so the Tart run is
local only.

GitHub disables `schedule` triggers in a public repository after 60 days without repository activity, so the weekly
run can stop without notice. To start it again, open the repository's **Actions** tab, select the **Homebrew packages**
workflow, and select **Enable workflow**.

## Contributing

There's a lot that could be improved about this project. Pull requests are welcome, though it's likely most effective
to fork this repository and save your customizations in your own fork.
