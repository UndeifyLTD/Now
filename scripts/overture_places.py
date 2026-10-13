"""Pull Overture Maps places inside a bounding box into a CSV.

Used on 2026-10-13 to check how much of Lekki Phase 1 and Victoria Island the free
place data covers (see docs/research/2026-10-13-concept-research.md, section 3).

    pip install duckdb
    python scripts/overture_places.py                      # Lekki/VI defaults
    python scripts/overture_places.py --release 2026-09-23.1 --bbox 3.39 6.415 3.50 6.455 --out out.csv

Latest releases: https://docs.overturemaps.org/release/latest/
"""
import argparse

import duckdb

p = argparse.ArgumentParser()
p.add_argument("--release", default="2026-09-23.1")
p.add_argument("--bbox", nargs=4, type=float, metavar=("XMIN", "YMIN", "XMAX", "YMAX"),
               default=[3.39, 6.415, 3.50, 6.455])  # VI, Oniru, Lekki Phase 1, part of Ikoyi
p.add_argument("--out", default="places.csv")
a = p.parse_args()
xmin, ymin, xmax, ymax = a.bbox

con = duckdb.connect()
con.sql("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
con.sql(f"""
COPY (
  SELECT id, names.primary AS name, taxonomy.primary AS cat, basic_category AS bcat,
         operating_status AS status, list_transform(sources, s -> s.update_time)[1] AS upd,
         confidence, list_transform(sources, s -> s.dataset) AS ds,
         bbox.xmin AS lon, bbox.ymin AS lat
  FROM read_parquet('s3://overturemaps-us-west-2/release/{a.release}/theme=places/type=place/*',
                    hive_partitioning=1)
  WHERE bbox.xmin BETWEEN {xmin} AND {xmax} AND bbox.ymin BETWEEN {ymin} AND {ymax}
) TO '{a.out}' (HEADER)""")

food = ("cat SIMILAR TO '.*(restaurant|bar|lounge|night_club|cafe|fast_food|pub|cocktail|hookah"
        "|bistro|grill|bakery|brewery|wine|beach).*' AND cat NOT LIKE '%barber%'")
print(con.sql(f"""SELECT count(*) AS total,
                         count(*) FILTER ({food}) AS food_drink,
                         count(*) FILTER ({food} AND confidence >= 0.7) AS food_drink_conf70
                  FROM read_csv_auto('{a.out}')"""))
