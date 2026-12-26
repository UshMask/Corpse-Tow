"""Build a local Corpse Tow ZIP and optionally check the exact JAR against B42.23."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "CorpseProxyLab"
CHECKS = (
    "ValidateEquipmentBridge", "ValidateSaveUpgrade", "ValidateWorld", "ValidateNetwork",
    "ValidateDynamicCorpses", "ValidateFreeRopeScene", "ValidateRopeScene",
    "ValidateOptionalViewpoint", "ValidateViewpoint", "ValidateRopeShaders",
    "ValidateSkeletonLifetime", "ValidateBodyWear", "ValidateVehicleAuthority", "ValidateLua",
)
MODES = {
    "ValidateDynamicCorpses": ("absent", "present", "disabled"),
    "ValidateOptionalViewpoint": ("absent", "present"),
}


def classpath(*paths):
    return os.pathsep.join(map(str, paths))


def run(out, name, args, cwd=ROOT):
    log = out / "logs" / (name + ".log")
    with log.open("wb") as stream:
        result = subprocess.run(args, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT,
                                timeout=180, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    if result.returncode:
        raise SystemExit(f"{name} failed ({result.returncode}), see {log}")
    print("PASS", name, flush=True)


def check(args, javac, jar, bridge, deps):
    out = args.out
    tests = out / "tests"
    tests.mkdir()
    run(out, "compile-tests", [javac, "-encoding", "UTF-8", "-cp", classpath(bridge, *deps),
        "-d", tests, *(ROOT / "tests" / (name + ".java") for name in CHECKS)])
    agent = out / "optional-agent.jar"
    manifest = out / "agent.mf"
    manifest.write_bytes(b"Premain-Class: ValidateOptionalViewpoint\n"
                         b"Can-Retransform-Classes: true\nCan-Redefine-Classes: true\n\n")
    run(out, "agent", [jar, "--create", "--file", agent, "--manifest", manifest,
                       "-C", tests, "ValidateOptionalViewpoint.class"])
    for name in CHECKS:
        for mode in MODES.get(name, ("",)):
            label = name + ("-" + mode if mode else "")
            home = out / "homes" / label
            home.mkdir(parents=True)
            cwd = ROOT
            if name == "ValidateSkeletonLifetime":
                # SandboxOptions expects a media root when initializing its clocks.
                cwd = home
                defines = home / "media/lua/shared/defines.lua"
                defines.parent.mkdir(parents=True)
                defines.write_text("-- minimal sandbox clock fixture\n", encoding="utf-8")
            cmd = [args.game / "jre64/bin/java.exe", "--enable-native-access=ALL-UNNAMED",
                   f"-Duser.home={home}", f"-Djava.io.tmpdir={home}", f"-Dcvp.game={args.game}",
                   "-Djava.library.path=" + classpath(args.game / "win64", args.game)]
            if mode == "disabled":
                cmd.append("-Dcvp.dynamicCorpses=false")
            if name == "ValidateOptionalViewpoint":
                cmd.append(f"-javaagent:{agent}")
            jars = deps[:-1] if mode == "absent" else deps
            main = name if name in ("ValidateViewpoint", "ValidateOptionalViewpoint") else "cvpworld." + name
            cmd += ["-cp", classpath(tests, bridge, *jars), main]
            if mode:
                cmd.append(mode)
            if name == "ValidateLua":
                cmd += ["CorpseProxyLab", "CorpseProxyViewpoint"]
            if name == "ValidateSaveUpgrade":
                cmd += [ROOT / "tests/fixtures/save_upgrade/rope-249.txt", *args.ledger]
            run(out, label, cmd, cwd)


def source_revision():
    try:
        def git(*args):
            return subprocess.check_output(["git", *args], cwd=ROOT, text=True,
                                           stderr=subprocess.DEVNULL).strip()
        head = git("rev-parse", "HEAD")
        dirty = bool(git("status", "--porcelain", "--untracked-files=all", "--", "CorpseProxyLab", "tools/build_compat.py"))
        return head, dirty
    except (OSError, subprocess.CalledProcessError):
        return None, None


def package(out, bridge, *, release_name=False):
    version = next(line.split("=", 1)[1] for line in (MOD / "42/mod.info").read_text(
        encoding="utf-8").splitlines() if line.startswith("modversion="))
    head, dirty = source_revision()
    label = head[:10] if head else "local"
    if dirty:
        label += "-dirty"
    if release_name and (not head or dirty):
        raise ValueError("Release naming needs a clean, identifiable source commit")
    suffix = "" if release_name else f"-candidate-{label}"
    archive = out / f"CorpseTow-{version}{suffix}.zip"
    files = {"42/media/java/CorpseProxyWorld.jar": bridge}
    for path in (MOD / "42/mod.info", MOD / "common/.keep", MOD / "42/media/sandbox-options.txt",
                 *(MOD / "42/media/lua").rglob("*.lua"), *(MOD / "42/media/lua").rglob("*.json"),
                 *(MOD / "42/media/models").glob("*.txt")):
        files[path.relative_to(MOD).as_posix()] = path
    manifest = []
    with ZipFile(archive, "x", ZIP_DEFLATED) as z:
        for name, path in sorted(files.items()):
            data = path.read_bytes()
            entry = "Contents/mods/CorpseProxyLab/" + name
            z.writestr(entry, data)
            manifest.append(dict(path=entry, bytes=len(data), sha256=hashlib.sha256(data).hexdigest()))
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    record = dict(version=version, sourceCommit=head, sourceModified=dirty,
                  archive=archive.name, files=len(manifest),
                  archiveSHA256=hashlib.sha256(archive.read_bytes()).hexdigest(),
                  jarSHA256=hashlib.sha256(bridge.read_bytes()).hexdigest())
    (out / "package-info.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    print(f"{archive} ({len(manifest)} files)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("game", "jdk", "zombie-buddy", "viewpoint", "out"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--check-compat", action="store_true")
    parser.add_argument("--release-name", action="store_true", help="omit the candidate suffix without publishing")
    parser.add_argument("--ledger", type=Path, action="append", default=[])
    args = parser.parse_args()
    args.game, args.jdk, args.out = args.game.resolve(), args.jdk.resolve(), args.out.resolve()
    args.ledger = [p.resolve() for p in args.ledger]
    if args.ledger and not args.check_compat:
        parser.error("--ledger requires --check-compat")
    out = args.out
    if out.exists() or out.is_relative_to(ROOT) or out.is_relative_to(args.game):
        parser.error("Use a new output directory outside the source and game directories")
    javac, jar = (args.jdk / "bin" / name for name in ("javac.exe", "jar.exe"))
    deps = (args.game / "projectzomboid.jar", args.zombie_buddy.resolve(), args.viewpoint.resolve())
    for path in (javac, jar, *deps, *args.ledger):
        if not path.is_file():
            parser.error(f"Missing file: {path}")
    out.mkdir(parents=True)
    (out / "logs").mkdir()
    classes = out / "classes"
    classes.mkdir()
    bridge = out / "CorpseProxyWorld.jar"
    run(out, "compile", [javac, "-encoding", "UTF-8", "-cp", classpath(*deps),
        "-d", classes, *sorted((MOD / "source").rglob("*.java"))])
    run(out, "jar", [jar, "--create", "--file", bridge, "-C", classes, "."])
    if args.check_compat:
        check(args, javac, jar, bridge, deps)
    package(out, bridge, release_name=args.release_name)


if __name__ == "__main__":
    main()
