# Loading spectra

UVOIRSpectra currently reads extracted JWST `x1d` and `c1d` FITS products.
Both ordinary `.fits` files and gzip-compressed `.fits.gz` files are accepted.

## Choose a loading function

| Situation | Function | Result |
|:--|:--|:--|
| The file contains exactly one spectrum | `read_spectrum(path)` | one `SingleSpectrum` |
| The file may contain several sources or orders | `read_spectra(path)` | a vector of spectra |
| You want to identify the product before loading it | `inspect_product(path)` | a descriptive named tuple |

`read_spectrum` does not silently select the first result. If the file contains
more than one usable spectrum, it reports how many it found and asks you to use
`read_spectra`.

## Inspect before loading

Inspection reads the FITS headers without loading the science arrays:

```julia
using UVOIRSpectra

path = "jw07929088001_03102_00010_nrs1_x1d.fits.gz"
info = inspect_product(path)

info.product          # :x1d
info.kind             # :single_spectrum or :spectra_collection
info.spectrum_count   # number suggested by the table layout
info.instrument       # for example, "NIRSPEC"
info.exposure_type    # for example, "NRS_FIXEDSLIT"
info.target
```

The `hdus` field gives a summary of every FITS extension:

```julia
for hdu in info.hdus
    println(hdu.index, "  ", hdu.extname, "  rows=", hdu.rows)
end
```

`spectrum_count` is estimated from the FITS table shape. The number returned by
`read_spectra` can be smaller if rows contain no usable wavelength samples.

## Read one spectrum

NIRSpec fixed-slit and IFU `x1d` products commonly contain one extracted 1D
spectrum:

```julia
using UVOIRSpectra
using SpectrumBase: flux_axis, spectral_axis
using Unitful: unit

spec = read_spectrum(path)

length(spec)
first(spectral_axis(spec))
first(flux_axis(spec))
unit(first(spectral_axis(spec)))
unit(first(flux_axis(spec)))
```

The result is a `SpectrumBase.SingleSpectrum`. Its spectral and flux axes have
the same number of samples. Units are read from the corresponding FITS
`TUNITn` headers and attached without changing the stored values.

To request `Float32` values instead of the default `Float64`:

```julia
spec = read_spectrum(path; T = Float32)
```

## Read a collection

NIRISS and NIRCam WFSS products can contain several sources, while SOSS and
other observing modes can contain several spectral orders or extensions. Use
`read_spectra` for these files:

```julia
spectra = read_spectra("observation_c1d.fits")

length(spectra)
first_spec = spectra[1]
first_spec.source_id
first_spec.spectral_order
length(first_spec)
```

You can select a particular source using its metadata:

```julia
source_10 = filter(spec -> spec.source_id == 10, spectra)
```

A vector-valued table row becomes one spectrum. When a file contains several
`EXTRACT1D` or `COMBINE1D` extensions, spectra from all matching extensions are
placed into the same returned vector. Their original location remains visible
through `spec.extension` and `spec.extension_version`.

## Spectrum metadata

FITS information is stored in each spectrum's metadata and can be accessed as
normal properties:

```julia
spec.product
spec.telescope
spec.instrument
spec.detector
spec.exposure_type
spec.target
spec.filter
spec.grating
spec.source_id
spec.spectral_order
spec.slit
spec.extension
spec.extension_version
```

The original unit strings are retained separately from the attached units:

```julia
spec.wavelength_units
spec.flux_units
spec.column_units
```

Common optional columns receive convenient aliases when present:

```julia
spec.errors
spec.quality
spec.background
spec.background_error
spec.flux_var_poisson
spec.flux_var_rnoise
spec.flux_var_flat
spec.weight
spec.n_input
```

All additional table columns remain available in `spec.columns`, using their
original FITS column names as symbols:

```julia
keys(spec.columns)
spec.columns[:DQ]
```

Not every product contains every field. Use `hasproperty` before accessing an
optional alias:

```julia
if hasproperty(spec, :errors)
    errors = spec.errors
end
```

## Invalid samples and quality flags

Non-finite wavelength samples, such as `NaN`, cannot identify a spectral
coordinate. The loader removes them and removes the corresponding entries from
flux, uncertainty, quality, and other per-sample columns.

Non-finite flux values are retained because a valid wavelength may still have
an unavailable flux measurement. `DQ` values are preserved as `spec.quality`,
but the loader does not automatically discard samples marked as bad.

For padded vector-valued rows, `N_ALONGDISP` sets the number of stored samples.
If it disagrees with the number of finite wavelengths, the loader uses
`N_ALONGDISP` and emits a warning.

Rows with no valid wavelength samples are skipped. One summary warning reports
how many rows were skipped.

## Units and warnings

If a required `WAVELENGTH` or `FLUX` unit header is empty, the loader returns
unitless values and emits a warning. An unrecognized non-empty unit produces an
error rather than silently attaching the wrong unit.

For unit conversion, wavelength-frequency conversion, and reddening examples,
see [Working with spectra](@ref).

## Unsupported products

Products such as `cal`, `s2d`, and `s3d` represent spectral images or cubes,
while `i2d`, `rate`, and `rateints` are image-like products. Time-series
`x1dints` products also need a different representation. They can be identified
with `inspect_product`, but `read_spectrum` and `read_spectra` currently reject
them with an error.

```julia
info = inspect_product("observation_s3d.fits")
info.product  # :s3d
info.kind     # :spectral_image
```
