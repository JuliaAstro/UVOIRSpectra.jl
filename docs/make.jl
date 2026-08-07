using Documenter
using Documenter.Remotes: GitHub
using UVOIRSpectra

makedocs(;
    modules = [UVOIRSpectra],
    sitename = "UVOIRSpectra.jl",
    authors = "James Lee and contributors",
    repo = GitHub("JuliaAstro/UVOIRSpectra.jl"),
    format = Documenter.HTML(;
        canonical = "https://juliaastro.org/UVOIRSpectra/stable/",
        edit_link = "main",
        warn_outdated = true,
    ),
    pages = [
        "Home" => "index.md",
        "Loading spectra" => "loading.md",
        "API reference" => "reference.md",
    ],
)

deploydocs(;
    repo = "github.com/JuliaAstro/UVOIRSpectra.jl.git",
    devbranch = "main",
    push_preview = true,
    versions = ["stable" => "v^", "v#.#"],
)
