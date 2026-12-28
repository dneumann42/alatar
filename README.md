# alatar

Shell module runner: installs modules from plain task files, in
dependency order, skipping work already done.

## Workspace

Alatar is the install system for a sibling-checkout workspace:
[ellipse](https://github.com/dneumann42/ellipse) (UI framework,
pinned at v0.2.0) with [plugnim](https://github.com/dneumann42/plugnim)
(plugin system, v0.2.0), this repo,
[alatar_bar](https://github.com/dneumann42/alatar_bar) (sway bar),
[gothivania](https://github.com/dneumann42/gothivania) and
[Koral](https://github.com/dneumann42/Koral). Every pin and the
system packages needed on a fresh machine are listed in ellipse's
[DEPENDENCIES.md](https://github.com/dneumann42/ellipse/blob/v0.2.0/DEPENDENCIES.md);
its `tools/bootstrap-workspace.sh` clones the pinned siblings.

## Layout

- `bin/alatar` — entry point; sources the libraries below.
- `lib/base.sh` — shared helpers: arg checks, dedupe, `_sudo`
  (prompt-once privilege escalation), path expansion.
- `lib/kv.sh` — `key=value` file parsing: comma lists, quoted
  values, paired commands (`file` + optional `content`,
  `link` + required `to`).
- `lib/dispatch.sh` — command/subcommand dispatch and generated
  help (docs are the comment blocks above command functions).
- `lib/module.sh` — `module list|add|run|status`, dependency
  resolution, per-subtask status.
- `lib/module-tasks/` — one script per subtask kind: `packages.sh`,
  `files.sh`, `repos.sh`, `units.sh`, `sysunits.sh`, `vars.sh`,
  `xdgdirs.sh`, `userunits.sh`
  (tidy lives in module.sh).
- `lib/director.sh` — placeholder command.

## Usage

    alatar module list
    alatar module add <name>
    alatar module run <name>
    alatar module status <name>
    alatar help [command...]

`module run` executes a module's `deps` first: every module named
there runs fully (recursively) before this module's own task files.
Subdirectories are submodules: `desktop` runs `desktop/bluetooth`,
`desktop/email`, and so on after its own files, and any module can be
named by path (`desktop/bluetooth`) or by its unique bare name
(`bluetooth`). Directories and files starting with `_` or `.` are
ignored everywhere (payload trees like `_config`); names ending
`.service`, `.timer`, `.path`, or `.target` are user units.
Subtasks whose status is `done` are skipped. `module status` prints
each subtask's status plus the module aggregate (`done`, `partial`,
`pending`, `failed`) and exits 0 only when done.

## Modules

A module is a directory under `$ALATAR_MODULES_HOME` containing task
files named by kind: `deps`, `packages`, `files`, `repos`, `tidy`.

- `deps` — one module name per line (legacy name: `dependencies`).
- `packages`, `files`, `tidy` — `key=value` records in the kv
  format: comma-separated lists, values may be double- or
  single-quoted, `#` comments and blank lines separate records.
- `files` commands: `directory=<path>`, `file=<path>` with optional
  following `content=<text>`, `link=<source>` with required
  following `to=<dest>`. Paths expand `~` and `$VAR`; relative
  paths resolve against the module directory. Existing files are
  never overwritten.

Status markers live in the cache, not the module directory:
`$ALATAR_CACHE_HOME/alatar/modules/<module>/<subtask>`
(defaults to `$XDG_CACHE_HOME` or `~/.cache`). Clearing the cache
makes every module look pending again.

Elevation: helpers that need root go through `_sudo` in base.sh,
which prompts once per credential window and is a no-op when
already root. Commands that elevate themselves (pakku, makepkg)
must never be wrapped.

## Testing

    make test   # hermetic smoke harness (fake pacman/pakku/systemd, sandbox HOME)
    make vm     # boot a plain Arch VM; config seed bootstraps it

The VM seeds the vendored template config (`alatar_de/alatar/` —
vanilla sway + foot + wmenu + swaybar) at guest `~/.alatar2`, linked
as `~/.config/alatar`. Set `ALATAR_VM_CONFIG_DIR` to override (e.g.
your personal `~/.config/alatar2`). In the guest, `~/alatarinstall`
runs the full install end to end (the packages task syncs pacman when
installs are pending); tty1 then auto-starts sway.

The smoke harness mounts this checkout at `$HOME/.alatar` and a copy of
`~/.config/alatar2` at `$HOME/.config/alatar` in a sandbox HOME, then
proves the whole module tree runs end to end there.

## Environment

- `ALATAR_HOME` — install dir (default: `bin/`'s parent).
- `ALATAR_MODULES_HOME` — module root (default: `~/.config/alatar/`).
- `ALATAR_CACHE_HOME` — status cache root (default: XDG cache).