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
log_info "Deploying: muse (Muse Code settings and personal instructions)"

# --- Only deploy if Muse is actually installed on this machine ---
# Same judgment as grok/deploy.sh (ADR DOC-2608272128 §2.3): never create
# another tool's config directory.
MUSE_DIR="$(skill_agent_home muse)"

if [ ! -d "$MUSE_DIR" ]; then
  log_info "Skipping muse — not installed on this machine ($MUSE_DIR does not exist)."
  log_ok "muse deployment complete (nothing to do)."
  exit 0
fi

# A dry run may have no generation yet; the working tree is what it would
# copy (same reasoning as CLAUDE_SRC_DIR in claude/deploy.sh).
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  DEFAULTS_SRC="$SCRIPT_DIR/settings.json"
else
  DEFAULTS_SRC="$DOTFILES_DEPLOY_SRC/muse/settings.json"
fi
MACHINE_SRC="$(dotfiles_muse_machine_json_path)"
SETTINGS_DST="$MUSE_DIR/settings.json"

if ! command -v python3 >/dev/null 2>&1; then
  log_error "python3 is required to merge Muse's settings.json."
  exit 1
fi

# merge_muse_settings <defaults> <machine> <dst> <dry_run>
# Layers <defaults> and then <machine> (skipped if absent) on top of the
# existing <dst>, which is a real file Muse itself writes to (read markers,
# consent records, mcpServers): every key neither layer names is kept as is.
# Prints "unchanged", "would-write" or "written". Never prints values — the
# file can hold credentials.
merge_muse_settings() {
  python3 - "$@" <<'PYEOF'
import json, os, stat, sys, tempfile

defaults_path, machine_path, dst, dry_run = sys.argv[1:5]


def load(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        sys.exit("cannot read %s: %s" % (path, e))
    if not isinstance(data, dict):
        sys.exit("%s is not a JSON object" % path)
    return data


def overlay(base, top):
    merged = dict(base)
    for key, value in top.items():
        if isinstance(value, dict) and isinstance(merged.get(key), dict):
            merged[key] = overlay(merged[key], value)
        else:
            merged[key] = value
    return merged


def canonical(data):
    return json.dumps(data, sort_keys=True)


# Write through a symlinked settings.json instead of replacing the link.
target = os.path.realpath(dst)
exists = os.path.lexists(target)
existing = load(target) if exists else {}
merged = overlay(existing, load(defaults_path))
if os.path.lexists(machine_path):
    merged = overlay(merged, load(machine_path))
# Muse refuses to start on a settings file without schema_version. It owns the
# value, so only supply it where there is none.
merged.setdefault("schema_version", 1)

if exists and canonical(merged) == canonical(existing):
    print("unchanged")
elif dry_run == "1":
    print("would-write")
else:
    mode = stat.S_IMODE(os.stat(target).st_mode) if exists else 0o600
    fd, tmp = tempfile.mkstemp(prefix=".settings.json.", dir=os.path.dirname(target))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(merged, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.chmod(tmp, mode)
        os.replace(tmp, target)
    finally:
        if os.path.lexists(tmp):
            os.unlink(tmp)
    print("written")
PYEOF
}

if ! _result="$(merge_muse_settings "$DEFAULTS_SRC" "$MACHINE_SRC" "$SETTINGS_DST" "${DRY_RUN:-0}")"; then
  log_error "muse deployment failed — $SETTINGS_DST was left as it was."
  exit 1
fi

case "$_result" in
  unchanged) log_info "Already up to date: $SETTINGS_DST" ;;
  would-write) log_info "[DRY-RUN] Would merge muse settings into $SETTINGS_DST" ;;
  *) log_ok "Merged muse settings into $SETTINGS_DST" ;;
esac

# --- Personal instructions (ADR DOC-2612130308 §3.3) ---
# Muse does not expand the `@~/.claude/CLAUDE.machine.md` import, and a
# ~/.config/muse/AGENTS.md replaces ~/.claude/CLAUDE.md instead of adding to
# it, so symlink a generated file that already holds both (as codex does).
GENERATED_AGENTS_MD="$(dotfiles_muse_agents_md_path)"
BASE_CLAUDE_MD="$DOTFILES_DEPLOY_SRC/claude/CLAUDE.md"
MACHINE_MD_PATH="$(dotfiles_machine_md_path)"
FAIL=0

if [ "${DRY_RUN:-0}" -eq 1 ]; then
  log_info "[DRY-RUN] Would generate: $GENERATED_AGENTS_MD (claude/CLAUDE.md + $MACHINE_MD_PATH)"
elif generate_codex_agents_md "$BASE_CLAUDE_MD" "$MACHINE_MD_PATH" "$GENERATED_AGENTS_MD"; then
  log_ok "Generated: $GENERATED_AGENTS_MD"
else
  log_error "Failed to generate: $GENERATED_AGENTS_MD"
  FAIL=1
fi

symlink_backup "$GENERATED_AGENTS_MD" "$MUSE_DIR/AGENTS.md" || FAIL=1

if [ "$FAIL" -ne 0 ]; then
  log_error "muse deployment completed with errors."
  exit 1
fi

log_ok "muse deployment complete."
log_info "Tip: after editing CLAUDE.machine.md, run 'persona --regen' to refresh Muse's AGENTS.md."
