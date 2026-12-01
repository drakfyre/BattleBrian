# Builds docs/scan-day.html from the template + the real tools/windows/recon.ps1
import html, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = (root / "docs/scan-day.src.html").read_text()
script = (root / "tools/windows/recon.ps1").read_text()
assert "{{SCRIPT}}" in src
(root / "docs/scan-day.html").write_text(src.replace("{{SCRIPT}}", html.escape(script, quote=False)))
print("ok", len(script.splitlines()), "script lines")
