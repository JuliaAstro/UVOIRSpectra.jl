# UVOIRSpectra.jl

UVOIRSpectra loads extracted ultraviolet, optical, and infrared spectra into
types provided by [SpectrumBase.jl](https://github.com/JuliaAstro/SpectrumBase.jl).

The first release supports extracted JWST `x1d` and `c1d` FITS products from
NIRSpec, NIRISS, NIRCam, and MIRI. Spectral images, cubes, ordinary images, and
time-series `x1dints` products are not supported yet.

## Installation

UVOIRSpectra and the renamed SpectrumBase package are not registered under
their current names yet. Install both from GitHub:

```julia
import Pkg
Pkg.add(url="https://github.com/JuliaAstro/SpectrumBase.jl")
Pkg.add(url="https://github.com/JuliaAstro/UVOIRSpectra.jl")
```

Vector-valued WFSS products require the pending FITSFiles fixes for
one-dimensional `TDIM` values and scaled unsigned integer columns. Normal
installation will include them after the fixes are released.

## Quick start

Use [`read_spectrum`](@ref) when a file contains exactly one extracted
spectrum:

```julia
using UVOIRSpectra
using SpectrumBase: flux_axis, spectral_axis

spec = read_spectrum("observation_x1d.fits")
spectral_axis(spec)
flux_axis(spec)
```

Use [`read_spectra`](@ref) for multi-source or multi-order products:

```julia
spectra = read_spectra("observation_c1d.fits")
spectra[1].source_id
spectra[1].spectral_order
```
