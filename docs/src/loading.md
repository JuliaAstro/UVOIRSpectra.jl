# Loading spectra

## One spectrum

[`read_spectrum`](@ref) returns one `SpectrumBase.SingleSpectrum`. It throws an
error when the product contains multiple spectra so that data is not silently
discarded.

```julia
spec = read_spectrum("observation_x1d.fits.gz")
```

## Collections

[`read_spectra`](@ref) always returns a vector. This covers products containing
multiple sources, spectral orders, or `EXTRACT1D` extensions.

```julia
spectra = read_spectra("observation_c1d.fits")
length(spectra)
```

Each spectrum keeps source, spectral-order, slit, and extension information in
its metadata. Additional FITS columns are available through `spec.columns`.
Common columns also have aliases such as `spec.errors`, `spec.quality`, and
`spec.background` when present.

Wavelength and flux units are attached with Unitful without converting the
stored values. Empty required unit headers produce unitless values and a
warning. Unrecognized non-empty units produce an error.

## Converting units

Compatible wavelength and flux units can be converted with `Unitful.uconvert`.
For example, this converts micrometres to nanometres and janskys to
millijanskys:

```julia
using SpectrumBase: flux_axis, spectral_axis, spectrum
using Unitful, UnitfulAstro

spec = read_spectrum("observation_x1d.fits")

converted = spectrum(
    uconvert.(u"nm", spectral_axis(spec)),
    uconvert.(u"mJy", flux_axis(spec));
    spec.meta...,
)
```

This also works for conversions such as `W/m^2/μm` to `W/m^2/nm`.

Wavelength and frequency axes can be converted with SpectrumBase:

```julia
using SpectrumBase: to_frequency, to_wavelength

frequency_spec = to_frequency(spec; unit = u"THz")
wavelength_spec = to_wavelength(frequency_spec; unit = u"μm")
```

These functions use ``ν = c/λ`` and preserve the flux values. They do not
convert ``F_λ`` to ``F_ν`` because loaded products may already use a
frequency-based flux unit such as `Jy` even when their spectral axis is
wavelength.

For padded vector-valued rows, `N_ALONGDISP` sets the vector length. Non-finite
wavelength samples inside that range are removed together with the matching
flux, uncertainty, quality, and auxiliary samples.

## Inspecting products

[`inspect_product`](@ref) reads the headers and reports the detected product
without loading the science arrays:

```julia
info = inspect_product("observation_s3d.fits")
info.product
info.kind
info.hdus
```

This is useful for identifying unsupported image, cube, and time-series
products before attempting to load them as spectra.
