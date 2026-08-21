# UVOIRSpectra.jl

Utilities for loading extracted ultraviolet, optical, and infrared spectra into
[SpectrumBase.jl](https://github.com/JuliaAstro/SpectrumBase.jl).

This package is under active development. The first release supports extracted
JWST `x1d` and `c1d` FITS products. It does not yet support spectral images,
cubes, ordinary images, or time-series `x1dints` products.

The loader has been tested with NIRSpec fixed-slit, IFU, and MSA products;
NIRISS WFSS and SOSS products; NIRCam WFSS products; and MIRI LRS and MRS
products.

## Installation

UVOIRSpectra and the renamed SpectrumBase package are not registered under
their current names yet. Install both directly from GitHub:

```julia
import Pkg
Pkg.add(url="https://github.com/JuliaAstro/SpectrumBase.jl")
Pkg.add(url="https://github.com/JuliaAstro/UVOIRSpectra.jl")
```

Vector-valued WFSS products also require the pending FITSFiles fixes for
one-dimensional `TDIM` values and scaled unsigned integer columns. These will
work through the normal installation once the fixes are released.

The development documentation is available at
[juliaastro.org/UVOIRSpectra/dev](https://juliaastro.org/UVOIRSpectra/dev/).

## Reading one spectrum

Use `read_spectrum` when the file contains exactly one spectrum, such as a
NIRSpec fixed-slit or extracted IFU `x1d` product.

```julia
using UVOIRSpectra
using SpectrumBase: flux_axis, spectral_axis

spec = read_spectrum("jw07929088001_03102_00010_nrs1_x1d.fits.gz")

spectral_axis(spec)
flux_axis(spec)
spec.errors
spec.quality
spec.instrument
spec.exposure_type
```

Wavelength and flux units are attached using Unitful. Values are not converted:
a FITS wavelength stored as `1.2` with `TUNIT = "um"` becomes `1.2 μm`.
If a required unit header is empty, the values remain unitless and the loader
warns instead of rejecting the spectrum.

## Reading a collection

Use `read_spectra` whenever a product contains more than one spectrum. This
includes multi-source NIRISS and NIRCam WFSS products, as well as NIRISS SOSS
products containing multiple spectral orders.

```julia
spectra = read_spectra("jw01571-c1071_t000_niriss_f115w-gr150r_c1d.fits")

length(spectra)
spectra[1].source_id
spectra[1].spectral_order
spectra[1].columns
```

Each element is a `SpectrumBase.SingleSpectrum`. Source, order, slit, and FITS
extension information are stored in its metadata. A source ID may come from
either a table column or an HDU header. Non-finite wavelength padding is
removed. For padded vector columns, `N_ALONGDISP` sets the stored vector length;
the loader warns if it disagrees with the finite wavelength count. Rows
containing no valid wavelength samples are skipped with one summary warning per
file.

## Inspecting a product

`inspect_product` reads FITS headers without loading the science arrays.

```julia
info = inspect_product("observation_s3d.fits.gz")

info.product
info.kind
info.instrument
info.exposure_type
info.hdus
```

Supported products are classified as either `:single_spectrum` or
`:spectra_collection`. Unsupported `cal`, `s2d`, `s3d`, `i2d`, `rate`,
`rateints`, and `x1dints` files are identified but rejected by the spectrum
readers with an `ArgumentError`.

## Tests

The portable test suite generates small FITS products:

```julia
import Pkg
Pkg.test()
```

The optional real-data checks use the files in the GSoC test directory:

```bash
UVOIR_SPECTRA_TEST_DATA=/path/to/gsoc/tests \
    julia --project=. test/real_data.jl
```

These checks cover the major one-dimensional table layouts currently supported
by the loader. The FITS files remain outside the package and are not required
by `Pkg.test()`.
