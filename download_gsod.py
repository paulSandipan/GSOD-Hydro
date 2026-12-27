#!/usr/bin/env python3
"""Download original NOAA GSOD station CSVs (Python 3.9+, standard library).

Run without arguments to enter an output folder, start year and end year.
Press Enter to accept the displayed defaults. Both years are included.
Each station file is saved unchanged in <output>/<year>/<station ID>.csv.
No station data are parsed, filtered, converted or merged.

Eight downloads can run in parallel by default. Rerun to resume. The
yearly download_manifest.json tracks completed files by byte count.
Use --overwrite to refresh previously downloaded files. A failed or
interrupted transfer never replaces a completed file. Run only one
instance per output directory. See download_failures.json for errors.

Examples:
  python download_gsod.py
  python download_gsod.py --output ./GSOD --start-year 2020 --end-year 2024
  python download_gsod.py --limit 2
"""
import argparse
import json
import os
import random
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from html.parser import HTMLParser
from pathlib import Path
from tempfile import TemporaryFile
from urllib.error import HTTPError
from urllib.request import Request, urlopen

BASE = "https://www.ncei.noaa.gov/data/global-summary-of-the-day/access/"
FIRST_YEAR = 1929
LAST_YEAR = 2025  # The legacy GSOD archive ends partway through 2025.


def ask_directory(value=None):
    while True:
        answer = str(value) if value is not None else input(
            "Output directory [./GSOD_Data]: ").strip() or "./GSOD_Data"
        if len(answer) >= 2 and answer[0] == answer[-1] and answer[0] in ("'", '"'):
            answer = answer[1:-1]
        try:
            if not answer.strip():
                raise ValueError("Please supply a directory.")
            folder = Path(answer).expanduser().resolve()
            folder.mkdir(parents=True, exist_ok=True)
            with TemporaryFile(dir=folder):
                pass
            return folder
        except (OSError, ValueError, RuntimeError) as exc:
            if value is not None:
                raise ValueError(f"Cannot use output directory: {exc}") from exc
            print(f"Cannot use this directory: {exc}. Please try again.")


def ask_year(label, lower, upper, default):
    while True:
        raw = input(f"{label} year ({lower}-{upper}) [{default}]: ").strip()
        try:
            year = int(raw) if raw else default
            if lower <= year <= upper:
                return year
        except ValueError:
            pass
        print(f"Enter a whole year between {lower} and {upper}.")


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.names = set()

    def handle_starttag(self, tag, attrs):
        href = dict(attrs).get("href", "")
        if tag == "a" and re.fullmatch(r"[A-Za-z0-9]{11}\.csv", href or ""):
            self.names.add(href)


def retry(action, attempts):
    for i in range(attempts):
        try:
            return action()
        except Exception as exc:
            if isinstance(exc, HTTPError) and exc.code not in (408, 429, 500, 502, 503, 504):
                raise
            if i == attempts - 1:
                raise
            delay = min(60, 2 ** (i + 1)) + random.random()
            if isinstance(exc, HTTPError):
                value = exc.headers.get("Retry-After", "")
                if value.isdigit():
                    delay = max(delay, int(value))
            time.sleep(delay)


def open_url(url, timeout):
    return urlopen(Request(url, headers={
        "User-Agent": "GSOD-research-downloader/1.0",
        "Accept-Encoding": "identity"}), timeout=timeout)


def listing(year, args):
    def fetch():
        with open_url(f"{BASE}{year}/", args.timeout) as response:
            parser = Links()
            parser.feed(response.read().decode("utf-8"))
        if not parser.names:
            raise ValueError("No station CSV links found")
        return sorted(parser.names)
    return retry(fetch, args.attempts)


def download(year, name, folder, args):
    target = folder / name
    partial = folder / (name + ".part")

    def fetch():
        try:
            with open_url(f"{BASE}{year}/{name}", args.timeout) as response:
                if response.status != 200 or "text/html" in response.headers.get("Content-Type", "").lower():
                    raise ValueError("Unexpected response instead of a station download")
                expected = response.headers.get("Content-Length")
                with partial.open("wb") as output:
                    while True:
                        block = response.read(262144)
                        if not block:
                            break
                        output.write(block)
            size = partial.stat().st_size
            if expected is not None and size != int(expected):
                raise ValueError("Incomplete HTTP response")
            if size == 0:
                raise ValueError("Empty download")
            os.replace(partial, target)
            return size
        finally:
            partial.unlink(missing_ok=True)
    return retry(fetch, args.attempts)


def save_json(path, data):
    temp = path.with_suffix(".json.tmp")
    temp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    os.replace(temp, path)


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--start-year", type=int)
    p.add_argument("--end-year", type=int)
    p.add_argument("--output", type=Path)
    p.add_argument("--workers", type=int, default=8, help="Parallel downloads (default: 8)")
    p.add_argument("--attempts", type=int, default=5)
    p.add_argument("--timeout", type=float, default=90)
    p.add_argument("--overwrite", action="store_true")
    p.add_argument("--limit", type=int, help="Test only: first N stations per year")
    a = p.parse_args()
    for yr in (a.start_year, a.end_year):
        if yr is not None and not FIRST_YEAR <= yr <= LAST_YEAR:
            p.error(f"GSOD years must be between {FIRST_YEAR} and {LAST_YEAR}")
    if a.start_year and a.end_year and a.start_year > a.end_year:
        p.error("Start year must not exceed end year")
    if not 1 <= a.workers <= 32 or a.attempts < 1 or a.timeout <= 0:
        p.error("workers must be 1-32; attempts and timeout must be positive")
    if a.limit is not None and a.limit < 1:
        p.error("limit must be positive")
    print("NOAA Global Surface Summary of the Day (GSOD)")
    try:
        a.output = ask_directory(a.output)
        if a.start_year is None:
            high = a.end_year or LAST_YEAR
            a.start_year = ask_year("Start", FIRST_YEAR, high, min(1951, high))
        if a.end_year is None:
            a.end_year = ask_year("End", a.start_year, LAST_YEAR, max(2024, a.start_year))
    except ValueError as exc:
        p.error(str(exc))
    print(f"\nDestination: {a.output}   Years: {a.start_year}-{a.end_year}")
    if a.end_year == LAST_YEAR:
        print("Note: 2025 is a partial year in the legacy GSOD archive.")
    if a.overwrite:
        print("Overwrite enabled: existing station files will be replaced.")

    failures = []
    for year in range(a.start_year, a.end_year + 1):
        folder = a.output / str(year)

        state = folder / "download_manifest.json"
        try:
            folder.mkdir(exist_ok=True)
            # An earlier version could write reduced files. Its size records
            # must never be treated as proof of a complete raw download.
            legacy = folder / "download_variables.json"
            if legacy.exists():
                old = json.loads(legacy.read_text(encoding="utf-8"))
                if len(old.get("variables", [])) != 13:
                    if not a.overwrite or a.limit:
                        raise ValueError("Earlier downloads here contain only a subset of columns. "
                                         "Use a fresh folder or --overwrite without --limit.")
                    save_json(state, {})
                    os.replace(legacy, folder / "download_variables.json.previous")
            names = listing(year, a)
            if a.limit:
                names = names[:a.limit]
            completed = json.loads(state.read_text(encoding="utf-8")) if state.exists() else {}
            if not isinstance(completed, dict):
                raise ValueError("Invalid manifest")
            todo = [n for n in names if a.overwrite or not (folder / n).is_file()
                    or completed.get(n) != (folder / n).stat().st_size]
            # Persist pending transfers as pending, including failed refreshes.
            for name in todo:
                completed.pop(name, None)
            print(f"{year}: {len(names)} stations, {len(todo)} to download", flush=True)
            with ThreadPoolExecutor(max_workers=a.workers) as pool:
                jobs = {pool.submit(download, year, n, folder, a): n for n in todo}
                try:
                    for count, job in enumerate(as_completed(jobs), 1):
                        name = jobs[job]
                        try:
                            completed[name] = job.result()
                        except Exception as exc:
                            failures.append({"year": year, "file": name, "error": str(exc)})
                            print(f"FAILED {year}/{name}: {exc}", flush=True)
                        if count % 100 == 0 or count == len(todo):
                            save_json(state, completed)
                            print(f"{year}: processed {count}/{len(todo)}", flush=True)
                finally:
                    for job in jobs:
                        job.cancel()
                    save_json(state, completed)
        except Exception as exc:
            failures.append({"year": year, "file": "*", "error": str(exc)})
            print(f"FAILED year {year}: {exc}", flush=True)
    save_json(a.output / "download_failures.json", failures)
    print(f"Finished: {len(failures)} failures. Rerun to retry missing files.", flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    try:
        status = main()
        if status:
            sys.exit(status)
    except EOFError:
        print("\nInput ended. Run interactively or supply --output, --start-year and --end-year.", file=sys.stderr)
        sys.exit(2)
    except KeyboardInterrupt:
        print("\nInterrupted. Rerun to resume.", file=sys.stderr)
        sys.exit(130)

