"""Lists texts of the app that have no German translation, from an exported XLIFF file."""
import re
import sys
import xml.etree.ElementTree as ET

space = "{urn:oasis:names:tc:xliff:document:1.2}"


def plain(key):
    """The same text as written in the strings file and in the XLIFF file."""
    return re.sub(r"%\d+\$", "%", key.replace("\\n", " ").replace('\\"', '"').replace("\n", " ")).strip()


# The export does not fill in what is already translated, so that is read from the app itself.
with open("Vialog/Resources/de.lproj/Localizable.strings", encoding="utf-8") as strings:
    german = {plain(key) for key in re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=', strings.read(), re.M)}
missing = []
for file in ET.parse(sys.argv[1]).getroot().iter(space + "file"):
    if "Localizable" not in file.get("original", ""):
        continue
    for unit in file.iter(space + "trans-unit"):
        source = unit.findtext(space + "source") or ""
        if plain(source) not in german and any(c.isalpha() for c in source.replace("%lld", "").replace("%@", "")):
            missing.append(source)
for text in sorted(set(missing)):
    print("NOGERMAN|" + text.replace("\n", " "))
print(f"{len(set(missing))} texts have no German translation")
