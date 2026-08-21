# Working with spectra

UVOIRSpectra loads FITS data into SpectrumBase spectra. Operations on the
loaded spectrum, such as reading its axes, converting units, and applying
reddening, are provided by SpectrumBase and Unitful.

## Inspecting the axes

```julia
using UVOIRSpectra
using SpectrumBase: flux_axis, spectral_axis
using Unitful, UnitfulAstro

spec = read_spectrum("observation_x1d.fits")

wavelength = spectral_axis(spec)
flux = flux_axis(spec)

first(wavelength)
first(flux)
```

The units come from the FITS table headers. UVOIRSpectra attaches those units
but does not convert the values while loading.

## Compatible unit conversions

Use `uconvert.` to convert between units with the same physical dimension. The
dot applies the conversion to every element of the axis.

```julia
wavelength_nm = uconvert.(u"nm", spectral_axis(spec))
flux_mjy = uconvert.(u"mJy", flux_axis(spec))
```

Examples of compatible conversions include:

| Input | Output | Supported by `uconvert` |
|:--|:--|:--|
| `μm` | `nm` | yes |
| `angstrom` | `μm` | yes |
| `Jy` | `mJy` | yes |
| `W/m^2/μm` | `W/m^2/nm` | yes |
| `μm` | `THz` | no; use `to_frequency` |

To construct a spectrum from the converted values while retaining its
metadata:

```julia
using SpectrumBase: spectrum

converted = spectrum(wavelength_nm, flux_mjy; spec.meta...)
```

The original `spec` is not modified.

## Wavelength and frequency

Wavelength and frequency have different physical dimensions, so they cannot be
converted using ordinary `uconvert`. They are related by

```math
ν = \frac{c}{λ}, \qquad λ = \frac{c}{ν}.
```

SpectrumBase provides `to_frequency` and `to_wavelength`:

```julia
using SpectrumBase: to_frequency, to_wavelength

frequency_spec = to_frequency(spec; unit = u"THz")
wavelength_spec = to_wavelength(frequency_spec; unit = u"μm")
```

For example, the corresponding frequencies for wavelengths of `1`, `1.5`, and
`2 μm` are approximately `299.79`, `199.86`, and `149.90 THz`. Frequency
decreases as wavelength increases.

These functions change only the spectral axis. Flux values, flux units, and
metadata are preserved. In particular, they do not automatically convert
wavelength-based flux density ``F_λ`` into frequency-based flux density
``F_ν``. This distinction matters because JWST products may already store flux
in `Jy`, an ``F_ν`` unit, while using wavelength for the spectral axis.

## Reddening and dereddening

For wavelength spectra covered by a supported DustExtinction law,
SpectrumBase provides `redden` and `deredden`:

```julia
using SpectrumBase: redden, deredden

reddened = redden(spec, 0.3)
corrected = deredden(reddened, 0.3)
```

The value `0.3` is ``A_V``, the total extinction in the V band. The default
extinction law is `CCM89` with ``R_V = 3.1``. These operations change flux but
do not move the wavelength axis.

The non-mutating functions above return new spectra. Their `!` variants modify
the supplied spectrum directly:

```julia
using SpectrumBase: redden!, deredden!

redden!(spec, 0.3)
deredden!(spec, 0.3)
```

Dust reddening is intended for supported ultraviolet, optical, and infrared
wavelength ranges. It is not a replacement for X-ray absorption models.
