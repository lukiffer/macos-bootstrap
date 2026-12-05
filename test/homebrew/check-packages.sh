#!/usr/bin/env bash
#
# Checks every Homebrew package that the modules install against Homebrew's public JSON API and the repositories of
# third-party taps. It fails when a package is missing, deprecated, disabled, renamed, an alias, a formula that is really
# a cask (or the reverse), or from a third-party tap that is not installed through install_homebrew_tap_package. It also
# fails on a module that runs `brew install`, `brew tap`, or `brew trust` itself instead of through the helpers in
# modules/@utils/utils.sh, because this check cannot see those packages.
#
# It needs bash, curl, and jq, and runs on macOS and Linux.
#
# Usage: check-packages.sh [modules path]

set -eo pipefail

MODULES_PATH="${1:-$(
  cd "$(dirname "${BASH_SOURCE[0]}")/../../modules"
  pwd -P
)}"
HOMEBREW_API_URL="https://formulae.brew.sh/api"
GITHUB_RAW_URL="https://raw.githubusercontent.com"

WORK_PATH="$(mktemp -d)"
trap 'rm -rf "$WORK_PATH"' EXIT

FAILURES=0
WARNINGS=0

function report_ok() {
  printf 'ok    %-8s %-40s %s\n' "$1" "$2" "$3"
}

function report_failure() {
  printf 'FAIL  %-8s %-40s %s\n' "$1" "$2" "$3"
  FAILURES=$((FAILURES + 1))
}

function report_warning() {
  printf 'WARN  %-8s %-40s %s\n' "$1" "$2" "$3"
  WARNINGS=$((WARNINGS + 1))
}

# Downloads a URL to a file. Returns 0 when it exists, 1 when the server says it does not (HTTP 404), and 2 on any
# other error, so that a network problem is never reported as a missing package.
function fetch() {
  local -r url="$1"
  local -r output_path="$2"
  local status
  status=$(curl --silent --show-error --location --retry 3 --output "$output_path" --write-out '%{http_code}' "$url") \
    || status="error"

  case "$status" in
    200) return 0 ;;
    404) return 1 ;;
    *)
      echo >&2 "Could not download $url (HTTP status: $status)."
      return 2
      ;;
  esac
}

# Prints the path of the full list of formulae or casks ("formula" or "cask"), downloading it once.
function full_list() {
  local -r kind="$1"
  local -r list_path="$WORK_PATH/$kind-list.json"
  if [ ! -f "$list_path" ]; then
    fetch "$HOMEBREW_API_URL/$kind.json" "$list_path" || return 2
  fi
  echo "$list_path"
}

# Prints why a name that the API does not have fails: renamed, an alias, the other kind, or missing.
function explain_missing() {
  local -r kind="$1"
  local -r name="$2"
  local -r other_kind="$([ "$kind" == "formula" ] && echo cask || echo formula)"
  local list_path current_name

  list_path="$(full_list "$kind")" || return 2
  if [ "$kind" == "formula" ]; then
    current_name=$(jq -r --arg name "$name" \
      'first(.[] | select((.oldnames // []) | index($name)) | .name) // empty' "$list_path")
    if [ -n "$current_name" ]; then
      echo "renamed to $current_name; install $current_name"
      return
    fi
    current_name=$(jq -r --arg name "$name" \
      'first(.[] | select((.aliases // []) | index($name)) | .name) // empty' "$list_path")
    if [ -n "$current_name" ]; then
      echo "an alias of $current_name; install $current_name"
      return
    fi
  else
    current_name=$(jq -r --arg name "$name" \
      'first(.[] | select((.old_tokens // []) | index($name)) | .token) // empty' "$list_path")
    if [ -n "$current_name" ]; then
      echo "renamed to $current_name; install $current_name"
      return
    fi
  fi

  local status=0
  fetch "$HOMEBREW_API_URL/$other_kind/$name.json" "$WORK_PATH/other.json" || status=$?
  case "$status" in
    0)
      if [ "$other_kind" == "cask" ]; then
        echo "a cask, not a formula; install it with install_homebrew_cask"
      else
        echo "a formula, not a cask; install it with install_homebrew_package"
      fi
      ;;
    1) echo "not in Homebrew" ;;
    *) return 2 ;;
  esac
}

function check_official_package() {
  local -r kind="$1"
  local -r name="$2"
  local -r module="$3"
  local -r json_path="$WORK_PATH/package.json"

  if [[ "$name" == */* ]]; then
    report_failure "$kind" "$name" "($module) is from a tap; install it with install_homebrew_tap_package"
    return
  fi

  local status=0
  fetch "$HOMEBREW_API_URL/$kind/$name.json" "$json_path" || status=$?
  if [ "$status" -eq 1 ]; then
    local reason
    if reason="$(explain_missing "$kind" "$name")"; then
      report_failure "$kind" "$name" "($module) is $reason"
    else
      report_failure "$kind" "$name" "($module) could not be checked: the Homebrew API did not answer"
    fi
    return
  elif [ "$status" -ne 0 ]; then
    report_failure "$kind" "$name" "($module) could not be checked: the Homebrew API did not answer"
    return
  fi

  local deprecated disabled
  deprecated=$(jq -r '.deprecated' "$json_path")
  disabled=$(jq -r '.disabled' "$json_path")
  if [ "$disabled" == "true" ]; then
    report_failure "$kind" "$name" "($module) is disabled: $(jq -r '.disable_reason // "no reason given"' "$json_path")$(replacement "$json_path" disable)"
  elif [ "$deprecated" == "true" ]; then
    report_failure "$kind" "$name" "($module) is deprecated: $(jq -r '.deprecation_reason // "no reason given"' "$json_path")$(replacement "$json_path" deprecation)"
  elif [ "$(jq -r '.deprecation_date // .disable_date // empty' "$json_path")" != "" ]; then
    report_warning "$kind" "$name" "($module) will be deprecated or disabled on $(jq -r '.deprecation_date // .disable_date' "$json_path")"
  else
    report_ok "$kind" "$name" "($module)"
  fi
}

# Prints "; use <replacement>" when the API names a replacement for a deprecated or disabled package.
function replacement() {
  local -r json_path="$1"
  local -r prefix="$2"
  local value
  value=$(jq -r --arg prefix "$prefix" \
    '[.[$prefix + "_replacement_formula"], .[$prefix + "_replacement_cask"], .[$prefix + "_replacement"]]
      | map(select(. != null)) | first // empty' "$json_path")
  if [ -n "$value" ]; then
    echo "; use $value"
  fi
}

# Checks that a tap's repository has the formula or cask, that it has not moved to another tap, and that it does not
# depend on other packages from taps, which install_homebrew_tap_package does not trust.
function check_tap_package() {
  local -r kind="$1"
  local -r tap="$2"
  local -r name="$3"
  local -r module="$4"
  local -r label="$tap/$name"

  if [ "$kind" != "formula" ] && [ "$kind" != "cask" ]; then
    report_failure "$kind" "$label" "($module) has the kind '$kind'; it must be formula or cask"
    return
  fi
  if [[ ! "$tap" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
    report_failure "$kind" "$label" "($module) names the tap '$tap'; it must be <user>/<repository>"
    return
  fi
  if [[ "$tap" =~ ^[Hh]omebrew/ ]]; then
    report_failure "$kind" "$label" "($module) is in an official tap; install it with install_homebrew_package or install_homebrew_cask"
    return
  fi

  local -r repository_url="$GITHUB_RAW_URL/${tap%%/*}/homebrew-${tap#*/}/HEAD"
  local -r migrations_path="$WORK_PATH/tap_migrations.json"
  local status=0
  fetch "$repository_url/tap_migrations.json" "$migrations_path" || status=$?
  if [ "$status" -eq 0 ]; then
    local new_tap
    new_tap=$(jq -r --arg name "$name" '.[$name] // empty' "$migrations_path")
    if [ -n "$new_tap" ]; then
      report_failure "$kind" "$label" "($module) has moved to $new_tap"
      return
    fi
  elif [ "$status" -ne 1 ]; then
    report_failure "$kind" "$label" "($module) could not be checked: GitHub did not answer"
    return
  fi

  local -a candidates
  local -r first_letter="$(echo "${name:0:1}" | tr '[:upper:]' '[:lower:]')"
  if [ "$kind" == "formula" ]; then
    candidates=("Formula/$name.rb" "Formula/$first_letter/$name.rb" "HomebrewFormula/$name.rb" "$name.rb")
  else
    candidates=("Casks/$name.rb" "Casks/$first_letter/$name.rb")
  fi

  local -r source_path="$WORK_PATH/source.rb"
  local candidate found=""
  for candidate in "${candidates[@]}"; do
    status=0
    fetch "$repository_url/$candidate" "$source_path" || status=$?
    if [ "$status" -eq 0 ]; then
      found="$candidate"
      break
    elif [ "$status" -ne 1 ]; then
      report_failure "$kind" "$label" "($module) could not be checked: GitHub did not answer"
      return
    fi
  done

  if [ -z "$found" ]; then
    report_failure "$kind" "$label" "($module) is not in the tap's repository (looked for ${candidates[*]})"
    return
  fi

  if grep -qE '^[[:space:]]*disable!' "$source_path"; then
    report_failure "$kind" "$label" "($module) is disabled in $found"
  elif grep -qE '^[[:space:]]*deprecate!' "$source_path"; then
    report_failure "$kind" "$label" "($module) is deprecated in $found"
  elif grep -qE '^[[:space:]]*depends_on[[:space:]]+(formula:[[:space:]]*|cask:[[:space:]]*)?"[^"/]+/[^"/]+/[^"]+"' "$source_path"; then
    report_failure "$kind" "$label" "($module) depends on packages from taps, which Homebrew will not load until they are trusted: $(grep -oE 'depends_on[^"]*"[^"/]+/[^"/]+/[^"]+"' "$source_path" | tr '\n' ' ')"
  else
    report_ok "$kind" "$label" "($module)"
  fi
}

# Strips one level of matching quotes from a word.
function unquote() {
  local word="$1"
  word="${word#\"}"
  word="${word%\"}"
  word="${word#\'}"
  word="${word%\'}"
  echo "$word"
}

# Checks every line of a module that installs a Homebrew package.
function check_module() {
  local -r module_file="$1"
  local -r module="$(basename "$(dirname "$module_file")")"
  local line_number=0 line command

  while IFS= read -r line || [ -n "$line" ]; do
    line_number=$((line_number + 1))
    # Drop leading whitespace, and skip comments and echo lines (which describe the module).
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
      "#"*|echo\ *|"") continue ;;
    esac

    if [[ "$line" =~ (^|[^A-Za-z0-9_/-])brew[[:space:]]+(install|reinstall|tap|trust)([[:space:]]|$) ]]; then
      report_failure "raw" "brew ${BASH_REMATCH[2]}" "($module line $line_number) runs brew ${BASH_REMATCH[2]} itself; use the helpers in modules/@utils/utils.sh"
      continue
    fi

    local -a words
    read -r -a words <<< "$line"
    command="${words[0]}"
    case "$command" in
      install_homebrew_package|install_homebrew_cask|install_homebrew_tap_package) ;;
      *) continue ;;
    esac

    local -a arguments=()
    local word literal="true"
    for word in "${words[@]:1}"; do
      case "$word" in
        "#"*|"||"*|"&&"*|";"*) break ;;
      esac
      word="$(unquote "$word")"
      if [[ "$word" == *'$'* ]] || [[ "$word" == *'`'* ]]; then
        literal="false"
      fi
      arguments+=("$word")
    done

    if [ "$literal" != "true" ]; then
      report_failure "raw" "$command" "($module line $line_number) has an argument that is not a literal name, so it cannot be checked"
      continue
    fi

    case "$command" in
      install_homebrew_package)
        check_official_package "formula" "${arguments[0]}" "$module"
        ;;
      install_homebrew_cask)
        check_official_package "cask" "${arguments[0]}" "$module"
        ;;
      install_homebrew_tap_package)
        if [ "${#arguments[@]}" -ne 3 ]; then
          report_failure "raw" "$command" "($module line $line_number) needs 3 arguments: <formula|cask> <tap> <name>"
        else
          check_tap_package "${arguments[0]}" "${arguments[1]}" "${arguments[2]}" "$module"
        fi
        ;;
    esac
  done < "$module_file"
}

function main() {
  local module_file
  local count=0
  for module_file in "$MODULES_PATH"/*/install.sh; do
    case "$module_file" in
      */@utils/*) continue ;;
    esac
    check_module "$module_file"
    count=$((count + 1))
  done

  echo ""
  echo "Checked $count modules: $FAILURES failures, $WARNINGS warnings."
  if [ "$FAILURES" -gt 0 ]; then
    return 1
  fi
}

main
