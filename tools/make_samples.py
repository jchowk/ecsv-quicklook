"""Write a set of ECSV test files exercising the features the previewer must handle."""
import sys
from pathlib import Path

import numpy as np
import astropy.units as u
from astropy.coordinates import SkyCoord
from astropy.table import MaskedColumn, QTable, Table
from astropy.time import Time

BASE_DIR = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "samples"
BASE_DIR.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(42)

# 1. Units, formats, descriptions, masked values, strings with spaces/quotes, bools, table meta
n = 25
t = Table()
# Fixed-width string wide enough for the quoted name below
t["name"] = np.array([f"HII {i:03d}" for i in range(n)], dtype="U20")
t["name"][3] = 'knot "A", west'
t["ra"] = rng.uniform(35.6, 35.7, n) * u.deg
t["dec"] = rng.uniform(42.3, 42.4, n) * u.deg
t["flux"] = MaskedColumn(rng.lognormal(-35, 1, n), unit=u.erg / u.s / u.cm**2,
                         mask=rng.random(n) < 0.2, format=".3e",
                         description="H-alpha flux, extinction corrected")
t["v_lsr"] = rng.normal(530, 60, n) * u.km / u.s
t["v_lsr"].format = ".1f"
t["nseg"] = rng.integers(1, 9, n)
t["isolated"] = rng.random(n) > 0.5
t.meta["telescope"] = "WIYN 3.5m"
t.meta["comments"] = ["Generated for ECSV Quick Look testing", "Second comment line"]
t.meta["reduction"] = {"pipeline": "LBCgo", "version": "0.4.1", "params": {"fwhm": 1.2, "nsig": 3}}
t.meta["description"] = ("A rather long description string that should wrap across multiple lines in the "
                         "YAML header when PyYAML dumps it, to exercise folded plain scalars.")
t.write(BASE_DIR / "units_masked_meta.ecsv", overwrite=True)

# 2. Comma delimiter
t.write(BASE_DIR / "comma_delimited.ecsv", delimiter=",", overwrite=True)

# 3. Mixins: SkyCoord, Time, Quantity (serialized columns)
qt = QTable()
qt["coord"] = SkyCoord(rng.uniform(0, 360, 5), rng.uniform(-90, 90, 5), unit="deg", frame="icrs")
qt["obs_time"] = Time(59000 + rng.uniform(0, 100, 5), format="mjd")
qt["wave"] = rng.uniform(1100, 1800, 5) * u.AA
qt.write(BASE_DIR / "mixins.ecsv", overwrite=True)

# 4. Multidimensional and variable-length columns (JSON-encoded subtypes)
mt = Table()
mt["id"] = np.arange(4)
mt["vec"] = rng.normal(size=(4, 3))
mt["varlen"] = np.array([np.arange(k) for k in (1, 3, 2, 5)], dtype=object)
mt.write(BASE_DIR / "multidim.ecsv", overwrite=True)

# 5. Large table to check row limits / performance
big = Table({"i": np.arange(200_000), "x": rng.normal(size=200_000), "y": rng.normal(size=200_000)})
big["x"].unit = u.mJy
big.write(BASE_DIR / "large_200k.ecsv", overwrite=True)

# 6. No metadata at all, minimal header
Table({"a": [1, 2], "b": ["x", "y"]}).write(BASE_DIR / "minimal.ecsv", overwrite=True)
print("wrote samples to", BASE_DIR)
