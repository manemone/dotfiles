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

FONT_VERSION="v2.2.0"
FONT_URL="https://github.com/yuru7/udev-gothic/releases/download/$FONT_VERSION/UDEVGothic_NF_$FONT_VERSION.zip"
FONT_SHA256="45faeef7b5d8bc591bcc5887a2ca0c5fb9028066f18a5a52cd6f10b7d655ba37"
FONT_STYLES="Regular Bold Italic BoldItalic"
FONT_REG_KEY='HKCU\Software\Microsoft\Windows NT\CurrentVersion\Fonts'

# Nothing is symlinked: the files are only read while deploying. A dry run
# creates no generation, so `current` may not contain this tool yet (or
# holds older values) — preview from the source tree instead.
if [ "${DRY_RUN:-0}" -eq 1 ]; then
  CONF_DIR="$SCRIPT_DIR"
else
  CONF_DIR="$DOTFILES_DEPLOY_SRC/windows-terminal"
fi
DEFAULTS_JSON="$CONF_DIR/profile-defaults.json"
SCHEME_JSON="$CONF_DIR/dracula.json"

skip() {
  log_info "Skipping windows-terminal — $1"
  log_ok "windows-terminal deployment complete (nothing to do)."
  exit 0
}

log_hr
log_info "Deploying: windows-terminal (Windows Terminal appearance)"

# --- Locate %LOCALAPPDATA% on the Windows side ---
# DOTFILES_WT_LOCALAPPDATA overrides the lookup. It is for tests only: font
# registration still calls reg.exe and wslpath, which the tests stub.
if [ -n "${DOTFILES_WT_LOCALAPPDATA:-}" ]; then
  LOCALAPPDATA_DIR="$DOTFILES_WT_LOCALAPPDATA"
else
  # This tool writes outside $HOME, so replacing HOME does not sandbox it.
  # Treat a replaced HOME as a sandbox run and leave Windows alone.
  _real_home=$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6)
  if [ -n "$_real_home" ] && [ "$HOME" != "$_real_home" ]; then
    skip "HOME is not this user's home directory (sandbox run)."
  fi
  is_wsl || skip "not running under WSL."
  for _cmd in cmd.exe wslpath; do
    command -v "$_cmd" >/dev/null 2>&1 ||
      skip "$_cmd not found (Windows interop unavailable)."
  done
  # cmd.exe reads stdin, and complains when started from a Linux directory.
  _win_path=$(
    cd /mnt/c 2>/dev/null || cd /
    cmd.exe /d /c 'echo %LOCALAPPDATA%' </dev/null 2>/dev/null | tr -d '\r'
  )
  case "$_win_path" in
    ?:\\*) LOCALAPPDATA_DIR=$(wslpath -u "$_win_path") ;;
    *) skip "could not read %LOCALAPPDATA% from Windows." ;;
  esac
fi

# --- Find settings.json of every installed Windows Terminal ---
# Store, Store Preview and unpackaged builds keep it in different places.
set --
for _f in \
  "$LOCALAPPDATA_DIR/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json" \
  "$LOCALAPPDATA_DIR/Packages/Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe/LocalState/settings.json" \
  "$LOCALAPPDATA_DIR/Microsoft/Windows Terminal/settings.json"; do
  [ -f "$_f" ] && set -- "$@" "$_f"
done
[ "$#" -gt 0 ] ||
  skip "no settings.json under $LOCALAPPDATA_DIR (not installed, or never launched)."

command -v jq >/dev/null 2>&1 || {
  log_error "jq is required to edit settings.json. Install it and re-run."
  exit 1
}

# --- Font (per-user install, no administrator rights needed) ---
download_fonts() {
  _font_dir="$1"
  _work="$2"
  curl -fsSL -o "$_work/font.zip" "$FONT_URL" || {
    log_error "Failed to download: $FONT_URL"
    return 1
  }
  printf '%s  %s\n' "$FONT_SHA256" "$_work/font.zip" | sha256sum -c - >/dev/null 2>&1 || {
    log_error "Checksum mismatch for $FONT_URL — not installing."
    return 1
  }
  mkdir -p "$_font_dir" || return 1
  for _style in $FONT_STYLES; do
    _name="UDEVGothic35NFLG-$_style.ttf"
    # Keep an existing file: it may be another version, and in use.
    [ -f "$_font_dir/$_name" ] && continue
    unzip -q -j "$_work/font.zip" "*/$_name" -d "$_work" || return 1
    cp "$_work/$_name" "$_font_dir/$_name" || {
      rm -f "$_font_dir/$_name"
      return 1
    }
    log_ok "Installed font: $_font_dir/$_name"
  done
}

install_fonts() {
  _font_dir="$LOCALAPPDATA_DIR/Microsoft/Windows/Fonts"
  _missing=0
  for _style in $FONT_STYLES; do
    [ -f "$_font_dir/UDEVGothic35NFLG-$_style.ttf" ] || _missing=1
  done

  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    if [ "$_missing" -eq 1 ]; then
      printf '[DRY-RUN] download %s and install UDEV Gothic 35NFLG into %s\n' "$FONT_URL" "$_font_dir"
    fi
    printf '[DRY-RUN] register missing UDEV Gothic 35NFLG entries under %s\n' "$FONT_REG_KEY"
    return 0
  fi

  if [ "$_missing" -eq 1 ]; then
    _work=$(mktemp -d) || return 1
    download_fonts "$_font_dir" "$_work"
    _rc=$?
    rm -rf "$_work"
    [ "$_rc" -eq 0 ] || return 1
  fi

  for _style in $FONT_STYLES; do
    _value="UDEV Gothic 35NFLG $_style (TrueType)"
    reg.exe query "$FONT_REG_KEY" /v "$_value" </dev/null >/dev/null 2>&1 && continue
    _win_font=$(wslpath -w "$_font_dir/UDEVGothic35NFLG-$_style.ttf") || return 1
    reg.exe add "$FONT_REG_KEY" /v "$_value" /t REG_SZ /d "$_win_font" /f </dev/null >/dev/null || {
      log_error "Failed to register font: $_value"
      return 1
    }
    log_ok "Registered font: $_value"
  done
}

# --- Merge the appearance keys into one settings.json ---
# Only profiles.defaults and the Dracula entry of `schemes` are written.
# Everything else (profile list, GUIDs, key bindings, ...) is machine-specific
# and stays as it is.
merge_into() {
  jq --indent 4 --slurpfile defaults "$DEFAULTS_JSON" --slurpfile scheme "$SCHEME_JSON" '
    if (.profiles | type) != "object" then error("\"profiles\" is not an object") else . end
    | .profiles.defaults = ((.profiles.defaults // {}) * $defaults[0])
    | .schemes = ((.schemes // [])
        | if any(.[]; .name == $scheme[0].name)
          then map(if .name == $scheme[0].name then $scheme[0] else . end)
          else . + $scheme
          end)
  ' "$1"
}

# Settings on an individual profile win over profiles.defaults. They are the
# user's own choices, so report them instead of removing them.
report_overrides() {
  jq -r --slurpfile defaults "$DEFAULTS_JSON" '
    .profiles.list[]? as $p
    | [$defaults[0] | to_entries[]
        | select($p[.key] != null and ($defaults[0] * {(.key): $p[.key]}) != $defaults[0])
        | .key]
    | select(length > 0)
    | "\($p.name): \(join(", "))"
  ' "$1" | while IFS= read -r _line; do
    log_warn "This profile overrides the shared appearance — $_line"
  done
}

apply_settings() {
  _settings="$1"
  _new=$(mktemp) || return 1
  if ! merge_into "$_settings" >"$_new" || [ ! -s "$_new" ]; then
    log_error "Could not parse $_settings (comments or broken JSON?) — left unchanged."
    rm -f "$_new"
    return 1
  fi
  report_overrides "$_settings"

  if [ "$(jq -S . "$_settings")" = "$(jq -S . "$_new")" ]; then
    log_info "Already up to date: $_settings"
  elif [ "${DRY_RUN:-0}" -eq 1 ]; then
    printf '[DRY-RUN] update profiles.defaults and schemes in %s\n' "$_settings"
  else
    if [ "${BACKUP:-1}" -ne 0 ]; then
      _backup=$(backup_dst "$_settings")
      cp "$_settings" "$_backup" || {
        log_error "Failed to back up: $_settings"
        rm -f "$_new"
        return 1
      }
      log_warn "Backed up existing: $_settings → $_backup"
    fi
    # Write next to the target and rename, so Windows Terminal (which
    # reloads on change) never reads a half-written file.
    if ! cp "$_new" "$_settings.dotfiles-tmp" || ! mv -f "$_settings.dotfiles-tmp" "$_settings"; then
      log_error "Failed to write: $_settings"
      rm -f "$_new" "$_settings.dotfiles-tmp"
      return 1
    fi
    log_ok "Updated: $_settings"
  fi
  rm -f "$_new"
}

_status=0
install_fonts || _status=1
for _f in "$@"; do
  apply_settings "$_f" || _status=1
done

if [ "$_status" -eq 0 ]; then
  log_ok "windows-terminal deployment complete."
else
  log_error "windows-terminal deployment completed with errors."
fi
exit "$_status"
