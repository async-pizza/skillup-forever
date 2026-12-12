#!/usr/bin/env python3
"""The forever-db pin: the Polestar project's published quest database, the build's second source.

`FDB_TAG` follows the newest `data-v*` release of https://github.com/fitzforge/polestar (tools/bump_pins.py
moves it beside the generator pins). `FDB_ASSET` is the zip asset of that release and `FDB_SHA256` its
checksum, as the release's own SHA256SUMS states it. The database is GPL-3.0 (their own layer CC BY 4.0) and
carries every source's credit in its NOTICE.md; see THIRD_PARTY.md for what SkillUp reads from it.
"""

FDB_TAG = "data-v2026.12.1"
FDB_ASSET = "forever-db-2026.12.1.zip"
FDB_SHA256 = "ded2968d38434f5d9176e1cec7bfaf9b343332c7a8c941e495af7fe8e5bdd586"
FDB_URL = f"https://github.com/fitzforge/polestar/releases/download/{FDB_TAG}/{FDB_ASSET}"
