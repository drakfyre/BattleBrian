# Builds the Scan Day page from page/scan-day.src.html + the real tools/windows/recon.ps1:
#   page/scan-day.artifact.html  body-only version for the claude.ai artifact (no downloads there)
#   docs/index.html              full page for GitHub Pages, with docs/recon.ps1 as a download
import html, pathlib, shutil
root = pathlib.Path(__file__).resolve().parent.parent
src = (root / "page/scan-day.src.html").read_text()
script = (root / "tools/windows/recon.ps1").read_text()
for tag in ("{{SCRIPT}}", "{{DOWNLOAD}}", "{{DOWNLOAD_STEP}}"):
    assert tag in src, tag
body = src.replace("{{SCRIPT}}", html.escape(script, quote=False))

art = body.replace("{{DOWNLOAD}}", "").replace("{{DOWNLOAD_STEP}}", "")
(root / "page/scan-day.artifact.html").write_text(art)

site = (body
    .replace("{{DOWNLOAD}}", '<a class="btn" href="recon.ps1" download style="text-decoration:none;display:inline-block;margin-right:8px">Download recon.ps1</a>')
    .replace("{{DOWNLOAD_STEP}}", '<a href="recon.ps1" download>Download recon.ps1</a> into <code>C:\\BattleBrian</code> (then right-click it → Properties → Unblock, if that box is there). Or: '))
docs = root / "docs"; docs.mkdir(exist_ok=True)
(docs / "index.html").write_text(
    '<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
    '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n'
    + site.replace("<style>", "<style>\nimg{max-width:100%}[hidden]{display:none!important}", 1)
          .replace("<header", "</head>\n<body>\n<header", 1)
    + "\n</body>\n</html>\n")
shutil.copyfile(root / "tools/windows/recon.ps1", docs / "recon.ps1")
(docs / ".nojekyll").write_text("")
print("ok", len(script.splitlines()), "script lines")
