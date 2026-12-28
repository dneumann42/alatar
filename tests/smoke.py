#!/usr/bin/env python3
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


TOOL = r'''#!/usr/bin/env python3
import json, os, shutil, sys
from pathlib import Path
tool = Path(sys.argv[0]).name
args = sys.argv[1:]
state_path = Path(os.environ["ALATAR_TEST_STATE"])
with state_path.with_suffix(".log").open("a") as log:
    print(json.dumps([tool, *args]), file=log)
state = json.loads(state_path.read_text()) if state_path.exists() else {}
for k in ("packages", "apps", "enabled", "active"):
    state.setdefault(k, [])
code = 0
if tool in {"sudo", "pkexec"}:
    if args and args[0] in ("-v", "-n"):
        pass
    elif args:
        os.execv(shutil.which(args[0]) or args[0], args)
elif tool in {"pacman", "paru", "pakku"}:
    names = args[args.index("--") + 1:] if "--" in args else [a for a in args[1:] if not a.startswith("-")]
    if "-Qk" in args:
        print(f"{names[0]}: 10 total files, 0 missing files")
    elif "-Q" in args:
        code = int(names[0] not in state["packages"]) if names else 1
    elif "-U" in args:
        for n in names:
            b = Path(n).name.split(".pkg.tar.")[0].rsplit("-", 3)[0]
            if b not in state["packages"]: state["packages"].append(b)
    elif any(a.startswith("-S") for a in args):
        for n in names:
            if n not in state["packages"]: state["packages"].append(n)
elif tool == "curl":
    out = args[args.index("-o") + 1]
    srcdir = Path(os.environ.get("FIXTURE_TAR_DIR", ""))
    candidate = srcdir / args[-1].rsplit("/", 1)[-1] if str(srcdir) else None
    if candidate is not None and candidate.exists():
        Path(out).write_bytes(candidate.read_bytes())
    else:
        os.execv("/usr/bin/curl", ["curl", *args])
elif tool == "flatpak":
    if args and args[0] == "info":
        code = int(args[-1] not in state["apps"])
    elif args and args[0] == "install":
        for n in args[args.index("flathub") + 1:]:
            if n not in state["apps"]: state["apps"].append(n)
elif tool == "git":
    if args and args[0] == "clone":
        d = Path(args[-1]); d.mkdir(parents=True, exist_ok=True)
        name = Path(args[-2]).name.removesuffix(".git")
        (d / f"{name}-1.0-1-x86_64.pkg.tar.zst").write_text("pkg")
elif tool == "makepkg":
    parent = Path.cwd().parent.name
    name = parent.removeprefix("alatar-aur-").rsplit(".", 1)[0]
    Path(f"{name}-1.0-1-x86_64.pkg.tar.zst").write_text("pkg")
elif tool == "systemctl":
    scope = "user:" if args and args[0] == "--user" else "system:"
    rest = args[1:] if scope == "user:" else args
    argv = [a for a in rest if not a.startswith("-")]
    verb = argv[0] if argv else ""
    unit = scope + (argv[-1] if len(argv) > 1 else "")
    if verb == "is-enabled":
        if argv[-1].endswith(".target"):
            print("static")
        elif unit in state["enabled"]:
            print("enabled")
        else:
            print("disabled"); code = 1
    elif verb == "is-active":
        print("active" if unit in state["active"] else "inactive")
        code = 0 if unit in state["active"] else 3
    elif verb == "enable":
        if unit not in state["enabled"]: state["enabled"].append(unit)
        if "--now" in rest and unit not in state["active"]: state["active"].append(unit)
    elif verb == "start":
        if unit not in state["active"]: state["active"].append(unit)
    elif verb == "show-environment":
        pass
state_path.write_text(json.dumps(state))
sys.exit(code)
'''


def write(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body)
    return path


def make_tools(root, sub="bin"):
    tools = root / sub
    tools.mkdir(parents=True, exist_ok=True)
    command = write(tools / "fake-tool", TOOL)
    command.chmod(0o755)
    for name in ("sudo", "pkexec", "pacman", "paru", "pakku", "flatpak", "git", "makepkg", "systemctl", "curl"):
        (tools / name).symlink_to(command)
    return tools


def make_env(home, tools, state, extra=None):
    env = dict(os.environ)
    for key in list(env):
        if key.startswith("ALATAR_"):
            env.pop(key)
    env.update({
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_DATA_HOME": str(home / ".local/share"),
        "XDG_CACHE_HOME": str(home / ".cache"),
        "ALATAR_TEST_STATE": str(state),
        "PATH": f"{tools}:{os.environ['PATH']}",
    })
    if extra:
        env.update(extra)
    return env


def cli(binary, env, *args, expect=0):
    proc = subprocess.run([str(binary), *args], env=env, capture_output=True,
                          text=True, timeout=60)
    assert proc.returncode == expect, (args, proc.returncode, proc.stdout, proc.stderr)
    return proc


def tool_log(state):
    log = state.with_suffix(".log")
    if not log.exists():
        return []
    return [json.loads(line) for line in log.read_text().splitlines() if line.strip()]


def tool_state(state):
    return json.loads(state.read_text()) if state.exists() else {}


def privileged(calls, rest):
    return any(c[0] in ("sudo", "pkexec") and c[1:] == rest for c in calls)


def smoke(root, repo):
    tools = make_tools(root)
    fixtures = root / "modules"
    conf = write(root / "pacman.conf", "[options]\n#[multilib]\n#Include = /example/mirrorlist\n")
    orig_conf = conf.read_text()

    write(fixtures / "pacman/repos", "multilib\n")
    write(fixtures / "base/deps", "pacman\n")
    write(fixtures / "base/packages", """name=fixture-core
source=arch
before=1
tags=system,test

name=fixture-two
source=aur
assume="scenefx0.5,sway=1:1.12-4"
""")
    write(fixtures / "desktop/deps", "base\n")
    write(fixtures / "desktop/packages", 'name=fixture-desktop\nsource=arch\nassume="scenefx0.5,sway=1:1.12-4"\n')
    write(fixtures / "desktop/files", """directory=~/seed,~/seed/sub
file=~/seed/personal.txt
content="hello from alatar"
file=~/seed/empty.txt
link=~/seed/personal.txt
to=~/seed/link.txt
""")
    write(fixtures / "desktop/child/files", "directory=~/seed/child\n")
    write(fixtures / "desktop/_hidden/files", "directry=~/nope\n")
    write(fixtures / "desktop/notes.txt", "payload\n")
    write(fixtures / "desktop/daemon.service",
          "[Service]\nType=simple\nExecStart=/bin/true\n[Install]\nWantedBy=default.target\n")
    write(fixtures / "desktop/wallpaper.service",
          "[Unit]\nPartOf=sway-session.target\n[Service]\nType=exec\nExecStart=/bin/true\n"
          "[Install]\nWantedBy=sway-session.target\n")
    write(fixtures / "desktop/sway-session.target", "[Unit]\n")
    write(fixtures / "bt/sysunits", "unit=fixture-sys.service\n")
    write(fixtures / "personal/vars",
          "name=TEST_EMAIL\nprompt=Mail\n\nname=TEST_NAME\nprompt=Name\ndefault=Ada\n")
    write(fixtures / "personal/files",
          'file=~/note.txt\ncontent="mail=$TEST_EMAIL name=$TEST_NAME!"\n'
          "mime=text/html\ndefault=waterfox.desktop\n\n"
          "mime=application/pdf\ndefault=org.pwmt.zathura-pdf-mupdf.desktop\n")
    write(fixtures / "personal/xdgdirs", "")
    write(fixtures / "personal/userunits", "unit=ssh-agent.socket\n")
    import hashlib
    import io
    import tarfile

    def make_tar(version):
        data = f"#!/bin/sh\necho fixturetest {version}\n".encode()
        info = tarfile.TarInfo(f"fixture-{version}/bin/fixturetest")
        info.size = len(data)
        info.mode = 0o755
        info.mtime = 0
        path = root / f"fixture-{version}.tar.xz"
        with tarfile.open(path, "w:xz") as tf:
            tf.addfile(info, io.BytesIO(data))
        return hashlib.sha256(path.read_bytes()).hexdigest()

    tar123 = make_tar("1.2.3")
    tar124 = make_tar("1.2.4")
    tar_dir = root / "tarballs"
    tar_dir.mkdir(exist_ok=True)
    shutil.copy(root / "fixture-1.2.3.tar.xz", tar_dir)
    shutil.copy(root / "fixture-1.2.4.tar.xz", tar_dir)

    def write_binary_packages(version, sha):
        write(fixtures / "bintest/packages", f"""$version={version}
$sha256={sha}

name=fixturetest
source=binary
version=$version
url=https://fixture.invalid/fixture-$version.tar.xz
sha256=$sha256
prefix=~/.local/share/fixture-$version
""")

    write_binary_packages("1.2.3", tar123)

    write(fixtures / "cycle/deps", "other\n")
    write(fixtures / "other/deps", "cycle\n")
    write(fixtures / "brokenlink/files", "link=~/nowhere.txt\n")
    write(fixtures / "bogus/files", "directry=~/nope\n")

    home = root / "home"
    (home / ".config").mkdir(parents=True)
    (home / ".alatar").symlink_to(repo, target_is_directory=True)
    (home / ".config/alatar").symlink_to(fixtures, target_is_directory=True)
    state = root / "state.json"
    env = make_env(home, tools, state, {
        "ALATAR_MODULES_HOME": str(fixtures),
        "ALATAR_PACMAN_CONF": str(conf),
        "TEST_EMAIL": "smoke@example.test",
        "FIXTURE_TAR_DIR": str(tar_dir),
    })
    binary = home / ".alatar/bin/alatar"

    listing = cli(binary, env, "module", "list").stdout
    assert "desktop/child" in listing.splitlines(), listing
    assert "_hidden" not in listing, listing

    before = cli(binary, env, "module", "status", "desktop", expect=1)
    assert "desktop: pending" in before.stdout, before.stdout
    assert "packages: pending" in before.stdout, before.stdout

    run = cli(binary, env, "module", "run", "desktop")
    assert "ignoring unknown file notes.txt" in run.stderr, run.stderr
    assert not (home / "nope").exists()

    assert (home / "seed").is_dir() and (home / "seed/sub").is_dir()
    assert (home / "seed/child").is_dir()
    assert (home / "seed/personal.txt").read_text() == "hello from alatar\n"
    assert (home / "seed/empty.txt").read_text() == ""
    assert (home / "seed/link.txt").readlink() == home / "seed/personal.txt"
    marker = home / ".cache/alatar/modules/desktop/files"
    assert marker.read_text() == "done\n", marker

    assert "[multilib]" in conf.read_text() and "#[multilib]" not in conf.read_text()
    assert "Include = /example/mirrorlist" in conf.read_text()
    assert Path(str(conf) + ".alatar").read_text() == orig_conf

    st = tool_state(state)
    assert {"fixture-core", "fixture-two", "fixture-desktop"} <= set(st["packages"]), st
    calls = tool_log(state)
    assert privileged(calls, ["pacman", "-S", "--needed", "--noprogress", "--noconfirm", "--", "fixture-core"]), calls
    pakku_args = ["pakku", "-S", "--needed", "--noconfirm",
                  "--assume-installed", "scenefx0.5", "--assume-installed", "sway=1:1.12-4", "--"]
    assert pakku_args + ["fixture-two"] in calls, calls
    assert pakku_args + ["fixture-desktop"] in calls, calls
    assert not any(c[0] in ("sudo", "pkexec") and c[1:2] == ["pakku"] for c in calls), calls

    udir = home / ".config/systemd/user"
    for unit in ("daemon.service", "wallpaper.service", "sway-session.target"):
        assert (udir / unit).is_file(), unit
    calls = tool_log(state)
    assert ["systemctl", "--user", "enable", "daemon.service"] in calls, calls
    assert ["systemctl", "--user", "enable", "wallpaper.service"] in calls, calls
    assert not any(c[0] == "systemctl" and "wallpaper.service" in c and "start" in c for c in calls), calls

    after = cli(binary, env, "module", "status", "desktop")
    assert "desktop: done" in after.stdout, after.stdout

    again = cli(binary, env, "module", "run", "desktop")
    assert "already done, skipping" in again.stderr, again.stderr

    (home / "seed/personal.txt").write_text("user edit\n")
    shutil.rmtree(home / ".cache/alatar")
    cli(binary, env, "module", "run", "desktop")
    assert (home / "seed/personal.txt").read_text() == "user edit\n"

    cli(binary, env, "module", "run", "bt")
    st = tool_state(state)
    assert "system:fixture-sys.service" in st["enabled"], st
    assert privileged(tool_log(state), ["systemctl", "enable", "--now", "fixture-sys.service"])

    cli(binary, env, "module", "run", "personal")
    assert (home / "note.txt").read_text() == "mail=smoke@example.test name=Ada!\n"
    assert "vars: done" in cli(binary, env, "module", "status", "personal").stdout
    assert (home / "Documents").is_dir() and (home / "Videos").is_dir()
    mimeapps = (home / ".config/mimeapps.list").read_text()
    assert "text/html=waterfox.desktop" in mimeapps, mimeapps
    assert "application/pdf=org.pwmt.zathura-pdf-mupdf.desktop" in mimeapps, mimeapps
    assert ["systemctl", "--user", "enable", "ssh-agent.socket"] in tool_log(state)
    personal_status = cli(binary, env, "module", "status", "personal").stdout
    for kind in ("xdgdirs", "userunits"):
        assert f"{kind}: done" in personal_status, personal_status

    assert "packages: pending" in cli(binary, env, "module", "status", "bintest", expect=1).stdout
    cli(binary, env, "module", "run", "bintest")
    ver = subprocess.run([str(home / ".local/bin/fixturetest"), "--version"],
                         capture_output=True, text=True)
    assert "1.2.3" in ver.stdout, ver.stdout
    assert "packages: done" in cli(binary, env, "module", "status", "bintest").stdout
    write_binary_packages("1.2.4", tar124)
    cli(binary, env, "module", "run", "bintest")
    ver = subprocess.run([str(home / ".local/bin/fixturetest"), "--version"],
                         capture_output=True, text=True)
    assert "1.2.4" in ver.stdout, ver.stdout
    target = (home / ".local/bin/fixturetest").resolve()
    assert "fixture-1.2.4" in str(target), target

    shutil.rmtree(home / ".cache/alatar", ignore_errors=True)
    state.unlink(missing_ok=True)
    state.with_suffix(".log").unlink(missing_ok=True)
    cli(binary, env, "install", "desktop", "bt", "personal")
    assert (home / "seed/personal.txt").is_file()
    assert (home / "note.txt").read_text() == "mail=smoke@example.test name=Ada!\n"
    again = cli(binary, env, "install", expect=1)
    assert "already done, skipping" in again.stderr, again.stderr
    assert "alatar install: module bogus failed" in again.stderr, again.stderr
    bad = cli(binary, env, "install", "nosuchmod", expect=1)
    assert "Unknown module: nosuchmod" in bad.stderr, bad.stderr


    cycle = cli(binary, env, "module", "run", "cycle", expect=1)
    assert "Dependency cycle detected at module: cycle" in cycle.stderr, cycle.stderr
    cyc_status = cli(binary, env, "module", "status", "cycle", expect=1)
    assert "cycle: failed" in cyc_status.stdout, cyc_status.stdout

    broken = cli(binary, env, "module", "run", "brokenlink", expect=1)
    assert "requires a following 'to'" in broken.stderr, broken.stderr
    bogus = cli(binary, env, "module", "run", "bogus", expect=1)
    assert "unknown command 'directry'" in bogus.stderr, bogus.stderr


def bootstrap(root, repo, config_src):
    if not config_src.is_dir():
        print(f"bootstrap skipped: no config at {config_src}")
        return
    tools = make_tools(root, "bin2")
    conf = write(root / "pacman2.conf", "[options]\n#[multilib]\n#Include = /example/mirrorlist\n")

    def snapshot(base):
        return sorted(str(p.relative_to(base)) for p in base.rglob("*") if p.is_file())

    before = snapshot(config_src)
    home = root / "home2"
    (home / ".config").mkdir(parents=True)
    (home / ".alatar").symlink_to(repo, target_is_directory=True)
    shutil.copytree(config_src, home / ".config/alatar")
    (home / ".config/alatar/email.json").unlink(missing_ok=True)
    state = root / "state2.json"
    env = make_env(home, tools, state, {
        "ALATAR_PACMAN_CONF": str(conf),
        "PROTON_EMAIL": "smoke@example.test",
        "FIXTURE_TAR_DIR": str(root / "tarballs"),
    })
    binary = home / ".alatar/bin/alatar"

    top = sorted(
        p.name for p in (home / ".config/alatar").iterdir()
        if p.is_dir() and any((p / task).exists() for task in
                              ("deps", "packages", "files", "repos", "tidy", "vars", "sysunits"))
    )
    assert top, "no top-level modules in copied config"
    cli(binary, env, "install")
    for name in top:
        out = cli(binary, env, "module", "status", name)
        assert f"{name}: done" in out.stdout, (name, out.stdout)

    for d in ("Music", "Pictures", "Workspace", "Downloads", ".repos"):
        assert (home / d).is_dir(), d
    assert (home / "Workspace/README.txt").read_text() == "Clone projects here\n"
    kitty = (home / ".config/alatar/desktop/_config/kitty").resolve()
    assert (home / ".config/kitty").resolve() == kitty
    assert (home / ".bashrc").resolve() == (home / ".config/alatar/desktop/_config/bash/bashrc").resolve()
    assert (home / ".profile").resolve() == (home / ".config/alatar/desktop/bash/profile").resolve()
    udir = home / ".config/systemd/user"
    for unit in ("sway-session.target", "wallpaper.service", "dark-mode.service"):
        assert (udir / unit).is_file(), unit
    tidy_link = home / ".config/alatar/tidy.toml"
    assert tidy_link.is_symlink(), "directories tidy link missing"
    email = (home / ".config/alatar/email.json").read_text()
    assert "smoke@example.test" in email and "D. Neumann" in email, email

    st = tool_state(state)
    assert {"base-devel", "git", "pcre", "bluez"} <= set(st["packages"]), st
    assert "system:bluetooth.service" in st["enabled"], st
    assert "system:systemd-timesyncd.service" in st["enabled"], st
    assert "system:reflector.timer" in st["enabled"], st
    assert snapshot(config_src) == before, "real config tree was modified by the run"

    again = cli(binary, env, "module", "run", "pacman")
    assert "already done, skipping" in again.stderr, again.stderr
    print(f"bootstrap ok: {', '.join(top)}")


if __name__ == "__main__":
    repo = Path(__file__).resolve().parent.parent
    config_src = Path(os.environ.get("ALATAR_TEST_CONFIG", Path.home() / ".config/alatar2"))
    with tempfile.TemporaryDirectory(prefix="alatar-test-") as directory:
        root = Path(directory)
        smoke(root, repo)
        bootstrap(root, repo, config_src)
    print("Alatar smoke tests passed")