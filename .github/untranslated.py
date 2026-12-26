"""Lists texts of the app that have no German translation, from an exported XLIFF file."""
import sys
import xml.etree.ElementTree as ET

space = "{urn:oasis:names:tc:xliff:document:1.2}"
missing = []
for file in ET.parse(sys.argv[1]).getroot().iter(space + "file"):
    if "Localizable" not in file.get("original", ""):
        continue
    for unit in file.iter(space + "trans-unit"):
        source = unit.findtext(space + "source") or ""
        if unit.find(space + "target") is None and any(c.isalpha() for c in source.replace("%lld", "").replace("%@", "")):
            missing.append(source)
for text in sorted(set(missing)):
    print("NOGERMAN|" + text.replace("\n", " "))
print(f"{len(set(missing))} texts have no German translation")
