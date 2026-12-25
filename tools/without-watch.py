"""Takes the Watch app out of a copy of the Xcode project, for when Apple won't sign it or there's no watch around."""
import re, sys
path = sys.argv[1]
text = open(path).read()
for part in ("A006", "E005", "F302", "F003"):   # its embedding, that step, the dependency, and the target itself
    text, n = re.subn(r"^\t+CA" + "0" * 18 + part + r"( /\*.*?\*/)?,\n", "", text, flags=re.M)
    if n != 1: sys.exit(f"{part} was found {n} times, so the project has changed. Nothing was written.")
open(path, "w").write(text)
