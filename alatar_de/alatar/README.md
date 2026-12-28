# alatar template config

Vendored starting point seeded into the arch-vm guest at `~/.alatar2`
(linked as `~/.config/alatar`). Proves the module runner end to end:
`alatar install` installs `base` + `desktop`, links the vendored
default sway config, and tty1 auto-starts sway with swaybar.

- `desktop/packages` — vanilla sway, foot, wmenu, Xwayland, portals, fonts
- `desktop/_config/sway/config` — Arch sway default config
  (SwayFX header stripped)
- `desktop/bash/profile` — exec sway on VT1 login

Run `~/alatarinstall` in the guest: it runs the full `alatar install`
from `~/.alatar`, and the packages task syncs/upgrades pacman itself
when installs are pending (fresh cloud images ship a stale database
whose package versions mirrors have dropped).

Override with `ALATAR_VM_CONFIG_DIR=/path/to/config ./arch-vm`
(e.g. your personal `~/.config/alatar2`).
