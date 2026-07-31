using Test
using UVOIRSpectra

root = get(ENV, "UVOIR_SPECTRA_TEST_DATA", "")
isempty(root) && error("Set UVOIR_SPECTRA_TEST_DATA to the gsoc/tests directory.")

fixed_slit = joinpath(
    root,
    "jw07929",
    "level_2",
    "jw07929088001_03102_00010_nrs1_x1d.fits.gz",
)
ifu = joinpath(
    root,
    "jw06641",
    "level_3",
    "jw06641-o003_t001_nirspec_g235h-f170lp_x1d.fits.gz",
)
wfss_directory = joinpath(
    root,
    "MAST_2026-07-05T1148",
    "JWST",
    "jw01571-c1071_t000_niriss_f115w-gr150r",
)
c1d = joinpath(wfss_directory, "jw01571-c1071_t000_niriss_f115w-gr150r_c1d.fits")
x1d = joinpath(wfss_directory, "jw01571-c1071_t000_niriss_f115w-gr150r_x1d.fits")

@testset "real JWST products" begin
    @test length(read_spectrum(fixed_slit)) == 1401
    @test length(read_spectrum(ifu)) == 3814
    @test length(read_spectra(c1d)) == 113
    @test length(read_spectra(x1d)) == 1200
end

soss_directory = joinpath(
    root,
    "soss",
    "MAST_2026-07-24T1039",
    "JWST",
    "jw01209-o001_t001_niriss_clear-gr700xd",
)
soss_x1d = joinpath(soss_directory, "jw01209-o001_t001_niriss_clear-gr700xd_x1d.fits")
soss_c1d = joinpath(soss_directory, "jw01209-o001_t001_niriss_clear-gr700xd_c1d.fits")

nircam_wfss = joinpath(
    root,
    "grism",
    "MAST_2026-07-24T1051",
    "JWST",
    "jw01187-c1007_s06759_nircam_f277w-grismc",
    "jw01187-c1007_s06759_nircam_f277w-grismc_x1d.fits",
)

miri_slit = joinpath(
    root,
    "mirislit",
    "MAST_2026-07-24T1052",
    "JWST",
    "jw06582-o002_t001_miri_p750l",
    "jw06582-o002_t001_miri_p750l_x1d.fits",
)

miri_ifu = joinpath(
    root,
    "miriifu",
    "MAST_2026-07-24T1053",
    "JWST",
    "jw01566-o014_t006_miri_ch4-medium",
    "jw01566-o014_t006_miri_ch4-medium_x1d.fits",
)

nirspec_msa = joinpath(
    root,
    "msa",
    "MAST_2026-07-24T1056",
    "JWST",
    "jw03222-o002_b000000032_nirspec_f290lp-g395m",
    "jw03222-o002_b000000032_nirspec_f290lp-g395m_x1d.fits",
)

@testset "additional observing modes" begin
    soss_x1d_spectra = read_spectra(soss_x1d)
    soss_c1d_spectra = read_spectra(soss_c1d)
    @test inspect_product(soss_x1d).exposure_type == "NIS_SOSS"
    @test inspect_product(soss_c1d).product == :c1d
    @test length.(soss_x1d_spectra) == [2041, 839, 839]
    @test length.(soss_c1d_spectra) == [2041, 839, 839]
    @test getproperty.(soss_x1d_spectra, :spectral_order) == [1, 2, 3]

    nircam_spectra = read_spectra(nircam_wfss)
    @test inspect_product(nircam_wfss).exposure_type == "NRC_WFSS"
    @test length(nircam_spectra) == 16
    @test length.(nircam_spectra) == [
        1045, 1220, 1230, 1218, 1211, 534, 372, 527,
        379, 536, 370, 546, 361, 1036, 1047, 1054,
    ]
    @test all(==(6759), getproperty.(nircam_spectra, :source_id))

    miri_slit_spectrum = read_spectrum(miri_slit)
    @test inspect_product(miri_slit).exposure_type == "MIR_LRS-FIXEDSLIT"
    @test length(miri_slit_spectrum) == 388

    miri_ifu_spectrum = read_spectrum(miri_ifu)
    @test inspect_product(miri_ifu).exposure_type == "MIR_MRS"
    @test length(miri_ifu_spectrum) == 632

    nirspec_msa_spectrum = read_spectrum(nirspec_msa)
    @test inspect_product(nirspec_msa).exposure_type == "NRS_MSASPEC"
    @test length(nirspec_msa_spectrum) == 1210
    @test nirspec_msa_spectrum.source_id == 32
end
