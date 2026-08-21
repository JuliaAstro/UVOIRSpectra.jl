# Building the documentation

The documentation can be built from a local UVOIRSpectra checkout. During
development, use the neighboring SpectrumBase checkout so that unreleased
SpectrumBase changes are available.

## Set up the environment

From the UVOIRSpectra repository:

```bash
cd /Users/james.lee/Documents/WORK/gsoc/UVOIRSpectra
julia --project=docs
```

At the Julia prompt, run:

```julia
import Pkg

Pkg.develop(path=pwd())
Pkg.develop(path="../Spectra.jl")
Pkg.instantiate()
```

Although the local directory is currently named `Spectra.jl`, its
`Project.toml` identifies the package as SpectrumBase.

## Build the site

Still from the UVOIRSpectra repository, either run this inside Julia:

```julia
include("docs/make.jl")
```

or leave Julia and run:

```bash
julia --project=docs docs/make.jl
```

Documenter writes the rendered site to `docs/build`.

## Preview in a browser

Serve the generated files from the repository root:

```bash
python3 -m http.server 8000 --directory docs/build
```

Then open [http://localhost:8000](http://localhost:8000). Stop the server with
`Ctrl-C`.

When documentation source files change, run the build command again and
refresh the browser.
