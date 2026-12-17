#!/usr/bin/env bash
#
# link-skills.sh: link the Claude skills shipped with the core into the project.
#
# Creates one relative symlink per core skill:
#   <project>/.claude/skills/<skill> -> ../../<core-dir>/.claude/skills/<skill>
#
# Safe to run at any time and as often as needed: existing links are left
# alone, and skills or links the project created itself are never overwritten.
# Run it again after updating the core to pick up new skills.

# fail early
set -euo pipefail

# resolve paths
SCRIPT_PATH="$(realpath "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
CORE_DIR="$(realpath "$SCRIPT_DIR/..")"
TARGET_DIR="$(realpath "$SCRIPT_DIR/../..")"
CORE_NAME="$(basename "$CORE_DIR")"

SOURCE_DIR="$CORE_DIR/.claude/skills"
SKILLS_DIR="$TARGET_DIR/.claude/skills"

# a project that links the whole skills directory somewhere else manages it itself
if [[ -L "$SKILLS_DIR" ]]; then
  echo "[skip] $SKILLS_DIR is a symlink to '$(readlink "$SKILLS_DIR")', not touching it"
  exit 0
fi

mkdir -p "$SKILLS_DIR"

for skill_dir in "$SOURCE_DIR"/*/; do
  if [[ ! -f "${skill_dir}SKILL.md" ]]; then
    continue
  fi

  skill="$(basename "$skill_dir")"
  link="$SKILLS_DIR/$skill"
  target="../../$CORE_NAME/.claude/skills/$skill"

  if [[ -L "$link" ]]; then
    if [[ "$(readlink "$link")" == "$target" ]]; then
      echo "[ok]   $skill already linked"
    else
      echo "[skip] $skill: existing link points to '$(readlink "$link")', expected '$target'"
    fi
  elif [[ -e "$link" ]]; then
    echo "[skip] $skill: the project has its own skill with this name"
  else
    ln -s "$target" "$link"
    echo "[new]  $skill linked"
  fi
done
