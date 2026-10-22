# Data notice

`overture-lekki-vi-places-2026-09-23.1.csv` is an extract of the Overture Maps Foundation
places theme, release 2026-09-23.1, for the bounding box lon 3.39–3.50, lat 6.415–6.455
(Victoria Island, Oniru, Lekki Phase 1 and part of Ikoyi). It was produced by
`scripts/overture_places.py` on 2026-10-13. It has 8,679 rows.

The data is © Overture Maps Foundation and its contributors.
- Records sourced from Foursquare are licensed under Apache 2.0.
- All other records (about 97% of these, mostly Meta) are licensed under CDLA-Permissive-2.0: https://cdla.dev/permissive-2-0/
- Overture's attribution guidance: https://docs.overturemaps.org/attribution/

Check the licence again on every new release before shipping any of this data in the app.

The all-Lagos import (DB-47) is made with `scripts/overture_places.py extract` and `import`. Its extracts are not committed. The database keeps each imported place's Overture ID, source datasets and release in `app.overture_links`, for attribution and the licence check (NFR-LEG-01). It imports only places whose sources are all in `app.overture_licensed_sources`: for release 2026-09-23.1, Foursquare (Apache 2.0) and Overture, meta, Microsoft, AllThePlaces, DAC and PinMeTo (CDLA-Permissive-2.0). A place with any other source, OpenStreetMap above all (ODbL), is skipped and counted. Add a source there only after checking its licence.

The file holds business names, categories, locations and source datasets only. It holds no data about people.
