#!/usr/bin/env bash
# FairBid Integration Agent & Skill — Multi-Harness Installer (v3.0 TTFI — Android & iOS)
#
# Installs FairBid TTFI skill bundles, deterministic helper scripts, and standalone
# agent prompts (FAIRBID_ANDROID_AGENT.md / FAIRBID_IOS_AGENT.md) for Claude Code,
# Cursor, Antigravity, Codex, OpenCode, and generic LLMs.
#
# Usage:
#   bash install.sh [OPTIONS]
#
# One-liner (GitHub):
#   curl -fsSL https://raw.githubusercontent.com/DigitalTurbine/fairbid-integration-agent/main/scripts/install.sh | bash -s -- --all

set -euo pipefail

REPO_OWNER="${FAIRBID_AGENT_REPO_OWNER:-DigitalTurbine}"
REPO_NAME="${FAIRBID_AGENT_REPO_NAME:-fairbid-integration-agent}"
BRANCH="${BRANCH:-main}"
CUSTOM_BASE_URL="${FAIRBID_AGENT_BASE_URL:-}"

MODE="local"
PLATFORM="auto"   # auto | android | ios | both
TARGET_DIR="."

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[0;33m'
NC='\033[0m'

print_success() { echo -e "${GREEN}✓${NC} $1"; }
print_error()   { echo -e "${RED}✗${NC} $1" >&2; }
print_info()    { echo -e "${BLUE}ℹ${NC} $1"; }
print_warn()    { echo -e "${YELLOW}!${NC} $1"; }

usage() {
  cat <<EOF
FairBid Integration Skill & Agent Installer (v3.0 — TTFI, Android + iOS)

Usage: bash install.sh [OPTIONS]

Modes:
  --local, -l      Install standalone agent + .fairbid/scripts/ into target project,
                   and auto-install native skill/rules if .claude, .cursor, or .agents exist (default)
  --all, --skill   Install everywhere in target project (.agents/skills, .claude/skills,
                   .cursor/rules, .fairbid/scripts, standalone FAIRBID_*_AGENT.md)
  --claude         Install native Claude Code skill (.claude/skills/) + .fairbid/scripts/
  --cursor         Install native Cursor rule (.cursor/rules/) + skill + .fairbid/scripts/
  --agents         Install Agent Skills bundle (.agents/skills/) + .fairbid/scripts/
  --global, -g     Install globally to ~/.fairbid/, ~/.claude/skills/, and ~/.agents/skills/

Platform selection:
  --android        Install Android skill & scripts only
  --ios            Install iOS skill & scripts only
  --both           Install both Android and iOS skills & scripts
  (default: auto-detect from target project; falls back to android for local or both for --global)

Options:
  --dir=PATH       Target project directory (default: current directory)
  --branch=BRANCH  Git branch to download from when fetching remotely (default: main)
  --base-url=URL   Custom raw base URL override
  --help, -h       Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --local|-l)    MODE="local" ;;
    --all|--skill) MODE="all" ;;
    --claude)      MODE="claude" ;;
    --cursor)      MODE="cursor" ;;
    --agents)      MODE="agents" ;;
    --global|-g)   MODE="global" ;;
    --android)     PLATFORM="android" ;;
    --ios)         PLATFORM="ios" ;;
    --both)        PLATFORM="both" ;;
    --base-url=*)  CUSTOM_BASE_URL="${1#*=}" ;;
    --dir=*)       TARGET_DIR="${1#*=}" ;;
    --branch=*)    BRANCH="${1#*=}" ;;
    --help|-h)     usage; exit 0 ;;
    *)
      print_error "Unknown option: $1"
      echo "Use --help for usage" >&2
      exit 1
      ;;
  esac
  shift
done

if [ -n "$CUSTOM_BASE_URL" ]; then
  BASE_URL="${CUSTOM_BASE_URL%/}"
else
  BASE_URL="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${BRANCH}"
fi

LOCAL_REPO_ROOT=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  CANDIDATE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  if [ -d "${CANDIDATE_ROOT}/skills/fairbid-android-integration" ]; then
    LOCAL_REPO_ROOT="$CANDIDATE_ROOT"
  fi
fi

fetch_repo_file() {
  local rel_path="$1"
  local dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [ -n "$LOCAL_REPO_ROOT" ] && [ -f "${LOCAL_REPO_ROOT}/${rel_path}" ]; then
    cp "${LOCAL_REPO_ROOT}/${rel_path}" "$dest"
    return 0
  fi
  local url="${BASE_URL}/${rel_path}"
  if curl -fsSL "$url" -o "$dest" 2>/dev/null; then
    return 0
  fi
  print_error "Could not fetch ${rel_path} (tried local clone and ${url})"
  return 1
}

mkdir -p "$TARGET_DIR"
TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"

if [ "$PLATFORM" = "auto" ]; then
  if [ "$MODE" = "global" ]; then
    PLATFORM="both"
  else
    HAS_ANDROID=false
    HAS_IOS=false
    if [ -n "$(find "${TARGET_DIR}" -maxdepth 2 -not -path '*/.git/*' \( -name 'settings.gradle' -o -name 'settings.gradle.kts' -o -name 'build.gradle' -o -name 'build.gradle.kts' \) 2>/dev/null | head -n 1)" ]; then
      HAS_ANDROID=true
    fi
    if [ -n "$(find "${TARGET_DIR}" -maxdepth 2 -not -path '*/.git/*' -not -name 'project.xcworkspace' \( -name '*.xcodeproj' -o -name '*.xcworkspace' -o -name 'Package.swift' -o -name 'Podfile' \) 2>/dev/null | head -n 1)" ]; then
      HAS_IOS=true
    fi
    if [ "$HAS_ANDROID" = true ] && [ "$HAS_IOS" = true ]; then
      PLATFORM="both"
    elif [ "$HAS_IOS" = true ]; then
      PLATFORM="ios"
    else
      PLATFORM="android"
    fi
  fi
fi

install_platform() {
  local plat="$1"
  local skill_name agent_file
  local skill_files=()
  local script_files=()

  if [ "$plat" = "android" ]; then
    skill_name="fairbid-android-integration"
    agent_file="FAIRBID_ANDROID_AGENT.md"
    skill_files=(
      "skills/${skill_name}/SKILL.md"
      "skills/${skill_name}/references/setup-and-gradle.md"
      "skills/${skill_name}/references/formats-standard.md"
      "skills/${skill_name}/references/formats-native.md"
      "skills/${skill_name}/references/networks-tpn.md"
      "skills/${skill_name}/references/privacy-consent.md"
      "skills/${skill_name}/references/troubleshooting-ttfi.md"
      "skills/${skill_name}/scripts/preflight.sh"
      "skills/${skill_name}/scripts/resolve_networks.py"
      "skills/${skill_name}/scripts/verify_ttfi.sh"
    )
    script_files=("preflight.sh" "resolve_networks.py" "verify_ttfi.sh")
  else
    skill_name="fairbid-ios-integration"
    agent_file="FAIRBID_IOS_AGENT.md"
    skill_files=(
      "skills/${skill_name}/SKILL.md"
      "skills/${skill_name}/references/setup-and-spm.md"
      "skills/${skill_name}/references/formats-standard.md"
      "skills/${skill_name}/references/formats-native.md"
      "skills/${skill_name}/references/networks-tpn.md"
      "skills/${skill_name}/references/privacy-consent.md"
      "skills/${skill_name}/references/troubleshooting-ttfi.md"
      "skills/${skill_name}/scripts/preflight_ios.sh"
      "skills/${skill_name}/scripts/resolve_networks_ios.py"
      "skills/${skill_name}/scripts/verify_ttfi_ios.sh"
    )
    script_files=("preflight_ios.sh" "resolve_networks_ios.py" "verify_ttfi_ios.sh")
  fi

  install_bundle() {
    local dest="$1"
    for rel in "${skill_files[@]}"; do
      local sub="${rel#skills/${skill_name}/}"
      fetch_repo_file "$rel" "${dest}/${sub}" || return 1
    done
    for sf in "${script_files[@]}"; do
      chmod +x "${dest}/scripts/${sf}"
    done
    print_success "Installed ${plat} skill bundle -> ${dest}"
  }

  install_scripts() {
    local dest="$1"
    for sf in "${script_files[@]}"; do
      fetch_repo_file "skills/${skill_name}/scripts/${sf}" "${dest}/${sf}" || return 1
      chmod +x "${dest}/${sf}"
    done
    print_success "Installed ${plat} TTFI scripts -> ${dest}"
  }

  install_single() {
    local dest="$1"
    fetch_repo_file "${agent_file}" "$dest" || return 1
    print_success "Installed standalone ${plat} agent -> ${dest}"
  }

  install_cursor() {
    local proj="$1"
    fetch_repo_file "skills/${skill_name}/cursor-rule.mdc" "${proj}/.cursor/rules/${skill_name}.mdc" || return 1
    print_success "Installed ${plat} Cursor rule -> ${proj}/.cursor/rules/${skill_name}.mdc"
  }

  case "$MODE" in
    global)
      install_single "$HOME/.fairbid/${agent_file}"
      install_scripts "$HOME/.fairbid/scripts"
      install_bundle "$HOME/.claude/skills/${skill_name}"
      install_bundle "$HOME/.agents/skills/${skill_name}"
      ;;
    all)
      install_single "${TARGET_DIR}/${agent_file}"
      install_scripts "${TARGET_DIR}/.fairbid/scripts"
      install_bundle "${TARGET_DIR}/.agents/skills/${skill_name}"
      install_bundle "${TARGET_DIR}/.claude/skills/${skill_name}"
      install_cursor "${TARGET_DIR}"
      ;;
    claude)
      install_scripts "${TARGET_DIR}/.fairbid/scripts"
      install_bundle "${TARGET_DIR}/.claude/skills/${skill_name}"
      ;;
    cursor)
      install_single "${TARGET_DIR}/${agent_file}"
      install_scripts "${TARGET_DIR}/.fairbid/scripts"
      install_bundle "${TARGET_DIR}/.fairbid/skills/${skill_name}"
      install_cursor "${TARGET_DIR}"
      ;;
    agents)
      install_scripts "${TARGET_DIR}/.fairbid/scripts"
      install_bundle "${TARGET_DIR}/.agents/skills/${skill_name}"
      ;;
    local)
      install_single "${TARGET_DIR}/${agent_file}"
      install_scripts "${TARGET_DIR}/.fairbid/scripts"
      if [ -d "${TARGET_DIR}/.claude" ]; then
        install_bundle "${TARGET_DIR}/.claude/skills/${skill_name}"
      fi
      if [ -d "${TARGET_DIR}/.agents" ]; then
        install_bundle "${TARGET_DIR}/.agents/skills/${skill_name}"
      fi
      if [ -d "${TARGET_DIR}/.cursor" ]; then
        install_bundle "${TARGET_DIR}/.fairbid/skills/${skill_name}"
        install_cursor "${TARGET_DIR}"
      fi
      ;;
  esac
}

print_info "Installing FairBid TTFI v3.0 (${PLATFORM}, mode=${MODE})..."
if [ "$PLATFORM" = "both" ]; then
  install_platform "android"
  install_platform "ios"
else
  install_platform "$PLATFORM"
fi

SCRIPTS_DIR="${TARGET_DIR}/.fairbid/scripts"
if [ "$MODE" = "global" ]; then
  SCRIPTS_DIR="\$HOME/.fairbid/scripts"
fi

echo ""
echo "Next step — paste your FairBid integration prompt (App ID, Placements, Networks from DT Console) into your AI coding assistant."
if [ "$PLATFORM" = "android" ] || [ "$PLATFORM" = "both" ]; then
  echo "Android preflight / verify:  bash ${SCRIPTS_DIR}/preflight.sh .  |  bash ${SCRIPTS_DIR}/verify_ttfi.sh . --build"
fi
if [ "$PLATFORM" = "ios" ] || [ "$PLATFORM" = "both" ]; then
  echo "iOS preflight / verify:      bash ${SCRIPTS_DIR}/preflight_ios.sh .  |  bash ${SCRIPTS_DIR}/verify_ttfi_ios.sh . --build"
fi
