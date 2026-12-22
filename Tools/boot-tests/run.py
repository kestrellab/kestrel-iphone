#!/usr/bin/env python3
"""Runs the libretro boot tests (tests.json) in a booted iOS Simulator and prints a summary table.

    python Tools/boot-tests/run.py --runner build/boot_runner --udid <simulator> [--only nes,gb] [--out boot-results]

Each test runs boot_runner in its own process with `xcrun simctl spawn`, so a crash fails one test, not the run.
The core is the committed ios-arm64-simulator slice of Cores/<core>.xcframework, re-signed ad hoc in the output folder.
Exit status: 0 when every required check of every test that isn't allow_fail passed, 1 otherwise.
"""
import argparse
import gzip
import json
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

CHECKS = {
    "loaded": lambda r: r.get("loaded") is True,
    "frames": lambda r: r.get("frames_with_data", 0) > 0,
    "picture": lambda r: r.get("colours", 0) >= 2,
    "audio": lambda r: r.get("audio_frames", 0) > 0,
    "tone": lambda r: r.get("audio_nonzero_batches", 0) > 0,
    "state": lambda r: r.get("state_saved") is True and r.get("state_loaded") is True,
    "state_same": lambda r: r.get("state_same") is True,
}


def prepare_core(name, work):
    """Copies the simulator slice next to the results and signs it ad hoc (Apple Silicon runs only signed code)."""
    base = os.path.join(ROOT, "Cores", name + ".xcframework")
    slices = [d for d in sorted(os.listdir(base)) if d.startswith("ios-") and d.endswith("-simulator")] if os.path.isdir(base) else []
    source = os.path.join(base, slices[0], name + ".framework") if slices else ""
    if not os.path.isdir(source):
        return None, "no simulator slice in Cores/%s.xcframework" % name
    target = os.path.join(work, "_cores", name + ".framework")
    if not os.path.isdir(target):
        shutil.copytree(source, target, symlinks=True)
        if shutil.which("codesign"):
            subprocess.run(["codesign", "-f", "-s", "-", os.path.join(target, name)], check=False,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return os.path.join(target, name), None


def prepare_content(files, folder):
    os.makedirs(folder, exist_ok=True)
    paths = []
    for name in files:
        source = os.path.join(HERE, "content", name)
        if name.endswith(".gz"):
            target = os.path.join(folder, name[:-3])
            with gzip.open(source, "rb") as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
        else:
            target = os.path.join(folder, name)
            shutil.copyfile(source, target)
        paths.append(target)
    return paths[0]


def run_test(test, args, work):
    folder = os.path.join(work, test["id"])
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    binary, problem = prepare_core(test["core"], work)
    if problem:
        return {"stage": "setup", "error": problem}, 0.0
    content = prepare_content(test["content"], os.path.join(folder, "content"))
    for sub in ("system", "save"):
        os.makedirs(os.path.join(folder, sub), exist_ok=True)
    if "assets" in test:
        # LibretroKind.bundledAssets: support files the core expects in the system folder.
        shutil.copytree(os.path.join(ROOT, "Cores", test["assets"]["from"]),
                        os.path.join(folder, "system", test["assets"]["to"]), symlinks=True, dirs_exist_ok=True)
    for copy in test.get("system_files", []):
        # One bundled file under another name in the system folder, as the app puts it there (EmuTOS as Hatari's tos.img).
        target = os.path.join(folder, "system", copy["to"])
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copyfile(os.path.join(ROOT, "Cores", copy["from"]), target)
    for blank in test.get("blank_system_files", []):
        # A stand-in of the right size for a ROM the player supplies (never a real one): enough to start a core
        # that won't load without its file.
        target = os.path.join(folder, "system", blank["to"])
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "wb") as out:
            out.write(bytes(blank["size"]))
    command = list(args.spawn) + [
        os.path.abspath(args.runner), "--core", binary, "--content", content,
        "--frames", str(test["frames"]), "--state-frames", str(test["state_frames"]),
        "--timeout", str(test["timeout"]), "--png", os.path.join(folder, "last-frame.png"),
        "--system-dir", os.path.join(folder, "system"), "--save-dir", os.path.join(folder, "save"),
    ]
    if test.get("vulkan"):
        moltenvk, problem = prepare_core("MoltenVK", work)
        if problem:
            return {"stage": "setup", "error": problem}, 0.0
        command += ["--vulkan", moltenvk]
    if test.get("fullpath"):
        command.append("--fullpath")
    if test.get("init_first"):
        command.append("--init-first")
    if "start_at" in test:
        command += ["--start-at", str(test["start_at"])]
    for key, value in test.get("options", {}).items():
        command += ["-o", "%s=%s" % (key, value)]
    env = dict(os.environ)
    if test.get("gles3"):
        # simctl passes SIMCTL_CHILD_* to the spawned process without the prefix.
        env["SIMCTL_CHILD_BOOTTEST_PREFER_GLES3"] = "1"
        env["BOOTTEST_PREFER_GLES3"] = "1"
    for key, value in test.get("env", {}).items():
        env["SIMCTL_CHILD_" + key] = value
    for item in args.env:
        key, _, value = item.partition("=")
        env["SIMCTL_CHILD_" + key] = value
        env[key] = value
    started = time.time()
    try:
        proc = subprocess.run(command, capture_output=True, text=True, errors="replace", env=env,
                              timeout=test["timeout"] + 60)
        out, err, code = proc.stdout, proc.stderr, proc.returncode
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or b"").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
        err = (e.stderr or b"").decode("utf-8", "replace") if isinstance(e.stderr, bytes) else (e.stderr or "")
        code = "timeout"
    seconds = time.time() - started
    with open(os.path.join(folder, "log.txt"), "w", encoding="utf-8") as log:
        log.write("$ " + " ".join(command) + "\n\n--- stdout\n" + out + "\n--- stderr\n" + err + "\n--- exit %s\n" % code)
    for line in out.splitlines():
        if line.startswith("BOOTTEST_RESULT "):
            return json.loads(line[len("BOOTTEST_RESULT "):]), seconds
    for line in out.splitlines():
        if line.startswith("BOOTTEST_TIMEOUT"):
            return {"stage": line.split("stage=", 1)[-1], "error": "timed out after %ss" % test["timeout"]}, seconds
    tail = [l for l in err.splitlines() if l.strip()][-3:]
    return {"stage": "crash", "error": "no result (exit %s): %s" % (code, " | ".join(tail))[:400]}, seconds


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--runner", required=True)
    parser.add_argument("--udid", help="booted simulator; omit with --spawn ''")
    parser.add_argument("--spawn", help="command prefix that runs a simulator binary (default: xcrun simctl spawn UDID)")
    parser.add_argument("--only", help="comma-separated test ids")
    parser.add_argument("--out", default="boot-results")
    parser.add_argument("--env", action="append", default=[], help="KEY=VALUE for the runner (repeatable)")
    args = parser.parse_args()
    if args.spawn is not None:
        args.spawn = args.spawn.split()
    elif args.udid:
        args.spawn = ["xcrun", "simctl", "spawn", args.udid]
    else:
        parser.error("--udid or --spawn is needed")

    with open(os.path.join(HERE, "tests.json"), encoding="utf-8") as f:
        manifest = json.load(f)
    defaults = manifest["defaults"]
    tests = [dict(defaults, **t) for t in manifest["tests"]]
    if args.only:
        wanted = set(args.only.split(","))
        tests = [t for t in tests if t["id"] in wanted]
    work = os.path.abspath(args.out)
    os.makedirs(work, exist_ok=True)

    rows, results, failed = [], {}, []
    for test in tests:
        print("== %s (%s, %s)" % (test["id"], test["system"], test["core"]), flush=True)
        result, seconds = run_test(test, args, work)
        result["wall_seconds"] = round(seconds, 1)
        checks = {name: CHECKS[name](result) for name in CHECKS}
        missing = [name for name in test["require"] if not checks[name]]
        status = "pass" if not missing else ("allowed fail" if test.get("allow_fail") else "FAIL")
        if status == "FAIL":
            failed.append(test["id"])
        result.update(test=test["id"], status=status, missing=missing, checks=checks)
        results[test["id"]] = result
        print("   %s %s" % (status, json.dumps(result)), flush=True)
        mark = lambda name: ("yes" if checks[name] else ("**no**" if name in test["require"] else "no"))
        note = result.get("error") or ""
        if result.get("bad_presets"):
            note = (note + "; " if note else "") + "preset not offered by core: " + result["bad_presets"]
        if missing:
            note = (note + "; " if note else "") + "missing: " + ", ".join(missing)
        fps = ""
        if result.get("run_seconds"):
            fps = "%.0f" % (test["frames"] / result["run_seconds"]) if result["run_seconds"] > 0 else ""
        rows.append("| %s | %s | `%s` %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            "✅" if status == "pass" else ("⚠️" if status == "allowed fail" else "❌"),
            test["system"], test["core"], result.get("version", ""),
            mark("loaded"), "%s (%s)" % (mark("frames"), result.get("frames_with_data", 0)),
            "%s (%s col, %sx%s)" % (mark("picture"), result.get("colours", 0), result.get("width", 0), result.get("height", 0)),
            "%s (%s)" % (mark("audio"), result.get("audio_frames", 0)), mark("tone"),
            mark("state"), mark("state_same"), fps, note.replace("|", "/")))

    table = ["| | System | Core | Loads | Frames | Picture | Audio | Tone | State | State repeats | fps | Notes |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|"] + rows
    summary = "## Core boot tests\n\n%d tests, %d failed%s\n\n%s\n" % (
        len(tests), len(failed), (": " + ", ".join(failed)) if failed else "", "\n".join(table))
    summary += ("\nRequired checks are marked **no** when they fail. fps = emulated frames per second of wall time "
                "in the simulator (no frame limiter). Last frames and logs are in the boot-results artifact.\n")
    with open(os.path.join(work, "results.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, indent=1)
    with open(os.path.join(work, "summary.md"), "w", encoding="utf-8") as f:
        f.write(summary)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(summary)
    print(summary)
    if failed:
        print("::error::Boot tests failed: " + ", ".join(failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
