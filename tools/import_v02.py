"""One-time, offline v0.2.0 migration. Close Potato Code before running this tool."""

import argparse
import json
import os
from pathlib import Path
import re
import sqlite3
import stat
import tempfile
from contextlib import closing


def check_path(path: Path, *, directory: bool) -> None:
    info = path.lstat()
    link = getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    expected = stat.S_ISDIR if directory else stat.S_ISREG
    if link or not expected(info.st_mode):
        raise ValueError(f"Expected a local, unlinked path at {path}")


def encode(obj: dict) -> str:
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def transcript(row: sqlite3.Row) -> str:
    header = dict(row)
    messages = json.loads(header.pop("history"))
    recent = json.loads(header.pop("recent"))
    if not isinstance(messages, list) or not messages:
        raise ValueError("Invalid saved message list")
    if not isinstance(recent, list) or len(recent) > 5 or not all(isinstance(p, str) for p in recent):
        raise ValueError("Invalid saved paths")
    if not all(isinstance(header[k], str) for k in ("repo", "provider", "endpoint", "model")):
        raise ValueError("Invalid saved scope")
    if not header["model"] or not isinstance(header["revision"], int) or header["revision"] < 1:
        raise ValueError("Invalid saved model or revision")
    header["messages"] = len(messages)
    lines = [encode(header), encode({"recent": recent})]
    for raw in messages:
        if not isinstance(raw, str) or not isinstance(json.loads(raw), dict):
            raise ValueError("Invalid saved message")
        lines.append(raw.replace("\r", " ").replace("\n", " "))
    return "\n".join(lines) + "\n"


def import_sessions(home: Path) -> tuple[int, int]:
    database = home / "sessions.db"
    directory = home / "sessions"
    check_path(home, directory=True)
    check_path(database, directory=False)
    directory.mkdir(mode=0o700, exist_ok=True)
    check_path(directory, directory=True)
    saved = skipped = 0
    # Read only the fields used by v0.2.0. Never modify or dispose of the database.
    uri = database.resolve().as_uri() + "?mode=ro"
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        for row in db.execute(
            "SELECT id, repo, provider, endpoint, model, updated, revision, history, recent FROM sessions"
        ):
            session_id = row["id"]
            if not isinstance(session_id, str) or not re.fullmatch("[0-9a-f]{24}", session_id):
                raise ValueError("Invalid session ID")
            target = directory / f"{session_id}.jsonl"
            if target.exists():
                skipped += 1
                continue
            data = transcript(row)
            fd, temp = tempfile.mkstemp(prefix=".import-", dir=directory)
            try:
                with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
                    stream.write(data)
                    stream.flush()
                    os.fsync(stream.fileno())
                # The app rebuilds the cache on the next listing or resume.
                (directory / "index.jsonl").unlink(missing_ok=True)
                os.link(temp, target)  # No replacement even if another process won the race.
                saved += 1
            finally:
                os.unlink(temp)
    return saved, skipped


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", type=Path, default=Path.home() / ".potato-code")
    args = parser.parse_args()
    try:
        imported, existing = import_sessions(args.home)
    except (OSError, ValueError, TypeError, sqlite3.Error) as error:
        parser.exit(1, f"Import stopped. The source database is unchanged. {error}\n")
    print(f"Imported {imported} sessions. Kept {existing} existing files.")
