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
log_info "Deploying: grok (Grok CLI machine-local personalization)"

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
# permissions and hooks through its Claude compatibility scan, so nothing
# else is distributed here (a copy under ~/.grok would load twice). The one
# gap is that Grok does not expand the `@~/.claude/CLAUDE.machine.md` import
# line, while it does load every *.md directly under $GROK_HOME/rules/
# (ADR DOC-2612040101).
if symlink_backup "$(dotfiles_machine_md_path)" "$GROK_HOME_DIR/rules/CLAUDE.machine.md"; then
  log_ok "grok deployment complete."
else
  log_error "grok deployment completed with errors."
  exit 1
fi
