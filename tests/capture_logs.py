"""Render real command logs in a browser and save evidence screenshots."""

import argparse
import html
import math
import re
import subprocess
import tempfile
from pathlib import Path


def clean(source: Path) -> str:
    result = []
    skip = False
    for line in source.read_text(encoding="utf-8-sig").splitlines():
        if line.startswith("> "):
            skip = line.startswith(("> docker ", "> minikube "))
        if not skip:
            result.append(line.rstrip())
    return "\n".join(result).strip()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("evidence", type=Path, help="Directory with a completed Kubernetes run")
    parser.add_argument("--local", action="store_true", help="Capture training and local checks only")
    parser.add_argument("--browser", type=Path, default=Path(
        "C:/Program Files/Google/Chrome/Application/chrome.exe"
    ))
    args = parser.parse_args()
    evidence = args.evidence.resolve()
    logs = sorted([*evidence.glob("*.log"), *evidence.glob("*-training.json")])
    if not args.local and not (evidence / "09-model-v3.log").is_file():
        parser.error("The Kubernetes run has not reached v3.0")
    if not args.browser.is_file():
        parser.error("Chromium browser executable not found")
    screenshots = evidence / "screenshots"
    screenshots.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="amo-lab06-screenshots-") as tmp:
        setup = Path(tmp)
        for log in logs:
            transcript = clean(log)
            if not transcript:
                continue
            commands = re.sub(r"(?im)^> .*?kubectl\.exe ", "> kubectl ", transcript)
            page = setup / f"{log.stem}.html"
            page.write_text(f"""<!doctype html><html lang="ru"><meta charset="utf-8">
<title>{html.escape(log.stem)}</title>
<style>
body{{background:#101822;color:#e8eef8;margin:28px;font:16px system-ui}}
h1{{font-size:22px;margin:0 0 8px}}p{{color:#bac9de;margin:0 0 18px}}
pre{{font:15px/1.5 Consolas,monospace;white-space:pre-wrap;overflow-wrap:anywhere;
background:#182434;margin:0;padding:20px;border-radius:8px}}
</style><h1>АМО · Лабораторная № 6 · {html.escape(log.stem)}</h1>
<p>Скриншот сохранённого вывода команд · {html.escape(log.name)}</p>
<pre>{html.escape(commands)}</pre></html>""", encoding="utf-8")
            lines = sum(max(1, math.ceil(len(line) / 119)) for line in commands.splitlines())
            destination = screenshots / f"{log.stem}.png"
            subprocess.run([
                str(args.browser), "--headless", "--disable-gpu", "--no-first-run",
                f"--user-data-dir={setup / 'browser'}",
                f"--window-size=1280,{max(300, 180 + 24 * lines)}",
                f"--screenshot={destination}", page.as_uri(),
            ], check=True, capture_output=True, timeout=30)
            if not destination.is_file() or destination.stat().st_size == 0:
                raise RuntimeError(f"Screenshot missing: {destination.name}")
            print(destination.name)


if __name__ == "__main__":
    main()
