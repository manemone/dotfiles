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
log_info "Deploying: grok (Grok CLI personalization and default settings)"

# --- Only deploy if Grok is actually installed on this machine ---
# Same judgment as codex/deploy.sh and opencode/deploy.sh (ADR
# DOC-2608272128 §2.3): never create another tool's config directory.
GROK_HOME_DIR="$(skill_agent_home grok)"

if [ ! -d "$GROK_HOME_DIR" ]; then
  log_info "Skipping grok — not installed on this machine ($GROK_HOME_DIR does not exist)."
  log_ok "grok deployment complete (nothing to do)."
  exit 0
fi

# --- Symlink the machine-local personalization into Grok's home rules ---
# Grok already reads ~/.claude/CLAUDE.md, ~/.claude/skills and Claude's
# permissions and hooks through its Claude compatibility scan, so no
# instructions or skills are distributed here (they would load twice). The one
# gap there is that Grok does not expand the `@~/.claude/CLAUDE.machine.md` import
# line, while it does load every *.md directly under $GROK_HOME/rules/
# (ADR DOC-2612040101).
FAIL=0
symlink_backup "$(dotfiles_machine_md_path)" "$GROK_HOME_DIR/rules/CLAUDE.machine.md" || FAIL=1

# --- Write the default settings layer as a real file ---
# Grok reads managed_config.toml below config.toml, so per-machine values go
# in config.toml and nothing has to be merged. Not a symlink: Grok also syncs
# this path with an organization's console, and a write through a link would
# land in the generation (ADR DOC-2612130308).
# A dry run may have no generation yet (see muse/deploy.sh).
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  MANAGED_SRC="$SCRIPT_DIR/managed_config.toml"
else
  MANAGED_SRC="$DOTFILES_DEPLOY_SRC/grok/managed_config.toml"
fi
MANAGED_DST="$GROK_HOME_DIR/managed_config.toml"

# write_managed_config
# Replace $MANAGED_DST in one rename so a failure never leaves a partial file.
write_managed_config() {
  _wmc_tmp="$(mktemp "$MANAGED_DST.XXXXXX")" || return 1
  if cp "$MANAGED_SRC" "$_wmc_tmp" && chmod 644 "$_wmc_tmp" && mv -f "$_wmc_tmp" "$MANAGED_DST"; then
    return 0
  fi
  rm -f "$_wmc_tmp"
  return 1
}

if [ ! -f "$MANAGED_SRC" ]; then
  log_error "Missing source: $MANAGED_SRC"
  FAIL=1
else
  case "$(grok_managed_config_state "$MANAGED_SRC")" in
    same) log_info "Already up to date: $MANAGED_DST" ;;
    foreign) log_warn "Skipping $MANAGED_DST — it was not written by dotfiles." ;;
    *)
      if [ "${DRY_RUN:-0}" -eq 1 ]; then
        log_info "[DRY-RUN] Would write $MANAGED_DST"
      elif write_managed_config; then
        log_ok "Wrote $MANAGED_DST"
      else
        log_error "Failed to write $MANAGED_DST"
        FAIL=1
      fi
      ;;
  esac
fi

if [ "$FAIL" -eq 0 ]; then
  log_ok "grok deployment complete."
else
  log_error "grok deployment completed with errors."
  exit 1
fi
