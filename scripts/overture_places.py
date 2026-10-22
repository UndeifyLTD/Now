"""Overture Maps places for NOW: extract them for Lagos, then import them (DB-47).

First used on 2026-10-13 to check how much of Lekki Phase 1 and Victoria Island the free place
data covers (docs/research/2026-10-13-concept-research.md, section 3). DB-47 extends it to
all of Lagos and loads the result into the database (system architecture §4.14, decision 0011).

    pip install duckdb psycopg[binary]

    # 1. Extract every place in Lagos State from an Overture release into a CSV.
    python scripts/overture_places.py extract --release 2026-09-23.1 --out lagos.csv
    #    The 2026-10-13 research box (VI, Oniru, Lekki Phase 1, part of Ikoyi):
    python scripts/overture_places.py extract --bbox 3.39 6.415 3.50 6.455 --out lekki-vi.csv

    # 2. Import it. The connection string comes from the environment, never a file or argument;
    #    read it without echoing so it stays out of shell history. A remote database needs
    #    sslmode=require (or verify-full) in the string. --dry-run prints what would change and
    #    changes nothing, but it still locks the places it has seen until it ends.
    read -rs NOW_DATABASE_URL && export NOW_DATABASE_URL
    python scripts/overture_places.py import lagos.csv --release 2026-09-23.1 --dry-run
    python scripts/overture_places.py import lagos.csv --release 2026-09-23.1

Before importing a new release, check its licence (data/NOTICE.md, NFR-LEG-01). The database
imports only places whose sources are in app.overture_licensed_sources, and only inside the
Lagos State box, whatever the CSV says. For a large run on a live database, dry run or not, turn
the app's read-only switch on first (§4.8). Run one import at a time, and not while the team is
answering import reviews: a clash rolls the run back. `extract` downloads DuckDB's signed httpfs
extension the first time it runs.

Latest releases: https://docs.overturemaps.org/release/latest/
"""
import argparse
import csv
import json
import os
import re
import sys
import unicodedata

LAGOS_STATE = [2.70, 6.36, 4.35, 6.70]  # lon/lat box around Lagos State

# Overture dataset names, as app.overture_staging accepts them.
SOURCE = re.compile(r"[A-Za-z0-9 ._-]{1,40}")
# Characters private.is_clean_text refuses in a name: control, zero-width and direction marks.
UNCLEAN = re.compile(r"[\x00-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]")
COLUMNS = ["overture_id", "name", "overture_category", "confidence", "operating_status", "sources", "lon", "lat"]


def clean_name(name):
    """The name as NOW stores it, or None when nothing usable is left."""
    name = UNCLEAN.sub(" ", unicodedata.normalize("NFC", name or ""))
    name = re.sub(r"\s+", " ", name).strip()[:120].strip()
    return name or None


def extract(a):
    import duckdb

    # The release goes into the parquet path, so only a real release name is accepted.
    if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}\.[0-9]+", a.release):
        sys.exit("--release must look like 2026-09-23.1")
    xmin, ymin, xmax, ymax = a.bbox
    con = duckdb.connect()
    con.sql("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
    rows = con.execute(
        f"""
        SELECT id, names.primary, taxonomy.primary, confidence, operating_status,
               list_transform(sources, s -> s.dataset), bbox.xmin, bbox.ymin
        FROM read_parquet('s3://overturemaps-us-west-2/release/{a.release}/theme=places/type=place/*',
                          hive_partitioning=1)
        WHERE bbox.xmin BETWEEN ? AND ? AND bbox.ymin BETWEEN ? AND ?
          AND confidence >= ? AND taxonomy.primary IS NOT NULL
        """,
        [xmin, xmax, ymin, ymax, a.min_confidence],
    ).fetchall()

    kept = 0
    with open(a.out, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(COLUMNS)
        for oid, name, category, confidence, status, sources, lon, lat in rows:
            name = clean_name(name)
            if not name:
                continue
            # Only well-formed dataset names; anything else is left out, so the database's licence
            # check sees the record as having an unchecked or no source and skips it.
            sources = [s for s in (sources or []) if s and SOURCE.fullmatch(s)]
            w.writerow([oid, name, category, confidence, status or "", "{" + ",".join(sources) + "}", lon, lat])
            kept += 1
    print(f"{kept} places from release {a.release} written to {a.out} ({len(rows) - kept} without a usable name).")
    print("Check the licence for this release before importing (data/NOTICE.md).")


def import_(a):
    import psycopg

    url = os.environ.get("NOW_DATABASE_URL")
    if not url:
        sys.exit("Set NOW_DATABASE_URL to the database's connection string (never pass it as an argument).")
    try:
        info = psycopg.conninfo.conninfo_to_dict(url)
    except Exception:
        sys.exit("NOW_DATABASE_URL is not a valid connection string.")  # never echo any of it
    # Local only when the string itself names this machine and nothing else; PGHOST, PGHOSTADDR
    # and PGSSLMODE from the environment are not trusted to make a connection local or safe.
    hosts = [h for h in (info.get("host") or "").split(",") if h]
    local = (
        bool(hosts)
        and all(h in ("localhost", "127.0.0.1", "::1") for h in hosts)
        and info.get("hostaddr") in (None, "127.0.0.1", "::1")
    )
    if not local and info.get("sslmode") not in ("require", "verify-ca", "verify-full"):
        sys.exit("A remote database needs sslmode=require (or verify-full) in NOW_DATABASE_URL.")

    with open(a.csv, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    if not rows or list(rows[0].keys()) != COLUMNS:
        sys.exit(f"{a.csv} is not an extract from this script (expected columns: {', '.join(COLUMNS)}).")

    with psycopg.connect(url) as con:
        with con.cursor() as cur:
            # Give up rather than hold up members: wait at most 5 s for a lock, 10 min in all.
            cur.execute("SET LOCAL lock_timeout = '5s'")
            cur.execute("SET LOCAL statement_timeout = '10min'")
            cur.execute("TRUNCATE app.overture_staging")
            with cur.copy(f"COPY app.overture_staging ({', '.join(COLUMNS)}) FROM STDIN") as copy:
                for r in rows:
                    copy.write_row([
                        r["overture_id"], r["name"], r["overture_category"], r["confidence"],
                        r["operating_status"] or None, r["sources"], r["lon"], r["lat"],
                    ])
            cur.execute("SELECT private.apply_overture_import(%s, %s::real)", [a.release, a.min_confidence])
            counts = cur.fetchone()[0]
        print(json.dumps(counts, indent=2))
        if a.dry_run:
            con.rollback()
            print("Dry run: nothing was changed.")
        else:
            con.commit()
            print(f"Imported release {a.release}. Places sent to review wait in app.place_import_reviews.")


p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
sub = p.add_subparsers(dest="command", required=True)

e = sub.add_parser("extract", help="Overture places in a box to a CSV")
e.add_argument("--release", default="2026-09-23.1")
e.add_argument("--bbox", nargs=4, type=float, metavar=("XMIN", "YMIN", "XMAX", "YMAX"), default=LAGOS_STATE)
e.add_argument("--min-confidence", type=float, default=0.7)
e.add_argument("--out", default="places.csv")
e.set_defaults(run=extract)

i = sub.add_parser("import", help="load an extract into the database and apply it")
i.add_argument("csv")
i.add_argument("--release", required=True, help="the Overture release the CSV came from, e.g. 2026-09-23.1")
i.add_argument("--min-confidence", type=float, default=0.7)
i.add_argument("--dry-run", action="store_true", help="show the counts, then roll back")
i.set_defaults(run=import_)

a = p.parse_args()
a.run(a)
