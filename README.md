# dotfiles

Easily deployable, cross-platform dotfiles managed with [mise](https://mise.jdx.dev).

## Supported Tools

| Tool | Description | Plugin Manager |
|---|---|---|
| **Zsh** | Shell | [Antidote](https://github.com/mattmc3/antidote) |
| **NeoVim** | Editor | [lazy.nvim](https://github.com/folke/lazy.nvim) |
| **tmux** | Terminal multiplexer | — (built-in) |
| **bin** | Custom CLI tools (ocw, claude-ds, ocw-meter, persona, dfup, dfdown, herdr-resume, rebootctl) | — (standalone scripts) |
| **claude** | Claude Code config | — (built-in) |
| **skills** | AI agent skills, shared across Claude Code / Codex / OpenCode | — (built-in) |
| **codex** | Codex CLI global instructions (`AGENTS.md` symlinked from a generated concatenation of `claude/CLAUDE.md` + machine-local personalization) | — (built-in) |
| **opencode** | OpenCode global instructions (`AGENTS.md` symlinked from `claude/CLAUDE.md`; `opencode.json` wires in machine-local personalization) | — (built-in) |
| **grok** | Grok CLI machine-local personalization (`~/.grok/rules/`) and default settings (`~/.grok/managed_config.toml`); instructions, skills and hooks are read by Grok from `~/.claude` | — (built-in) |
| **muse** | Muse Code default and machine-local settings, merged into `~/.config/muse/settings.json`; `~/.config/muse/AGENTS.md` symlinked to a generated file (`claude/CLAUDE.md` + machine-local personalization) | — (needs python3) |
| **windows-terminal** | Windows Terminal appearance on WSL2 (Dracula, UDEV Gothic, opacity), merged into Windows-side `settings.json`; installs the font | — (needs jq, curl, unzip) |

## Supported Platforms

- **macOS** — Apple Silicon (arm64) and Intel (x86_64)
- **Linux** — Ubuntu / Debian
- **WSL2** — Windows Subsystem for Linux 2

## Prerequisites

| Tool | Why | Install |
|---|---|---|
| **git** | Clone the repo, plugin management | Built-in on most systems |
| **curl** | Bootstrap scripts | Built-in on most systems |
| **mise** | Runtime version manager (NeoVim, Python, Node.js, Ruby, Rust, ripgrep, fd, lazygit) | `curl https://mise.run \| sh` |

## Quick Start

```bash
# 1. Clone the repository
git clone https://github.com/manemone/dotfiles.git ~/.dotfiles
cd ~/.dotfiles

# 2. Install managed runtimes
mise trust
mise install

# 3. Install platform-specific system packages
# macOS (Homebrew):
brew bundle --file Brewfile
# macOS without Homebrew (e.g. Intel Macs; zsh / git / curl ship with macOS,
# so only tmux is missing — tmux/deploy.sh tries mise, then MacPorts, itself):
mise use -g tmux        # or: sudo port install tmux

# Linux / WSL:
sudo apt update && sudo apt install $(cat apt-packages.txt)

# 4. Deploy all dotfiles
./deploy-all.sh
```

### deploy-all.sh Options

```bash
./deploy-all.sh                          # Interactive mode — asks before each tool
./deploy-all.sh --dry-run                # Preview what would be done (no changes)
./deploy-all.sh --force                  # Skip all confirmation prompts
./deploy-all.sh --only zsh,nvim          # Deploy specific tools (comma-separated)
./deploy-all.sh --backup                 # Back up existing config files (default)
./deploy-all.sh --no-backup              # Overwrite without backing up
./deploy-all.sh --status                 # Show what's currently deployed (read-only)
./deploy-all.sh --rollback [id]          # Switch current back to the previous (or given) generation
./deploy-all.sh --dev                    # Point current at this working tree (live-edit mode)
./deploy-all.sh --adopt-state            # Copy back state file writeback (e.g. nvim/lazy-lock.json) into the repo
```

Options can be combined:
```bash
./deploy-all.sh --dry-run --only tmux
./deploy-all.sh --force --only zsh,nvim --no-backup
```

`--status` / `--rollback` / `--dev` / `--adopt-state` bypass the normal generation-build/deploy
flow (see
[docs/adr/DOC-2608040229_deploy-distribution-method.md](docs/adr/DOC-2608040229_deploy-distribution-method.md))
and cannot be combined with each other or with `--only` / `--force` / `--backup` / `--no-backup` —
`--dry-run` is the only modifier they accept. `--status` has no side effects and is
safe to run against your real `$HOME`; `--rollback` and `--dev` actually repoint
`current`, so preview them with `--dry-run` first.

Some tools (e.g. lazy.nvim) write back through their `$HOME` symlink — `:Lazy update` rewrites
`~/.config/nvim/lazy-lock.json`, which is really a symlink into the running generation, not this
checkout. A plain deploy refuses to build a new generation if such writeback hasn't been adopted
into the repo yet (it would otherwise be silently discarded); run `--adopt-state` to copy it back,
review/commit it, then deploy normally. See
[nvim/README.md](nvim/README.md#updating-the-plugin-lockfile) and
[docs/reference/DOC-2608040805_配布実体運用ガイド.md](docs/reference/DOC-2608040805_配布実体運用ガイド.md)
for details.

## Development Setup

If you're contributing to this repository (not just deploying it), enable the
pre-commit quality gate (shellcheck, shfmt, DOC-ID checks, a deploy dry-run).
The only tool this requires is [uv](https://docs.astral.sh/uv/):

```bash
uv tool install pre-commit
pre-commit install
```

From then on, `pre-commit run --all-files` runs most of the checks CI runs.
Deploy-related changes should additionally be verified with
`tests/deploy_smoke.sh`, which exercises `deploy-all.sh` against a sandboxed
`$HOME` (never your real one). See
[docs/design/DOC-2608020715-b_テスト方針.md](docs/design/DOC-2608020715-b_テスト方針.md)
for details. `bin/` changes should additionally be verified with
`python3 -m unittest discover -s bin/tests -v`; this is not part of
`pre-commit` (193 tests, ~40s) but runs on every PR via the `bin-tests` CI job.

## Directory Structure

```
~/.dotfiles/
├── AGENTS.md                  # Rules for AI agents developing this repo
├── CLAUDE.md                  # Entry point for Claude Code (imports AGENTS.md)
├── opencode.json              # Entry point for opencode (points to AGENTS.md + docs/design/)
├── .claude/
│   ├── pr-review.yml          # PR review workflow config (lint_cmd / test_cmd)
│   └── settings.json          # Permissions for AI agents in this repo (not the deployed claude/)
├── copier.yml                 # copier entry for templates/repo-baseline (at the root so `copier update` works)
├── deploy-all.sh              # Unified deployment orchestrator
├── uninstall.sh               # Clean removal of known symlinks, restores backups where available
├── Brewfile                   # macOS Homebrew packages (zsh, tmux, git, curl). Optional: without Homebrew see Quick Start
├── apt-packages.txt           # Linux APT packages
├── .mise.toml                 # Runtime versions (python, node, ruby, rust, neovim, ripgrep, fd, lazygit)
├── .gitignore                 # Git ignore rules
├── LICENSE                    # MIT License
├── docs/                      # Design docs, ADRs, coding/PR conventions, umbrella-branch plans
│   ├── README.md              # Index: quick nav, DOC-ID registry, folder rules
│   ├── design/                # Active design docs (PR conventions, shell coding policy, test policy)
│   ├── adr/                   # Accepted architecture decision records (do not change once accepted)
│   ├── planning/              # Umbrella-branch plans and roadmaps (historical once merged)
│   └── reference/             # Operational references kept current (schemas, runbooks)
├── tools/                     # Repo-internal dev tools, not deployed to $HOME (unlike bin/)
│   └── doc-id/                # DOC-ID assign/check/verify CLI (Ruby stdlib only)
├── templates/                 # Copier templates distributed to OTHER repositories (independent of dotfiles itself)
│   └── repo-baseline/         # AGENTS.md/CLAUDE.md/opencode.json/pre-commit/DOC-ID/CI baseline; self-contained
├── shared/
│   └── helpers.sh             # Shared shell functions (logging, symlinks, platform detection)
├── bin/
│   ├── ocw                    # Git worktree manager with Herdr integration (workspace joins the repo's worktree group; --label also names the panes' Claude sessions; only the pane needed now starts its agent, `ocw agent` starts the rest; `ocw self-compact` lets a commander or an implementer compact its own pane)
│   ├── claude-ds              # Claude Code via DeepSeek API wrapper
│   ├── ocw-meter              # LLM cost / Claude quota observability (report auto-ingests; prune-diagnostics writes)
│   ├── persona                # Edit CLAUDE.machine.md + regenerate Codex's AGENTS.md (single entry point)
│   ├── dfup                   # Upload ~/dfxfer/<host>/out/ to <host>:~/dfxfer/inbox/ (one-way rsync, run locally)
│   ├── dfdown                 # Download <host>:~/dfxfer/outbox/ to ~/dfxfer/<host>/in/ (one-way rsync, run locally)
│   ├── rebootctl              # Windows reboot recovery entry (status / setup / boot)
│   ├── dfxfer-lib.sh          # Shared plumbing for dfup / dfdown (sourced by path, not symlinked into ~/bin)
│   ├── tests/                 # Python unit tests for ocw-meter etc. (bin/tests/lint.sh + unittest suite)
│   ├── prices/                # Price tables used for cost calculation
│   ├── deploy.sh              # bin deployment script
│   └── README.md
├── claude/
│   ├── CLAUDE.md              # Claude Code global personal instructions (personalization imports CLAUDE.machine.md by path)
│   ├── settings.json          # Claude Code base settings (no machine-specific config)
│   ├── settings.machine.json.example  # Template for machine-specific overrides
│   ├── hooks/                 # git-guard.sh (PreToolUse), compact-reminder.sh (PostToolUse; nudges implementer panes to consider self-compact)
│   ├── deploy.sh              # claude deployment script
│   └── README.md
├── skills/
│   ├── pr-review-loop/        # PR review cycle automation
│   ├── pr-group-review/       # Reviewing others' (multi-repo) PR groups as a reviewer; comment-only
│   ├── pr-group-request/      # Preparing your own (multi-repo) PR group for review by others
│   ├── umbrella-orchestrator/ # Umbrella-branch grandchild lifecycle
│   ├── umbrella-handoff/      # Consultation-to-commander handoff automation
│   ├── figma-design-workflow/ # Working an external Figma source in an umbrella: roles, per-item flow, safety, patterns, audit script, handoff to implementation
│   ├── screen-design-lifecycle/ # Stages around the Figma work: starting a screen, feedback intake, decisions and numbering, handoff documents, post-demo inbox
│   ├── repo-baseline/         # Applying the repo-baseline copier template
│   ├── ocw/                   # Points AI agents to `ocw help <topic>` instead of reading bin/ocw
│   ├── worktree-cleanup/      # Scope-aware worktree cleanup with human approval before deletion
│   ├── control-tower/         # Always-on reboot control conversation: notifies recovery results, patrols for pending reboots, handles status/resume/stop from the Claude app
│   ├── deploy.sh              # skills deployment script (all agents, auto-detected)
│   └── README.md
├── codex/
│   ├── deploy.sh               # Generates AGENTS.md (claude/CLAUDE.md + CLAUDE.machine.md concatenated) and symlinks ~/.codex/AGENTS.md to it
│   └── README.md
├── grok/
│   ├── managed_config.toml     # Default settings, written to ~/.grok/managed_config.toml
│   ├── deploy.sh               # Symlinks CLAUDE.machine.md into ~/.grok/rules/ and writes managed_config.toml
│   └── README.md
├── muse/
│   ├── settings.json           # Default settings merged into ~/.config/muse/settings.json
│   ├── deploy.sh               # Merges default + machine-local settings
│   └── README.md
├── windows-terminal/
│   ├── profile-defaults.json   # Appearance keys merged into profiles.defaults
│   ├── dracula.json            # Color scheme (copy of dracula/windows-terminal, MIT)
│   ├── deploy.sh               # Installs the font and merges into Windows Terminal's settings.json (WSL only)
│   └── README.md
├── opencode/
│   ├── opencode.json           # instructions: ["~/.claude/CLAUDE.machine.md"] (machine-local personalization)
│   ├── deploy.sh               # Symlinks ~/.config/opencode/AGENTS.md → claude/CLAUDE.md, and opencode.json
│   └── README.md
├── zsh/
│   ├── .zshrc                 # Shell configuration
│   ├── .zsh_plugins.txt       # Antidote plugin declarations
│   ├── deploy.sh              # Zsh deployment script
│   └── README.md
├── nvim/
│   ├── init.lua               # NeoVim entry point (lazy.nvim bootstrap)
│   ├── lazy-lock.json         # Plugin version lockfile
│   ├── deploy.sh              # NeoVim deployment script
│   ├── lua/
│   │   ├── config/            # Core settings (options, keymaps, autocmds)
│   │   └── plugins/           # Plugin specs (lsp, telescope, treesitter, etc.)
│   └── README.md
└── tmux/
    ├── tmux.conf              # tmux configuration
    ├── deploy.sh              # tmux deployment script
    └── README.md
```

## How deployment works

`$HOME` never links directly into this checkout. `./deploy-all.sh` copies the tool
directories into a dated **generation** directory under
`${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/generations/`, points a `current`
symlink at it, and every tool's `deploy.sh` links `$HOME` through `current` — never
through the generation directory directly. Re-running deploy creates a new
generation and swaps `current` over; the last few generations are kept (default 3,
override with `DOTFILES_KEEP_GENERATIONS`) so a broken deploy can be undone with
`--rollback` instead of git surgery. Editing this checkout after a deploy has no
effect on `$HOME` unless you're in dev mode (see below) — `$HOME` reads from the
generation snapshot, not the live working tree.

There are two exceptions: `~/.claude/settings.machine.json` and
`~/.claude/CLAUDE.machine.md` both link straight to a fixed path directly
under the canonical prefix (a sibling of `generations/` and `current`, not
inside any generation), because they hold git-untracked, machine-specific
Claude Code settings (permissions/hooks and personality personalization —
tone, pronouns, character, etc. — respectively) that must survive regardless
of which generation is current or which worktree last deployed.

Editing `CLAUDE.machine.md` takes effect immediately — Claude Code's `@`
import reads it directly through the symlink, no redeploy needed. Editing
`settings.machine.json` still requires a redeploy: `claude/deploy.sh` merges
it into a generated `~/.claude/settings.json`, so the fixed-path file alone
isn't what Claude Code reads. See [claude/README.md](claude/README.md) §4.

`~/.codex/AGENTS.md` follows the same "fixed path outside any generation"
shape, but for a different reason: it isn't machine-specific human data to
preserve, it's a *build artifact* — `claude/CLAUDE.md` + `CLAUDE.machine.md`
concatenated into a real file, because Codex has no import mechanism that
reads a second file the way Claude Code and OpenCode do (see
[codex/README.md](codex/README.md)). It's still not tied to any one
generation's lifecycle for the usual reason (nothing to derive it from would
survive deploying from a worktree without a `CLAUDE.machine.md` of its own),
but unlike the two files above, `uninstall.sh` removes it (it's disposable
and cheaply regenerated) rather than protecting it. Run `persona` (or
`persona --regen`) to regenerate it without a redeploy — see
[bin/README.md](bin/README.md) §3.4.

See
[docs/adr/DOC-2608040229_deploy-distribution-method.md](docs/adr/DOC-2608040229_deploy-distribution-method.md)
for the full rationale, and
[docs/reference/DOC-2608040805_配布実体運用ガイド.md](docs/reference/DOC-2608040805_配布実体運用ガイド.md)
for day-to-day operations (inspecting what's deployed, rolling back, entering/leaving
dev mode, recovering a broken symlink, migrating an older machine).

## Working on this checkout: dev mode and worktrees

Because `$HOME` normally reads from a copied generation, edits to this checkout
(including in a linked `git worktree` created by `git worktree add` or `ocw`) do
**not** reach `$HOME` until you re-deploy. If you want live-edit behavior instead —
useful while iterating on a config change — use dev mode:

```bash
./deploy-all.sh --dev
```

This points `current` directly at this working tree (no generation is created), so
edits take effect immediately, matching how earlier versions of this repo always
behaved. The tradeoff dev mode brings back: if `current` points at a **linked**
worktree and that worktree is removed (`ocw rm`, `git worktree remove`), every
`$HOME` symlink breaks the moment it disappears. `--dev` warns when this applies:

```
[WARN] This working tree is a linked git worktree:
[WARN]   /path/to/dotfiles/my-feature
[WARN] Dev mode makes $HOME resolve directly into it via current. Removing this
[WARN] worktree (e.g. 'ocw rm') will break every $HOME symlink until you switch
[WARN] back to generation mode.
```

A related but separate, purely informational notice can show up any time
`deploy-all.sh` or a standalone `<tool>/deploy.sh` is run from a linked
worktree (not `uninstall.sh`, which never deploys and so never prints it):
a "Deploying from a linked git worktree" notice naming the worktree. This is
just FYI in generation mode — `$HOME` symlinks resolve through the
distributed generation (via `current`), not through the worktree directly,
so removing the worktree afterward does **not** break them. Only dev mode
actually makes the worktree's removal break `$HOME` symlinks, as described
above.

```
[WARN] Deploying from a linked git worktree:
[WARN]   /path/to/dotfiles/my-feature
[WARN] $HOME symlinks resolve through the distributed generation (via
[WARN] `current`), not through this worktree directly, so removing the
[WARN] worktree afterward will NOT break them. (The exception is dev
[WARN] mode: '--dev' points $HOME directly at whichever tree is
[WARN] current, and prints its own warning for that.)
[WARN] Main worktree: /path/to/dotfiles/master
[WARN] Silence this with DOTFILES_QUIET_WORKTREE_WARNING=1.
```

Re-run `./deploy-all.sh` (without `--dev`) to leave dev mode and go back to the
default, safer generation mode — this also fixes any symlinks a removed dev-mode
worktree left broken. Set `DOTFILES_QUIET_WORKTREE_WARNING=1` to silence the
warning. To check what's currently deployed (generation vs. dev mode, and whether
any `$HOME` symlink is broken) without side effects:

```bash
./deploy-all.sh --status
```

## Uninstalling

```bash
./uninstall.sh               # Interactive — asks before each tool
./uninstall.sh --force       # Skip confirmations
./uninstall.sh --dry-run     # Preview without changes
./uninstall.sh --only tmux   # Uninstall a specific tool
```

The uninstall script removes **known symlinks**, restores backed-up config files
(`*.backup`), and — once no remaining tool still references it — cleans up the
distribution artifacts themselves (the `generations/` directory, the scratch `.tmp/`
directory, and the `current` symlink). If `current` is in dev mode (pointing at a
working tree), `generations/` / `.tmp/` / `current` are still cleaned up as usual;
the working tree `current` points at is protected and never touched. The canonical
prefix itself is only removed once empty, and it stays non-empty on any machine
that has created `settings.machine.json`, `CLAUDE.machine.md` (see
[claude/README.md](claude/README.md) §4) or `muse-settings.machine.json` (see
[muse/README.md](muse/README.md)): those files are machine-specific, not
distribution artifacts, so uninstall deliberately leaves them — and the prefix
they live in — in place rather than deleting them.
See each tool's deploy script for the full list of files it creates.

## Next Steps

See each tool's README for detailed configuration and troubleshooting:

- [bin/README.md](bin/README.md) — CLI tools (ocw worktree manager, claude-ds DeepSeek wrapper, ocw-meter observability, persona personalization editor, dfup/dfdown file handoff, rebootctl reboot recovery)
- [claude/README.md](claude/README.md) — Claude Code config, machine-specific customization
- [skills/README.md](skills/README.md) — AI agent skills and how they reach Claude Code, Codex and OpenCode
- [codex/README.md](codex/README.md) — Codex CLI global instructions (generated concatenation of claude/CLAUDE.md + machine-local personalization)
- [opencode/README.md](opencode/README.md) — OpenCode global instructions, machine-local personalization
- [grok/README.md](grok/README.md) — Grok CLI personalization, default settings and per-machine setup (folder trust, Herdr)
- [muse/README.md](muse/README.md) — Muse Code default and machine-local settings
- [windows-terminal/README.md](windows-terminal/README.md) — Windows Terminal appearance (WSL2), what it changes on the Windows side and how to restore
- [zsh/README.md](zsh/README.md) — shell setup, plugin management, aliases, version managers
- [nvim/README.md](nvim/README.md) — editor setup, LSP servers, keybindings, plugins
- [tmux/README.md](tmux/README.md) — multiplexer setup, Vim-style keybindings, clipboard
- [docs/README.md](docs/README.md) — documentation index (ADRs, umbrella-branch plans, operational references)
