"""Collect synthetic simulator launch evidence without changing test outcome."""
import argparse
import pathlib
import plistlib
import subprocess


BUNDLE = "com.mlookhere.betterautocorrect"
PREDICATE = f'process == "BetterKeyboard" OR eventMessage CONTAINS[c] "{BUNDLE}.keyboard"'


def collect(udid, output):
    output.mkdir(parents=True, exist_ok=True)

    def run(name, *args):
        try:
            result = subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=60)
            report = f"exit={result.returncode}\n{result.stdout}\n{result.stderr}"
            value = result.stdout.strip() if result.returncode == 0 else None
        except (OSError, subprocess.TimeoutExpired) as exc:
            report, value = f"unavailable: {exc}", None
        (output / name).write_text(report, encoding="utf-8")
        return value

    run("launch.log", "xcrun", "simctl", "spawn", udid, "log", "show", "--last", "35m",
        "--style", "compact", "--info", "--predicate", PREDICATE)
    installed = run("app-container.txt", "xcrun", "simctl", "get_app_container", udid, BUNDLE, "app")
    if not installed:
        return
    extension = pathlib.Path(installed) / "PlugIns" / "BetterKeyboard.appex"
    try:
        info = plistlib.loads((extension / "Info.plist").read_bytes())
        keys = ("CFBundleIdentifier", "CFBundleExecutable", "CFBundleVersion", "NSExtension")
        (output / "extension.plist").write_bytes(plistlib.dumps({key: info[key] for key in keys}))
        executable = extension / info["CFBundleExecutable"]
    except (OSError, KeyError, ValueError, plistlib.InvalidFileException) as exc:
        (output / "extension-error.txt").write_text(str(exc), encoding="utf-8")
        return
    run("signature.txt", "codesign", "-dv", "--verbose=4", str(extension))
    run("dependencies.txt", "otool", "-L", str(executable))
    debug = executable.with_suffix(".debug.dylib")
    if debug.is_file():
        run("debug-dependencies.txt", "otool", "-L", str(debug))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("udid")
    parser.add_argument("output", type=pathlib.Path)
    args = parser.parse_args()
    collect(args.udid, args.output)
