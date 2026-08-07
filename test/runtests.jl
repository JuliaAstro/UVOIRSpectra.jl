using Test
using CodecZlib
using FITSFiles
using UVOIRSpectra
using SpectrumBase: SingleSpectrum, flux_axis, spectral_axis
using Unitful: @u_str, unit, ustrip
using UnitfulAstro

function primary_hdu(; instrument = "NIRSPEC", exposure_type = "NRS_FIXEDSLIT")
    cards = FITSFiles.Card[
        FITSFiles.Card("SIMPLE", true),
        FITSFiles.Card("BITPIX", 8),
        FITSFiles.Card("NAXIS", 0),
        FITSFiles.Card("EXTEND", true),
        FITSFiles.Card("TELESCOP", "JWST"),
        FITSFiles.Card("INSTRUME", instrument),
        FITSFiles.Card("DETECTOR", "TEST"),
        FITSFiles.Card("EXP_TYPE", exposure_type),
        FITSFiles.Card("FILTER", "F115W"),
        FITSFiles.Card("PUPIL", "GR150R"),
        FITSFiles.Card("TARGNAME", "TEST TARGET"),
    ]
    FITSFiles.HDU(missing, cards)
end

function spectrum_hdu(data; extname = "EXTRACT1D", extver = 1, units)
    cards = FITSFiles.Card[
        FITSFiles.Card("EXTNAME", extname),
        FITSFiles.Card("EXTVER", extver),
        FITSFiles.Card("SPORDER", 1),
    ]

    for (column, column_unit) in units
        index = findfirst(==(column), keys(data isa NamedTuple ? data : first(data)))
        push!(cards, FITSFiles.Card("TUNIT$index", column_unit))
    end

    FITSFiles.HDU(data, cards)
end

function write_product(path, tables; instrument = "NIRSPEC", exposure_type = "NRS_FIXEDSLIT")
    primary = primary_hdu(; instrument = instrument, exposure_type = exposure_type)
    FITSFiles.write(path, [primary, tables...])
    path
end

function gzip_copy(source, destination)
    open(destination, "w") do output
        stream = CodecZlib.GzipCompressorStream(output)
        open(source, "r") do input
            write(stream, read(input))
        end
        close(stream)
    end
    destination
end

@testset "single x1d spectrum" begin
    mktempdir() do directory
        path = joinpath(directory, "single_x1d.fits")
        data = (;
            WAVELENGTH = [1.0, 1.1, 1.2],
            FLUX = [2.0, NaN, 4.0],
            FLUX_ERROR = [0.1, 0.2, 0.3],
            DQ = Int32[0, 1, 0],
            BACKGROUND = [0.01, 0.02, 0.03],
        )
        hdu = spectrum_hdu(data; units = [
            :WAVELENGTH => "um",
            :FLUX => "Jy",
            :FLUX_ERROR => "Jy",
            :BACKGROUND => "Jy",
        ])
        write_product(path, [hdu])

        spec = read_spectrum(path)

        @test spec isa SingleSpectrum
        @test length(spec) == 3
        @test unit(first(spectral_axis(spec))) == u"μm"
        @test unit(first(flux_axis(spec))) == u"Jy"
        @test ustrip.(spectral_axis(spec)) == data.WAVELENGTH
        @test isnan(ustrip(flux_axis(spec)[2]))
        @test spec.product == :x1d
        @test spec.instrument == "NIRSPEC"
        @test spec.exposure_type == "NRS_FIXEDSLIT"
        @test spec.wavelength_units == "um"
        @test spec.flux_units == "Jy"
        @test ustrip.(spec.errors) == data.FLUX_ERROR
        @test spec.quality == Int[0, 1, 0]
        @test ustrip.(spec.background) == data.BACKGROUND
        @test spec.source_id === missing
        @test spec.spectral_order == 1
        @test spec.extension == "EXTRACT1D"
        @test spec.extension_version == 1
        @test length(read_spectra(path)) == 1

        info = inspect_product(path)
        @test info.product == :x1d
        @test info.kind == :single_spectrum
        @test info.spectrum_count == 1
        @test info.instrument == "NIRSPEC"
    end
end

@testset "source identifier metadata" begin
    mktempdir() do directory
        header_path = joinpath(directory, "header_source_x1d.fits")
        header_hdu = spectrum_hdu(
            (WAVELENGTH = [1.0, 1.1], FLUX = [2.0, 3.0]);
            units = [:WAVELENGTH => "um", :FLUX => "Jy"],
        )
        push!(header_hdu.cards, FITSFiles.Card("SOURCEID", 32))
        write_product(header_path, [header_hdu])

        @test read_spectrum(header_path).source_id == 32

        column_path = joinpath(directory, "column_source_x1d.fits")
        column_hdu = spectrum_hdu(
            (
                SOURCE_ID = [44, 44],
                WAVELENGTH = [1.0, 1.1],
                FLUX = [2.0, 3.0],
            );
            units = [:WAVELENGTH => "um", :FLUX => "Jy"],
        )
        push!(column_hdu.cards, FITSFiles.Card("SOURCEID", 32))
        write_product(column_path, [column_hdu])

        @test read_spectrum(column_path).source_id == 44
    end
end

@testset "multi-source c1d spectrum" begin
    mktempdir() do directory
        path = joinpath(directory, "multi_c1d.fits")
        data = [
            (SOURCE_ID = 10, WAVELENGTH = [1.0, 1.1, NaN], FLUX = [2.0, NaN, 4.0],
                ERROR = [0.1, 0.2, 0.3], DQ = Int32[0, 1, 0], WEIGHT = [1.0, 2.0, 3.0]),
            (SOURCE_ID = 11, WAVELENGTH = [2.0, 2.1, 2.2], FLUX = [5.0, 6.0, 7.0],
                ERROR = [0.4, 0.5, 0.6], DQ = Int32[0, 0, 0], WEIGHT = [3.0, 2.0, 1.0]),
            (SOURCE_ID = 12, WAVELENGTH = [NaN, NaN, NaN], FLUX = [1.0, 2.0, 3.0],
                ERROR = [0.1, 0.1, 0.1], DQ = Int32[0, 0, 0], WEIGHT = [1.0, 1.0, 1.0]),
        ]
        hdu = spectrum_hdu(data; extname = "COMBINE1D", units = [
            :WAVELENGTH => "um",
            :FLUX => "Jy",
            :ERROR => "Jy",
        ])
        write_product(path, [hdu]; instrument = "NIRISS", exposure_type = "NIS_WFSS")

        spectra = @test_logs (:warn, r"Skipped 1 spectral row") read_spectra(path)

        @test length(spectra) == 2
        @test length(spectra[1]) == 2
        @test spectra[1].source_id == 10
        @test spectra[2].source_id == 11
        @test spectra[1].product == :c1d
        @test spectra[1].instrument == "NIRISS"
        @test ustrip.(spectra[1].errors) == [0.1, 0.2]
        @test spectra[1].quality == [0, 1]
        @test spectra[1].columns[:WEIGHT] == [1.0, 2.0]
        @test isnan(ustrip(flux_axis(spectra[1])[2]))

        error = try
            read_spectrum(path)
            nothing
        catch caught
            caught
        end
        @test error isa ArgumentError
        @test occursin("found 2", sprint(showerror, error))
        @test occursin("read_spectra", sprint(showerror, error))

        info = inspect_product(path)
        @test info.product == :c1d
        @test info.kind == :spectra_collection
        @test info.spectrum_count == 3
    end
end

@testset "N_ALONGDISP limits padded rows" begin
    mktempdir() do directory
        path = joinpath(directory, "padded_c1d.fits")
        data = [(
            SOURCE_ID = 10,
            WAVELENGTH = [1.0, 1.1, 1.2, 1.3],
            FLUX = [2.0, 3.0, 4.0, 5.0],
            ERROR = [0.1, 0.2, 0.3, 0.4],
            N_ALONGDISP = 2,
        )]
        hdu = spectrum_hdu(data; extname = "COMBINE1D", units = [
            :WAVELENGTH => "um",
            :FLUX => "Jy",
            :ERROR => "Jy",
        ])
        write_product(path, [hdu]; instrument = "NIRISS", exposure_type = "NIS_WFSS")

        spectra = @test_logs (:warn, r"N_ALONGDISP disagreed") read_spectra(path)

        @test length(spectra) == 1
        @test ustrip.(spectral_axis(only(spectra))) == [1.0, 1.1]
        @test ustrip.(flux_axis(only(spectra))) == [2.0, 3.0]
        @test ustrip.(only(spectra).errors) == [0.1, 0.2]

        padded_path = joinpath(directory, "nan_padded_c1d.fits")
        padded_data = [(
            WAVELENGTH = [1.0, 1.1, NaN, NaN],
            FLUX = [2.0, 3.0, NaN, NaN],
            N_ALONGDISP = 2,
        )]
        padded_hdu = spectrum_hdu(padded_data; extname = "COMBINE1D", units = [
            :WAVELENGTH => "um",
            :FLUX => "Jy",
        ])
        write_product(padded_path, [padded_hdu]; instrument = "NIRISS", exposure_type = "NIS_WFSS")
        padded_spec = only(@test_logs read_spectra(padded_path))
        @test ustrip.(spectral_axis(padded_spec)) == [1.0, 1.1]

        invalid_path = joinpath(directory, "invalid_length_c1d.fits")
        invalid_data = [(
            WAVELENGTH = [1.0, 1.1],
            FLUX = [2.0, 3.0],
            N_ALONGDISP = 3,
        )]
        invalid_hdu = spectrum_hdu(invalid_data; extname = "COMBINE1D", units = [
            :WAVELENGTH => "um",
            :FLUX => "Jy",
        ])
        write_product(invalid_path, [invalid_hdu]; instrument = "NIRISS", exposure_type = "NIS_WFSS")
        @test_throws ArgumentError read_spectra(invalid_path)
    end
end

@testset "missing required units" begin
    mktempdir() do directory
        path = joinpath(directory, "unitless_x1d.fits")
        hdu = spectrum_hdu(
            (WAVELENGTH = [1.0, 1.1], FLUX = [2.0, 3.0]);
            units = [:WAVELENGTH => "", :FLUX => ""],
        )
        write_product(path, [hdu])

        spec = @test_logs(
            (:warn, r"WAVELENGTH has no FITS unit"),
            (:warn, r"FLUX has no FITS unit"),
            read_spectrum(path),
        )

        @test spectral_axis(spec) == [1.0, 1.1]
        @test flux_axis(spec) == [2.0, 3.0]
        @test spec.wavelength_units == ""
        @test spec.flux_units == ""

        invalid_path = joinpath(directory, "invalid_unit_x1d.fits")
        invalid_hdu = spectrum_hdu(
            (WAVELENGTH = [1.0, 1.1], FLUX = [2.0, 3.0]);
            units = [:WAVELENGTH => "not-a-unit", :FLUX => "Jy"],
        )
        write_product(invalid_path, [invalid_hdu])
        @test_throws ArgumentError read_spectrum(invalid_path)
    end
end

@testset "multiple extensions and gzip" begin
    mktempdir() do directory
        path = joinpath(directory, "multiple_x1d.fits")
        first_hdu = spectrum_hdu((WAVELENGTH = [1.0, 1.1], FLUX = [2.0, 3.0]);
            extver = 1, units = [:WAVELENGTH => "um", :FLUX => "Jy"])
        second_hdu = spectrum_hdu((WAVELENGTH = [2.0, 2.1], FLUX = [4.0, 5.0]);
            extver = 2, units = [:WAVELENGTH => "um", :FLUX => "Jy"])
        write_product(path, [first_hdu, second_hdu])

        spectra = read_spectra(path)
        @test length(spectra) == 2
        @test getproperty.(spectra, :extension_version) == [1, 2]

        gzip_path = gzip_copy(path, path * ".gz")
        compressed = read_spectra(gzip_path)
        @test length(compressed) == 2
        @test spectral_axis(compressed[1]) == spectral_axis(spectra[1])
        @test flux_axis(compressed[2]) == flux_axis(spectra[2])
    end
end

@testset "type and validation" begin
    mktempdir() do directory
        valid_path = joinpath(directory, "float32_x1d.fits")
        valid_hdu = spectrum_hdu((WAVELENGTH = [1.0, 1.1], FLUX = [2.0, 3.0]);
            units = [:WAVELENGTH => "um", :FLUX => "Jy"])
        write_product(valid_path, [valid_hdu])
        spec = read_spectrum(valid_path; T = Float32)
        @test typeof(ustrip(first(spectral_axis(spec)))) == Float32
        @test typeof(ustrip(first(flux_axis(spec)))) == Float32

        missing_path = joinpath(directory, "missing_flux_x1d.fits")
        missing_hdu = spectrum_hdu((WAVELENGTH = [1.0, 1.1],);
            units = [:WAVELENGTH => "um"])
        write_product(missing_path, [missing_hdu])
        @test_throws ArgumentError read_spectra(missing_path)

        unsorted_path = joinpath(directory, "unsorted_x1d.fits")
        unsorted_hdu = spectrum_hdu((WAVELENGTH = [1.0, 1.2, 1.1], FLUX = [2.0, 3.0, 4.0]);
            units = [:WAVELENGTH => "um", :FLUX => "Jy"])
        write_product(unsorted_path, [unsorted_hdu])
        @test_throws ArgumentError read_spectra(unsorted_path)

        unsupported_path = joinpath(directory, "unsupported_cal.fits")
        unsupported_hdu = spectrum_hdu((WAVELENGTH = [1.0], FLUX = [2.0]);
            extname = "SCI", units = [:WAVELENGTH => "um", :FLUX => "Jy"])
        write_product(unsupported_path, [unsupported_hdu])
        @test_throws ArgumentError read_spectra(unsupported_path)

        time_series_path = joinpath(directory, "unsupported_x1dints.fits")
        write_product(time_series_path, [valid_hdu])
        @test inspect_product(time_series_path).product == :x1dints
        @test_throws ArgumentError read_spectra(time_series_path)
    end
end
