# libpostal from Python

[libpostal](https://github.com/openvenues/libpostal) splits free-text addresses from any country into their parts and normalizes them. This module installs it with its data; the Python bindings are the package [`postal`](https://github.com/openvenues/pypostal), installed per project.

The outputs below are from `postal` 1.1.11 with libpostal 1.1.4 on Python 3.13.

## Setup

1. Enable it for the user in `vars.nix`:

   ```nix
   libpostal.users.max = true;
   ```

2. Rebuild, then restart WSL (`wsl --shutdown` in Windows), so that every program gets the new variables.
3. Install the bindings in the project, with one of:

   ```bash
   poetry add postal
   uv add postal
   pip install postal    # in a virtual environment
   ```

`postal` is compiled during the installation. The module provides what that needs:

| Part | For |
|---|---|
| libpostal with its data (about 2 GB) | The library itself; `libpostal_data download` isn't needed |
| gcc | Compiling `postal`, which has no wheels for Linux |
| `C_INCLUDE_PATH`, `LIBRARY_PATH` | gcc finds libpostal's header and library |
| `LD_LIBRARY_PATH` | Python finds `libpostal.so.1` on import, also when the libpostal that `postal` was compiled with is gone after an update |

## Parsing

`parse_address(address, language=None, country=None)` returns a list of `(value, label)`, in the order of the text:

```python
from postal.parser import parse_address

parse_address("Bahnhofstrasse 1, 8001 Zürich, Schweiz")
# [('bahnhofstrasse', 'road'), ('1', 'house_number'), ('8001', 'postcode'),
#  ('zürich', 'city'), ('schweiz', 'country')]
```

As a dictionary, keeping every value if a label occurs more than once:

```python
from collections import defaultdict

def parse(address: str) -> dict[str, list[str]]:
    parts = defaultdict(list)
    for value, label in parse_address(address):
        parts[label].append(value)
    return dict(parts)
```

More European addresses:

| Address | Result |
|---|---|
| `Musterstr. 12a 80331 München` | road `musterstr.`, house_number `12a`, postcode `80331`, city `münchen` |
| `10 bis avenue des Champs-Élysées 75008 Paris` | house_number `10 bis`, road `avenue des champs-élysées`, postcode `75008`, city `paris` |
| `Via Giuseppe Garibaldi 15/B, 20121 Milano MI, Italia` | road `via giuseppe garibaldi`, house_number `15/b`, postcode `20121`, city `milano`, state_district `mi`, country `italia` |
| `ul. Marszałkowska 84/92 m. 15, 00-514 Warszawa, Polska` | road `ul. marszałkowska`, house_number `84/92`, unit `m. 15`, postcode `00-514`, city `warszawa`, country `polska` |
| `Flat 4, 221B Baker Street, London NW1 6XE` | unit `flat 4`, house_number `221b`, road `baker street`, city `london`, postcode `nw1 6xe` |
| `12 rue de la Gare, L-1611 Luxembourg` | house_number `12`, road `rue de la gare`, postcode `l-1611`, **country** `luxembourg`, no city |
| `Calle de Alcalá 45, 3º izq, 28014 Madrid` | road `calle de alcalá`, house_number **`45 3º izq`**, postcode `28014`, city `madrid` |

All labels are listed in [libpostal's README](https://github.com/openvenues/libpostal#parser-labels).

## Normalizing

`expand_address` writes out abbreviations and returns all plausible variants, for comparing or searching addresses. Give the language if it's known; otherwise libpostal guesses it.

```python
from postal.expand import expand_address

expand_address("12 av. de la Gare", languages=["fr"])
# ['12 avenue de la gare']

expand_address("Musterstr. 12a", languages=["de"])
# ['musterstrasse 12a', 'musterstrasse 12 allee', 'musterstrasse 12 a',
#  'muster strasse 12a', 'muster strasse 12 allee', 'muster strasse 12 a']
```

Two addresses can be the same if their variants overlap. The first variant isn't necessarily the best one.

## Comparing parts

```python
from postal.dedupe import is_house_number_duplicate, is_street_duplicate

is_street_duplicate("Musterstr.", "Musterstraße", languages=["de"])   # EXACT_DUPLICATE
is_street_duplicate("Musterstr.", "Hauptstraße", languages=["de"])    # NON_DUPLICATE
is_house_number_duplicate("12a", "12 A", languages=["de"])            # EXACT_DUPLICATE
```

The results are values of `postal.dedupe.duplicate_status`. There are more functions of this kind for units, floors, postcodes, PO boxes and names.

## Good to know

- **Lower case:** the results are in lower case. Keep the original text if the spelling matters.
- **No validation:** libpostal always returns its best guess, also for text that isn't an address or an address that doesn't exist.
- **Check the result:** floor and flat can end up in the house number (Madrid above), and a city named like its country becomes the country (Luxembourg above).
- **Memory:** `postal.parser` loads its model on import and takes about 1.9 GB per process, `postal.expand` alone about 0.2 GB. Import once per process and mind the number of worker processes.

## Problems

| Problem | Cause and fix |
|---|---|
| `libpostal/libpostal.h: No such file or directory` or `gcc` not found during the installation | The user isn't enabled, or the shell or IDE is from before the rebuild. Check `echo $C_INCLUDE_PATH`, restart WSL |
| `libpostal.so.1: cannot open shared object file` on import | The libpostal that `postal` was compiled with was removed, and `LD_LIBRARY_PATH` lacks the current one. Same check with `echo $LD_LIBRARY_PATH`, or reinstall `postal` |
| `libpostal_near_dupe_name_hashes` error during the installation | libpostal is older than `postal` needs, e.g. nixpkgs' 1.1. The version is pinned in `vars.nix` (`packageVersions.libpostal`) |

Libraries that need nothing installed system-wide are compared in [HANDOFF.md](../../../HANDOFF.md#python-libraries-for-parsing-addresses).
