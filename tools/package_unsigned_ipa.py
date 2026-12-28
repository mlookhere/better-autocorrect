"""Package an already verified unsigned iPhoneOS app ZIP for signing."""
import argparse
from copy import copy
from pathlib import Path, PurePosixPath
import stat
import plistlib
import re
from zipfile import ZipFile


APP = "BetterAutocorrect.app"
KEYBOARD = APP + "/PlugIns/BetterKeyboard.appex"
REQUIRED = {APP + "/Info.plist", APP + "/BetterAutocorrect",
            KEYBOARD + "/Info.plist", KEYBOARD + "/BetterKeyboard"}


def package(source: Path, output: Path) -> None:
    if source.resolve() == output.resolve():
        raise ValueError("source and output must differ")
    with ZipFile(source) as archive:
        entries = archive.infolist()
        names = {entry.filename for entry in entries}
        if len(names) != len(entries) or not REQUIRED <= names:
            raise ValueError("duplicate or missing app entries")
        for entry in entries:
            path = PurePosixPath(entry.filename)
            mode = entry.external_attr >> 16
            if (not path.parts or path.parts[0] != APP or ".." in path.parts
                    or "\\" in entry.filename or path.is_absolute()
                    or not (stat.S_ISREG(mode) or stat.S_ISDIR(mode))):
                raise ValueError("unexpected app archive entry")
        if archive.testzip() is not None:
            raise ValueError("corrupt app archive")
        app = plistlib.loads(archive.read(APP + "/Info.plist"))
        keyboard = plistlib.loads(archive.read(KEYBOARD + "/Info.plist"))
        for key, pattern in (("CFBundleShortVersionString", r"[0-9]+(?:\.[0-9]+){0,2}"),
                             ("CFBundleVersion", r"[0-9]+")):
            value = app.get(key)
            if not isinstance(value, str) or not re.fullmatch(pattern, value) or keyboard.get(key) != value:
                raise ValueError(f"missing, invalid or mismatched {key}")
        with ZipFile(output, "x") as ipa:
            for entry in entries:
                packaged = copy(entry)
                packaged.filename = "Payload/" + entry.filename
                ipa.writestr(packaged, archive.read(entry))
        with ZipFile(output) as ipa:
            if ipa.testzip() is not None or set(ipa.namelist()) != {"Payload/" + name for name in names}:
                raise ValueError("invalid IPA archive")
            for entry in entries:
                packaged = ipa.getinfo("Payload/" + entry.filename)
                if packaged.external_attr != entry.external_attr or ipa.read(packaged) != archive.read(entry):
                    raise ValueError("IPA content or permissions changed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    package(args.source, args.output)
    print(f"Verified unsigned IPA: {args.output.name}")
