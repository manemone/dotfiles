#!/bin/sh

SCRIPT_DIR=$(
  cd "$(dirname "$0")" || exit 1
  pwd
)
# shellcheck source=SCRIPTDIR/../shared/helpers.sh
. "$SCRIPT_DIR/../shared/helpers.sh"

# --- Resolve distribution source (current generation) ---
# See AGENTS.md "デプロイの仕組み": standalone runs default to `current`;
# deploy-all.sh overrides this with the generation it just created.
resolve_deploy_src

log_hr
log_info "Deploying: claude (Claude Code config)"

FAIL=0

# --- Ensure ~/.claude exists with correct permissions ---
CLAUDE_DIR="$HOME/.claude"
# The mode comes from shared/helpers.sh rather than a literal here: skills/
# creates this same directory when it is missing (see agent_home_mode), and
# 0700 — ~/.claude may contain credentials — must not drift between the two.
CLAUDE_DIR_MODE="$(agent_home_mode claude)"

if [ ! -d "$CLAUDE_DIR" ]; then
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    log_info "[DRY-RUN] Would create directory: $CLAUDE_DIR with mode $CLAUDE_DIR_MODE"
  else
    log_info "Creating directory: $CLAUDE_DIR"
    mkdir -p "$CLAUDE_DIR" || {
      log_error "Failed to create directory: $CLAUDE_DIR"
      exit 1
    }
    log_ok "Created: $CLAUDE_DIR"
  fi
fi

# Enforce the mode on every run (~/.claude may contain credentials)
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  log_info "[DRY-RUN] Would chmod $CLAUDE_DIR_MODE $CLAUDE_DIR"
else
  chmod "$CLAUDE_DIR_MODE" "$CLAUDE_DIR" || log_warn "Failed to chmod $CLAUDE_DIR_MODE $CLAUDE_DIR"
fi

# --- Symlink CLAUDE.md ---
symlink_backup "$DOTFILES_DEPLOY_SRC/claude/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md" || FAIL=1

# --- CLAUDE.machine.md: fixed-path entity for machine-local personality
# personalization (tone, pronouns, character, etc. — design 1, plan
# DOC-2609162320) ---
# Same fixed-path pattern as settings.machine.json below (dotfiles_machine_md_path,
# shared/helpers.sh): lives outside any generation so it survives deploying
# from a worktree that has no CLAUDE.machine.md of its own. Unlike
# settings.machine.json, there is no source-tree-relative predecessor to
# migrate from — this entity is new — so no migration branch is needed here.
FIXED_MACHINE_MD_PATH="$(dotfiles_machine_md_path)"
symlink_backup "$FIXED_MACHINE_MD_PATH" "$CLAUDE_DIR/CLAUDE.machine.md" || FAIL=1

# --- Create an empty entity if none exists yet (never in --dry-run) ---
if [ "$FAIL" -eq 0 ] && [ ! -f "$FIXED_MACHINE_MD_PATH" ]; then
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    log_info "[DRY-RUN] Would create empty machine personalization file: $FIXED_MACHINE_MD_PATH"
  else
    mkdir -p "$(dirname "$FIXED_MACHINE_MD_PATH")" || {
      log_error "Failed to create directory: $(dirname "$FIXED_MACHINE_MD_PATH")"
      FAIL=1
    }
    if [ "$FAIL" -eq 0 ]; then
      : >"$FIXED_MACHINE_MD_PATH" || {
        log_error "Failed to create empty machine personalization file: $FIXED_MACHINE_MD_PATH"
        FAIL=1
      }
      [ "$FAIL" -eq 0 ] && log_ok "Created empty machine personalization file: $FIXED_MACHINE_MD_PATH"
    fi
  fi
fi

# --- Symlink git-guard.sh (PreToolUse hook) ---
# ~/.claude/hooks/ には dotfiles 由来でないフック（herdr-agent-state.sh）が
# 既に居るため、ディレクトリごとではなくファイル単位で symlink する。
# symlink_backup は親ディレクトリが無ければ作成するため、~/.claude/hooks
# が未作成でも問題ない。
symlink_backup "$DOTFILES_DEPLOY_SRC/claude/hooks/git-guard.sh" "$CLAUDE_DIR/hooks/git-guard.sh" || FAIL=1

# --- Symlink secret-guard.sh (PreToolUse hook。秘密ファイルの読み書きを止める) ---
# 共有の字句解析 shell_lex.py は symlink しない。フックが実体の隣から読む。
symlink_backup "$DOTFILES_DEPLOY_SRC/claude/hooks/secret-guard.sh" "$CLAUDE_DIR/hooks/secret-guard.sh" || FAIL=1

# --- Symlink compact-reminder.sh (PostToolUse hook) ---
# git-guard.sh と同じ理由でファイル単位。実装の孫（OCW_ROLE=implementer）にだけ働く。
symlink_backup "$DOTFILES_DEPLOY_SRC/claude/hooks/compact-reminder.sh" "$CLAUDE_DIR/hooks/compact-reminder.sh" || FAIL=1

# --- Symlink session-state.sh (会話の状態を記録するフック。bin/herdr-resume が読む) ---
symlink_backup "$DOTFILES_DEPLOY_SRC/claude/hooks/session-state.sh" "$CLAUDE_DIR/hooks/session-state.sh" || FAIL=1

# --- Resolve where to read claude/'s own contents from for THIS run ---
# symlink_backup (used for CLAUDE.md above) always links through
# DOTFILES_DEPLOY_SRC regardless of DRY_RUN — its DRY-RUN branch only prints
# a planned `ln -fs`, so the source never needs to exist yet. But the code
# below (settings.json generation, and the settings.machine.json migration
# check) branches on file existence to decide what to do, and in DRY_RUN
# mode DOTFILES_DEPLOY_SRC/claude may not exist yet (current not switched,
# or create_generation's own DRY-RUN branch never actually copies anything)
# — so that existence check would silently see "nothing to merge" even when
# the real run will merge.
# A generation is a cp -a snapshot of the working tree (see
# create_generation), so the working tree is what the plan should describe.
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  CLAUDE_SRC_DIR="$SCRIPT_DIR"
else
  CLAUDE_SRC_DIR="$DOTFILES_DEPLOY_SRC/claude"
fi

# --- settings.machine.json: fixed-path entity + migration (design 6, DOC-2609121700) ---
# The entity lives at a fixed path under the canonical prefix — a sibling of
# generations/ and current, NOT inside a generation (dotfiles_machine_json_path,
# shared/helpers.sh) — so it is shared across every worktree that deploys on
# this machine and never lost by deploying from a worktree that happens to
# have no claude/settings.machine.json of its own (the reason design 6's
# option A — routing it through the generation as a "state file" — was
# rejected).
# ~/.claude/settings.machine.json is a symlink to this fixed path, matching
# the settings.json it sits next to and making it discoverable (背景3-I).
FIXED_MACHINE_PATH="$(dotfiles_machine_json_path)"
# Deliberately SCRIPT_DIR, not CLAUDE_SRC_DIR: settings.machine.json is
# git-untracked, per-worktree state, so "the old path" can only ever mean
# the actual invoking source tree (where a human would have left it), never
# a generation's cp -a snapshot of that tree. Using CLAUDE_SRC_DIR here in a
# real (non-DRY_RUN) run — $DOTFILES_DEPLOY_SRC/claude, the generation
# create_generation just built — would only ever see/move that generation's
# own frozen copy: the `mv` below would "migrate" it away without touching
# the real file still sitting in the source tree, so the very next deploy
# would cp -a it into a fresh generation and hit this migration again,
# forever colliding with the now-populated fixed path (found in review of
# this PR — a real run reproduces it in two deploys). SCRIPT_DIR is always
# the real source tree deploy.sh itself was invoked from, independent of
# DRY_RUN or which generation `current` points at, unlike CLAUDE_SRC_DIR
# (used below only for the tracked settings.json base, which intentionally
# does follow the generation).
OLD_MACHINE_SRC="$SCRIPT_DIR/settings.machine.json"

if [ -f "$OLD_MACHINE_SRC" ]; then
  if [ -f "$FIXED_MACHINE_PATH" ]; then
    if cmp -s "$OLD_MACHINE_SRC" "$FIXED_MACHINE_PATH"; then
      log_warn "$OLD_MACHINE_SRC still exists but is superseded by $FIXED_MACHINE_PATH (identical content) — safe to remove; only the fixed path is read from now on."
    else
      log_error "Both $OLD_MACHINE_SRC and $FIXED_MACHINE_PATH exist with DIFFERENT content."
      log_error "Refusing to guess which one wins. Remove or merge one of them by hand, then re-run deploy."
      if [ "${DRY_RUN:-0}" -eq 0 ]; then
        FAIL=1
      fi
    fi
  else
    if [ "${DRY_RUN:-0}" -eq 1 ]; then
      log_info "[DRY-RUN] Would migrate settings.machine.json: $OLD_MACHINE_SRC -> $FIXED_MACHINE_PATH"
    else
      mkdir -p "$(dirname "$FIXED_MACHINE_PATH")" || {
        log_error "Failed to create directory: $(dirname "$FIXED_MACHINE_PATH")"
        FAIL=1
      }
      if [ "$FAIL" -eq 0 ]; then
        if mv "$OLD_MACHINE_SRC" "$FIXED_MACHINE_PATH"; then
          log_ok "Migrated claude/settings.machine.json -> $FIXED_MACHINE_PATH (machine settings no longer live in the source tree)"
        else
          log_error "Failed to migrate settings.machine.json to $FIXED_MACHINE_PATH"
          FAIL=1
        fi
      fi
    fi
  fi
fi

# --- Symlink settings.machine.json to the fixed-path entity ---
symlink_backup "$FIXED_MACHINE_PATH" "$CLAUDE_DIR/settings.machine.json" || FAIL=1

# --- Create an empty entity if none exists yet (never in --dry-run) ---
if [ "$FAIL" -eq 0 ] && [ ! -f "$FIXED_MACHINE_PATH" ]; then
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    log_info "[DRY-RUN] Would create empty machine settings: $FIXED_MACHINE_PATH"
  else
    mkdir -p "$(dirname "$FIXED_MACHINE_PATH")" || {
      log_error "Failed to create directory: $(dirname "$FIXED_MACHINE_PATH")"
      FAIL=1
    }
    if [ "$FAIL" -eq 0 ]; then
      printf '{}\n' >"$FIXED_MACHINE_PATH" || {
        log_error "Failed to create empty machine settings: $FIXED_MACHINE_PATH"
        FAIL=1
      }
      [ "$FAIL" -eq 0 ] && log_ok "Created empty machine settings: $FIXED_MACHINE_PATH"
    fi
  fi
fi

# --- Generate settings.json (NOT a symlink) ---
# Claude Code does NOT read ~/.claude/settings.local.json at the user level
# (only project-level .claude/settings.local.json is supported).
# Instead, machine-specific overrides go in settings.machine.json, at the
# fixed path above (not tracked in git — see claude/settings.machine.json.example
# for a reference sample; it is never copied there automatically).
# deploy.sh merges three inputs into ~/.claude/settings.json: base settings
# → machine overrides (if any) → permissions.allow already present in the
# generated file being replaced. The third input is how allow entries
# Claude Code learns interactively survive the next deploy (design 3,
# DOC-2609121700). Only permissions.allow is carried forward this way —
# ask/deny/hooks/etc. always come from base+machine, so a stray manual `ask`
# entry can never outlive a deploy and calcify (see 背景3-A in the same doc).

SETTINGS_SRC="$CLAUDE_SRC_DIR/settings.json"
# In a real run FIXED_MACHINE_PATH is always what gets merged (migration, if
# any, has already happened above). In --dry-run, migration never touches
# the filesystem, so when the fixed path doesn't exist yet but a pending
# migration was detected, preview against the not-yet-migrated old path
# instead — otherwise a dry-run before the very first deploy (current does
# not exist yet) would wrongly report "nothing to merge" for a
# settings.machine.json that a real run would in fact pick up.
if [ "${DRY_RUN:-0}" -eq 1 ] && [ ! -f "$FIXED_MACHINE_PATH" ] && [ -f "$OLD_MACHINE_SRC" ]; then
  MACHINE_SRC="$OLD_MACHINE_SRC"
else
  MACHINE_SRC="$FIXED_MACHINE_PATH"
fi
SETTINGS_DST="$CLAUDE_DIR/settings.json"

# merge_claude_settings <output> <base> <machine-or-empty> <existing-or-empty>
# Writes the merged JSON to <output> and prints the number of
# permissions.allow entries carried over from <existing> to stdout.
# List-valued keys within "permissions" (allow, deny, ask) from <machine>
# are concatenated onto <base>, and so are those of "autoMode" (allow,
# soft_deny, hard_deny, environment; "$defaults" stays first). "hooks" is
# concatenated per event name: <machine>'s entries go after <base>'s, and an
# entry equal (as JSON) to one already there is skipped — so a machine-side
# hooks.PreToolUse can never drop the base git-guard.sh wiring (issue #117),
# and there is no way to remove a base hook from <machine> (a non-dict
# "hooks" or a non-list value for an event <base> has is ignored). Every other
# key uses shallow .update() semantics (machine wins). <existing>'s permissions.allow is then merged in
# on top of that (deduplicated, order-preserving) — this is the only thing
# read from <existing>.
merge_claude_settings() {
  python3 - "$@" <<'PYEOF'
import json, sys

output_path, base_path, machine_path, existing_path = sys.argv[1:5]

with open(base_path) as f:
    merged = json.load(f)

if machine_path:
    with open(machine_path) as f:
        machine = json.load(f)

    LIST_KEYS = {'allow', 'deny', 'ask'}
    AUTOMODE_LIST_KEYS = {'allow', 'soft_deny', 'hard_deny', 'environment'}

    for key in machine:
        if key == 'permissions' and isinstance(merged.get(key), dict) and isinstance(machine[key], dict):
            for subkey in machine[key]:
                if subkey in LIST_KEYS and isinstance(merged[key].get(subkey), list) and isinstance(machine[key][subkey], list):
                    # Concatenate lists (deduplicate preserving order)
                    seen = set(merged[key][subkey])
                    for item in machine[key][subkey]:
                        if item not in seen:
                            merged[key][subkey].append(item)
                            seen.add(item)
                else:
                    merged[key][subkey] = machine[key][subkey]
        elif key == 'autoMode' and isinstance(merged.get(key), dict) and isinstance(machine[key], dict):
            for subkey in machine[key]:
                if subkey in AUTOMODE_LIST_KEYS and isinstance(merged[key].get(subkey), list) and isinstance(machine[key][subkey], list):
                    seen = set(merged[key][subkey])
                    for item in machine[key][subkey]:
                        if item not in seen:
                            merged[key][subkey].append(item)
                            seen.add(item)
                else:
                    merged[key][subkey] = machine[key][subkey]
        elif key == 'hooks' and isinstance(merged.get(key), dict):
            # A non-dict machine "hooks" (null, [], ...) or a non-list value
            # for an event <base> wires up is ignored: either would otherwise
            # silently drop base hooks such as git-guard.sh.
            if not isinstance(machine[key], dict):
                continue
            for event in machine[key]:
                if isinstance(merged[key].get(event), list):
                    if not isinstance(machine[key][event], list):
                        continue
                    # Hook entries are dicts (unhashable): compare as canonical JSON.
                    seen = {json.dumps(e, sort_keys=True) for e in merged[key][event]}
                    for entry in machine[key][event]:
                        entry_key = json.dumps(entry, sort_keys=True)
                        if entry_key not in seen:
                            merged[key][event].append(entry)
                            seen.add(entry_key)
                else:
                    merged[key][event] = machine[key][event]
        elif key in merged and isinstance(merged[key], dict) and isinstance(machine[key], dict):
            merged[key].update(machine[key])
        else:
            merged[key] = machine[key]

preserved = 0
if existing_path:
    # Best-effort: a missing/corrupt/unexpected-shape existing file must
    # never fail the deploy, it just means nothing gets preserved.
    try:
        with open(existing_path) as f:
            existing = json.load(f)
        existing_allow = existing.get('permissions', {}).get('allow')
        if isinstance(existing_allow, list):
            merged.setdefault('permissions', {})
            current_allow = merged['permissions'].setdefault('allow', [])
            seen = set(current_allow)
            for item in existing_allow:
                if isinstance(item, str) and item not in seen:
                    current_allow.append(item)
                    seen.add(item)
                    preserved += 1
    except Exception:
        pass

with open(output_path, 'w') as f:
    json.dump(merged, f, indent=2)
    f.write('\n')

print(preserved)
PYEOF
}

HAVE_PYTHON3=1
command -v python3 >/dev/null 2>&1 || HAVE_PYTHON3=0

if [ -f "$MACHINE_SRC" ] && [ "$HAVE_PYTHON3" -eq 0 ]; then
  log_error "python3 is required to merge settings.machine.json."
  log_error "Install python3, or remove $MACHINE_SRC to deploy base settings only."
  FAIL=1
elif [ "$HAVE_PYTHON3" -eq 1 ]; then
  MACHINE_ARG=""
  [ -f "$MACHINE_SRC" ] && MACHINE_ARG="$MACHINE_SRC"
  if [ -n "$MACHINE_ARG" ] && [ "${DRY_RUN:-0}" -eq 0 ]; then
    log_info "Found settings.machine.json — merging with base settings..."
  fi

  # Guard: ~/.claude/settings.json must NOT be a symlink. deploy.sh always
  # generates a real file. A leftover symlink (old scheme) would otherwise
  # either be silently overwritten below, or misread as "the previously
  # generated file" for allow-preservation purposes — remove it first.
  if [ -L "$SETTINGS_DST" ]; then
    log_warn "settings.json is a symlink — removing to replace with generated file."
    log_warn "  Symlink target was: $(readlink "$SETTINGS_DST")"
    if [ "${DRY_RUN:-0}" -eq 1 ]; then
      log_info "[DRY-RUN] Would remove symlink: $SETTINGS_DST"
    else
      rm -f "$SETTINGS_DST" || {
        log_error "Failed to remove symlink: $SETTINGS_DST"
        FAIL=1
      }
    fi
  fi

  EXISTING_ARG=""
  if [ "$FAIL" -eq 0 ] && [ -f "$SETTINGS_DST" ] && [ ! -L "$SETTINGS_DST" ]; then
    EXISTING_ARG="$SETTINGS_DST"
  fi

  if [ "$FAIL" -eq 0 ]; then
    if [ "${DRY_RUN:-0}" -eq 1 ]; then
      if [ -n "$MACHINE_ARG" ]; then
        log_info "[DRY-RUN] Would merge settings.json + settings.machine.json → $SETTINGS_DST"
      else
        log_info "[DRY-RUN] Would copy settings.json → $SETTINGS_DST"
      fi
      # Read-only preview: writes to a scratch temp file (never $SETTINGS_DST)
      # purely to compute the count, then discards it.
      _dry_tmp="$(mktemp "${TMPDIR:-/tmp}/claude-settings-preview.XXXXXX")" || {
        log_warn "Could not create a scratch file to preview allow preservation (mktemp failed) — skipping the count."
        _dry_tmp=""
      }
      if [ -n "$_dry_tmp" ]; then
        _preserved_count="$(merge_claude_settings "$_dry_tmp" "$SETTINGS_SRC" "$MACHINE_ARG" "$EXISTING_ARG")"
        _preview_rc=$?
        rm -f "$_dry_tmp"
        if [ $_preview_rc -ne 0 ]; then
          log_warn "Could not compute the allow-preservation preview (merge failed) — check settings.machine.json / the existing settings.json are valid JSON."
        else
          case "$_preserved_count" in
            '' | *[!0-9]*) _preserved_count=0 ;;
          esac
          log_info "[DRY-RUN] Would preserve $_preserved_count learned permissions.allow entries from the existing settings.json"
        fi
      fi
    else
      MERGE_TMP="$SETTINGS_DST.tmp.$$"
      _preserved_count="$(merge_claude_settings "$MERGE_TMP" "$SETTINGS_SRC" "$MACHINE_ARG" "$EXISTING_ARG")"
      _merge_rc=$?
      case "$_preserved_count" in
        '' | *[!0-9]*) _preserved_count=0 ;;
      esac

      if [ $_merge_rc -ne 0 ]; then
        log_error "Failed to merge settings. Check settings.machine.json is valid JSON."
        rm -f "$MERGE_TMP"
        FAIL=1
      else
        # Compare with existing file — skip if identical
        if [ -f "$SETTINGS_DST" ] && cmp -s "$MERGE_TMP" "$SETTINGS_DST" 2>/dev/null; then
          log_info "settings.json is already up to date (unchanged)."
          rm -f "$MERGE_TMP"
        else
          # Back up existing if present
          if [ -f "$SETTINGS_DST" ]; then
            _backup_path="$(backup_dst "$SETTINGS_DST")"
            log_warn "Backing up existing settings.json → $_backup_path"
            mv "$SETTINGS_DST" "$_backup_path" || {
              log_error "Failed to back up existing settings.json"
              rm -f "$MERGE_TMP"
              FAIL=1
            }
          fi
          if [ "$FAIL" -eq 0 ]; then
            mv "$MERGE_TMP" "$SETTINGS_DST" || {
              log_error "Failed to write settings.json"
              FAIL=1
            }
            if [ "$FAIL" -eq 0 ]; then
              log_ok "Generated settings.json → $SETTINGS_DST"
              if [ "$_preserved_count" -gt 0 ]; then
                log_info "Preserved $_preserved_count learned permissions.allow entries from the previous settings.json"
              fi
            fi
          fi
        fi
      fi
    fi
  fi
else
  # No python3 and no settings.machine.json to force the requirement: fall
  # back to a plain copy. Learned allow entries cannot be preserved on this
  # path (best-effort only — documented in claude/README.md).
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    log_info "[DRY-RUN] Would copy settings.json → $SETTINGS_DST"
    log_info "[DRY-RUN] python3 not found — allow preservation would be skipped"
  else
    if [ -f "$SETTINGS_DST" ] && cmp -s "$SETTINGS_SRC" "$SETTINGS_DST" 2>/dev/null; then
      log_info "settings.json is already up to date (unchanged)."
    else
      if [ -L "$SETTINGS_DST" ]; then
        log_warn "settings.json is a symlink — removing to replace with generated file."
        log_warn "  Symlink target was: $(readlink "$SETTINGS_DST")"
        rm -f "$SETTINGS_DST" || {
          log_error "Failed to remove symlink: $SETTINGS_DST"
          FAIL=1
        }
      fi

      # Back up existing if it differs from base
      if [ -f "$SETTINGS_DST" ]; then
        if ! cmp -s "$SETTINGS_SRC" "$SETTINGS_DST" 2>/dev/null; then
          _backup_path="$(backup_dst "$SETTINGS_DST")"
          log_warn "Existing settings.json has local modifications — backing up → $_backup_path"
          log_warn "python3 not found — could not preserve its permissions.allow entries."
          mv "$SETTINGS_DST" "$_backup_path" || {
            log_error "Failed to back up existing settings.json"
            FAIL=1
          }
          log_warn "To preserve custom settings across deploys, edit $FIXED_MACHINE_PATH"
          log_warn "(see claude/settings.machine.json.example for a reference sample)."
        fi
      fi
      if [ "$FAIL" -eq 0 ]; then
        cp "$SETTINGS_SRC" "$SETTINGS_DST" || {
          log_error "Failed to copy settings.json"
          FAIL=1
        }
        if [ "$FAIL" -eq 0 ]; then
          log_ok "Copied settings.json → $SETTINGS_DST"
        fi
      fi
    fi
  fi
fi

# --- Skills ---
# Skills are NOT deployed here. They moved to the top-level skills/ tool,
# which distributes the same skill directories to every supported agent
# (Claude Code, Codex, OpenCode) rather than to ~/.claude alone — see ADR
# DOC-2608272128. ~/.claude/skills is therefore written by skills/deploy.sh.
#
# AVAILABLE_TOOLS lists `skills` after `claude` so the tool that owns
# ~/.claude gets to create it first, but that ordering is presentational,
# not load-bearing: skills/deploy.sh creates ~/.claude itself when it is
# missing, using the mode agent_home_mode() returns (the same one this
# script reads above). Do not read the ordering as a guarantee this script
# has already run — `--only skills` and every --dry-run depend on it not
# being one.

if [ "$FAIL" -ne 0 ]; then
  log_error "claude deployment completed with errors."
  exit 1
fi

log_ok "claude deployment complete."
log_info "Tip: Edit $FIXED_MACHINE_PATH (symlinked as ~/.claude/settings.machine.json)"
log_info "     to customize it for this machine. claude/settings.machine.json.example is a"
log_info "     reference sample only — it is never copied there automatically."
log_info "Tip: Edit $FIXED_MACHINE_MD_PATH (symlinked as ~/.claude/CLAUDE.machine.md)"
log_info "     to customize this machine's personality personalization (tone, etc.)."
log_info "     No redeploy needed — CLAUDE.md imports it by path (@~/.claude/CLAUDE.machine.md)."
