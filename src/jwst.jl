abstract type JWSTProduct end

struct X1D <: JWSTProduct end
struct C1D <: JWSTProduct end

"""
    read_spectrum(path; T=Float64)

Read one extracted JWST spectrum from an `x1d` or `c1d` FITS product.
Use [`read_spectra`](@ref) when a product contains more than one spectrum.
"""
function read_spectrum(path::AbstractString; T::Type = Float64)
    spectra = read_spectra(path; T = T)
    length(spectra) == 1 && return only(spectra)

    throw(ArgumentError(
        "Expected one spectrum in $(basename(path)), but found $(length(spectra)). " *
        "Use read_spectra(path) for products containing multiple spectra.",
    ))
end

"""
    read_spectra(path; T=Float64)

Read all extracted JWST spectra from an `x1d` or `c1d` FITS product.
Wavelength and flux units are attached using Unitful without converting the
values stored in the FITS table. Columns with empty unit headers remain
unitless and produce a warning.
"""
function read_spectra(path::AbstractString; T::Type = Float64)
    info = inspect_product(path)
    info.telescope == "JWST" || throw(ArgumentError(
        "UVOIRSpectra currently only supports JWST products. Found telescope " *
        "$(repr(info.telescope)) in $(basename(path)).",
    ))
    info.product in (:x1d, :c1d) || throw(ArgumentError(
        "Unsupported JWST product $(repr(info.product)) in $(basename(path)). " *
        "Only x1d and c1d products are supported.",
    ))

    product_type = _product_reader(info.product)
    _with_fits(path) do fits
        primary_cards = fits[1].cards
        expected_extension = _extension_name(product_type)
        spectra = SpectrumBase.SingleSpectrum[]
        skipped = 0
        inconsistent_lengths = 0

        for (index, hdu) in pairs(fits)
            _card_string(hdu.cards, "EXTNAME") == expected_extension || continue
            parsed, dropped, inconsistent = _parse_hdu(
                product_type,
                hdu,
                primary_cards,
                index;
                T = T,
            )
            append!(spectra, parsed)
            skipped += dropped
            inconsistent_lengths += inconsistent
        end

        if skipped > 0
            noun = skipped == 1 ? "row" : "rows"
            @warn "Skipped $skipped spectral $noun with no valid wavelength samples in $(basename(path))."
        end
        if inconsistent_lengths > 0
            noun = inconsistent_lengths == 1 ? "spectrum" : "spectra"
            @warn "N_ALONGDISP disagreed with the number of finite WAVELENGTH samples for $inconsistent_lengths $noun in $(basename(path)). N_ALONGDISP was used as the vector length."
        end
        isempty(spectra) && throw(ArgumentError(
            "No usable spectra were found in $(basename(path)) after removing invalid wavelength samples.",
        ))

        spectra
    end
end

"""
    inspect_product(path)

Inspect the headers of a JWST FITS product without loading its science arrays.
The returned named tuple describes the product and its HDUs.
"""
function inspect_product(path::AbstractString)
    hdus = _read_hdu_summaries(path)
    isempty(hdus) && throw(ArgumentError("No FITS HDUs were found in $(basename(path))."))

    primary = hdus[1].cards
    product = _product_type(path, hdus, primary)
    spectrum_count = _spectrum_count(product, hdus)
    kind = if product in (:x1d, :c1d)
        spectrum_count == 1 ? :single_spectrum : :spectra_collection
    elseif product in (:cal, :s2d, :s3d)
        :spectral_image
    elseif product in (:i2d, :rate, :rateints)
        :image
    else
        :unknown
    end

    (;
        path = String(path),
        product = product,
        kind = kind,
        spectrum_count = spectrum_count,
        telescope = uppercase(_dict_string(primary, "TELESCOP")),
        instrument = _dict_string(primary, "INSTRUME"),
        detector = _dict_string(primary, "DETECTOR"),
        exposure_type = _dict_string(primary, "EXP_TYPE"),
        data_model = _dict_string(primary, "DATAMODL"),
        filter = _dict_string(primary, "FILTER"),
        pupil = _dict_string(primary, "PUPIL"),
        grating = _dict_string(primary, "GRATING"),
        target = _dict_string(primary, "TARGNAME"),
        hdus = hdus,
    )
end

_product_reader(product::Symbol) = _product_reader(Val(product))
_product_reader(::Val{:x1d}) = X1D
_product_reader(::Val{:c1d}) = C1D

_extension_name(::Type{X1D}) = "EXTRACT1D"
_extension_name(::Type{C1D}) = "COMBINE1D"

function _parse_hdu(::Type{X1D}, hdu, primary_cards, hdu_index; T::Type)
    _spectra_from_hdu(hdu, primary_cards, :x1d, hdu_index; T = T)
end

function _parse_hdu(::Type{C1D}, hdu, primary_cards, hdu_index; T::Type)
    _spectra_from_hdu(hdu, primary_cards, :c1d, hdu_index; T = T)
end

function _spectra_from_hdu(hdu, primary_cards, product, hdu_index; T::Type)
    rows = hdu.data
    isempty(rows) && return (SpectrumBase.SingleSpectrum[], 0, 0)

    first_row = first(rows)
    names = propertynames(first_row)
    _require_column(names, :WAVELENGTH, hdu)
    _require_column(names, :FLUX, hdu)
    units = _spectrum_units(hdu, hdu_index)

    if getproperty(first_row, :WAVELENGTH) isa Number
        columns = Dict{Symbol,Any}(
            name => [getproperty(row, name) for row in rows]
            for name in names if name ∉ (:WAVELENGTH, :FLUX)
        )
        spectrum, inconsistent = _build_spectrum(
            [getproperty(row, :WAVELENGTH) for row in rows],
            [getproperty(row, :FLUX) for row in rows],
            columns,
            hdu,
            primary_cards,
            product,
            hdu_index;
            T = T,
            units = units,
        )
        return isnothing(spectrum) ?
            (SpectrumBase.SingleSpectrum[], 1, inconsistent) :
            ([spectrum], 0, inconsistent)
    end

    spectra = SpectrumBase.SingleSpectrum[]
    skipped = 0
    inconsistent_lengths = 0
    for row in rows
        columns = Dict{Symbol,Any}(
            name => getproperty(row, name)
            for name in names if name ∉ (:WAVELENGTH, :FLUX)
        )
        spectrum, inconsistent = _build_spectrum(
            getproperty(row, :WAVELENGTH),
            getproperty(row, :FLUX),
            columns,
            hdu,
            primary_cards,
            product,
            hdu_index;
            T = T,
            units = units,
        )
        inconsistent_lengths += inconsistent
        if isnothing(spectrum)
            skipped += 1
        else
            push!(spectra, spectrum)
        end
    end

    spectra, skipped, inconsistent_lengths
end

function _build_spectrum(
    wavelength_values,
    flux_values,
    columns,
    hdu,
    primary_cards,
    product,
    hdu_index;
    T::Type,
    units,
)
    wavelength = T.(collect(wavelength_values))
    flux = T.(collect(flux_values))
    length(wavelength) == length(flux) || throw(ArgumentError(
        "WAVELENGTH and FLUX have different lengths in HDU $hdu_index: " *
        "$(length(wavelength)) != $(length(flux)).",
    ))

    sample_count = _n_alongdisp(columns)
    inconsistent_length = false
    if !isnothing(sample_count)
        0 <= sample_count <= length(wavelength) || throw(ArgumentError(
            "N_ALONGDISP must be between 0 and $(length(wavelength)) in HDU $hdu_index, " *
            "but found $sample_count.",
        ))
        inconsistent_length = sample_count != count(isfinite, wavelength)
        wavelength = wavelength[1:sample_count]
        flux = flux[1:sample_count]
        columns = Dict{Symbol,Any}(
            name => value isa AbstractVector && length(value) == length(wavelength_values) ?
                value[1:sample_count] : value
            for (name, value) in columns
        )
    end

    valid = isfinite.(wavelength)
    any(valid) || return nothing, inconsistent_length
    wavelength = wavelength[valid]
    flux = flux[valid]
    (issorted(wavelength) || issorted(wavelength; rev = true)) || throw(ArgumentError(
        "WAVELENGTH must be sorted after invalid samples are removed in HDU $hdu_index.",
    ))

    masked_columns = Dict{Symbol,Any}()
    for (name, value) in columns
        masked = value isa AbstractVector && length(value) == length(valid) ? value[valid] : value
        masked_columns[name] = _copy_column(masked)
    end

    wavelength_units, flux_units, wavelength_unit, flux_unit = units
    !isnothing(wavelength_unit) && (wavelength = wavelength .* wavelength_unit)
    !isnothing(flux_unit) && (flux = flux .* flux_unit)

    column_units = Dict{Symbol,String}()
    processed_columns = Dict{Symbol,Any}()
    for (name, value) in masked_columns
        raw_unit = _column_unit(hdu.cards, name)
        !isempty(raw_unit) && (column_units[name] = raw_unit)
        processed_columns[name] = _attach_optional_unit(value, raw_unit)
    end

    source_id = _identity_value(masked_columns, (:SOURCE_ID,))
    isnothing(source_id) && (source_id = _optional_int(get(hdu.cards, "SOURCEID", nothing)))
    isnothing(source_id) && (source_id = _optional_int(get(hdu.cards, "SOURCE_ID", nothing)))
    spectral_order = _identity_value(masked_columns, (:SPORDER, :SPECTRAL_ORDER))
    isnothing(spectral_order) && (spectral_order = _optional_int(get(hdu.cards, "SPORDER", nothing)))
    slit = _identity_value(masked_columns, (:SLTNAME, :SLIT_NAME))
    isnothing(slit) && (slit = _optional_string(get(hdu.cards, "SLTNAME", nothing)))

    metadata = Dict{Symbol,Any}(
        :product => product,
        :wavelength_units => wavelength_units,
        :flux_units => flux_units,
        :column_units => column_units,
        :telescope => _card_string(primary_cards, "TELESCOP"),
        :instrument => _card_string(primary_cards, "INSTRUME"),
        :detector => _card_string(primary_cards, "DETECTOR"),
        :exposure_type => _card_string(primary_cards, "EXP_TYPE"),
        :data_model => _card_string(primary_cards, "DATAMODL"),
        :filter => _card_string(primary_cards, "FILTER"),
        :pupil => _card_string(primary_cards, "PUPIL"),
        :grating => _card_string(primary_cards, "GRATING"),
        :target => _card_string(primary_cards, "TARGNAME"),
        :source_id => something(_normalise_identifier(source_id), missing),
        :spectral_order => _normalise_identifier(spectral_order),
        :slit => slit,
        :extension => _card_string(hdu.cards, "EXTNAME"),
        :extension_version => something(
            _optional_int(get(hdu.cards, "EXTVER", nothing)),
            hdu_index,
        ),
        :columns => processed_columns,
        :cards => hdu.cards,
        :primary_cards => primary_cards,
    )

    _add_column_aliases!(metadata, processed_columns)
    SpectrumBase.Spectrum(wavelength, flux, metadata), inconsistent_length
end

function _n_alongdisp(columns)
    value = get(columns, :N_ALONGDISP, nothing)
    value isa AbstractVector && return nothing
    _optional_int(value)
end

function _add_column_aliases!(metadata, columns)
    error_name = haskey(columns, :FLUX_ERROR) ? :FLUX_ERROR :
        haskey(columns, :ERROR) ? :ERROR : nothing
    !isnothing(error_name) && (metadata[:errors] = columns[error_name])

    if haskey(columns, :DQ)
        metadata[:quality] = Int.(round.(_plain_values(columns[:DQ])))
    end

    aliases = (
        :BACKGROUND => :background,
        :BKGD_ERROR => :background_error,
        :FLUX_VAR_POISSON => :flux_var_poisson,
        :FLUX_VAR_RNOISE => :flux_var_rnoise,
        :FLUX_VAR_FLAT => :flux_var_flat,
        :WEIGHT => :weight,
        :N_INPUT => :n_input,
        :NPIXELS => :npixels,
    )
    for (column, alias) in aliases
        haskey(columns, column) && (metadata[alias] = columns[column])
    end
    metadata
end

_plain_values(value) = Unitful.ustrip.(value)

function _copy_column(value)
    value isa AbstractArray ? collect(value) : value
end

function _attach_optional_unit(value, raw_unit)
    isempty(raw_unit) && return value
    parsed = _try_parse_unit(raw_unit)
    isnothing(parsed) && return value
    value isa Number || value isa AbstractArray || return value
    value .* parsed
end

function _parse_required_unit(raw_unit, column, hdu_index)
    if isempty(raw_unit)
        @warn "Required column $column has no FITS unit in HDU $hdu_index; values will remain unitless."
        return nothing
    end
    parsed = _try_parse_unit(raw_unit)
    isnothing(parsed) && throw(ArgumentError(
        "Could not parse FITS unit $(repr(raw_unit)) for required column $column.",
    ))
    parsed
end

function _spectrum_units(hdu, hdu_index)
    wavelength_units = _column_unit(hdu.cards, :WAVELENGTH)
    flux_units = _column_unit(hdu.cards, :FLUX)
    wavelength_unit = _parse_required_unit(wavelength_units, :WAVELENGTH, hdu_index)
    flux_unit = _parse_required_unit(flux_units, :FLUX, hdu_index)
    wavelength_units, flux_units, wavelength_unit, flux_unit
end

function _try_parse_unit(raw_unit)
    normalised = replace(strip(String(raw_unit)), "um" => "μm", " " => "")
    isempty(normalised) && return nothing
    try
        Unitful.uparse(normalised; unit_context = [Unitful, UnitfulAstro])
    catch
        nothing
    end
end

function _column_unit(cards, column)
    count = _card_int(cards, "TFIELDS", 0)
    for index in 1:count
        name = strip(String(get(cards, "TTYPE$index", "")))
        name == String(column) && return strip(String(get(cards, "TUNIT$index", "")))
    end
    ""
end

function _identity_value(columns, names)
    for name in names
        haskey(columns, name) || continue
        value = columns[name]
        if value isa AbstractVector
            isempty(value) && continue
            all(==(first(value)), value) || continue
            return first(value)
        end
        return value
    end
    nothing
end

function _normalise_identifier(value)
    isnothing(value) && return nothing
    value isa Integer && return Int(value)
    value isa Real && isfinite(value) && isinteger(value) && return Int(value)
    value
end

function _optional_int(value)
    isnothing(value) && return nothing
    value isa Integer && return Int(value)
    value isa Real && isfinite(value) && return Int(round(value))
    parsed = tryparse(Int, strip(String(value)))
    isnothing(parsed) ? nothing : parsed
end

function _optional_string(value)
    isnothing(value) && return nothing
    result = strip(String(value))
    isempty(result) ? nothing : result
end

function _require_column(names, column, hdu)
    column in names && return nothing
    extension = _card_string(hdu.cards, "EXTNAME")
    throw(ArgumentError("$extension table is missing required column $column."))
end

function _with_fits(f, path::AbstractString)
    if endswith(lowercase(String(path)), ".gz")
        return mktemp() do temp_path, output
            open(path, "r") do input
                stream = CodecZlib.GzipDecompressorStream(input)
                try
                    while !eof(stream)
                        write(output, read(stream, 64 * 1024))
                    end
                finally
                    close(stream)
                end
            end
            close(output)
            f(FITSFiles.fits(temp_path; record = true))
        end
    end
    f(FITSFiles.fits(path; record = true))
end

function _read_hdu_summaries(path::AbstractString)
    _with_input(path) do io
        summaries = NamedTuple[]
        while !eof(io)
            header = try
                read(io, FITSFiles.Card)
            catch error
                error isa EOFError && break
                rethrow()
            end
            cards = header[1]
            isempty(cards) && break
            values = Dict{String,Any}(String(card.key) => card.value for card in cards)
            index = length(summaries) + 1
            naxis = _dict_int(values, "NAXIS", 0)
            dimensions = [_dict_int(values, "NAXIS$axis", 0) for axis in 1:naxis]
            extension = _dict_string(values, "EXTNAME")
            push!(summaries, (;
                index = index,
                extname = isempty(extension) && index == 1 ? "PRIMARY" : extension,
                xtension = isempty(_dict_string(values, "XTENSION")) && index == 1 ?
                    "PRIMARY" : _dict_string(values, "XTENSION"),
                dimensions = dimensions,
                rows = _dict_int(values, "NAXIS2", 0),
                columns = _table_values(values, "TTYPE"),
                forms = _table_values(values, "TFORM"),
                units = _table_values(values, "TUNIT"),
                cards = values,
            ))

            _discard(io, _padded_size(_data_size(values)))
        end
        summaries
    end
end

function _with_input(f, path::AbstractString)
    open(path, "r") do input
        if endswith(lowercase(String(path)), ".gz")
            stream = CodecZlib.GzipDecompressorStream(input)
            try
                f(stream)
            finally
                close(stream)
            end
        else
            f(input)
        end
    end
end

function _discard(io, bytes)
    remaining = bytes
    buffer = Vector{UInt8}(undef, min(max(bytes, 1), 64 * 1024))
    while remaining > 0
        count = readbytes!(io, buffer, min(length(buffer), remaining))
        count == 0 && throw(EOFError())
        remaining -= count
    end
    nothing
end

function _data_size(cards)
    naxis = _dict_int(cards, "NAXIS", 0)
    naxis == 0 && return 0
    dimensions = [_dict_int(cards, "NAXIS$axis", 0) for axis in 1:naxis]
    bitpix = abs(_dict_int(cards, "BITPIX", 0))
    pcount = _dict_int(cards, "PCOUNT", 0)
    gcount = _dict_int(cards, "GCOUNT", 1)
    (bitpix ÷ 8) * gcount * (prod(dimensions) + pcount)
end

_padded_size(bytes) = bytes == 0 ? 0 : cld(bytes, 2880) * 2880

function _table_values(cards, prefix)
    count = _dict_int(cards, "TFIELDS", 0)
    [strip(String(get(cards, "$prefix$index", ""))) for index in 1:count]
end

function _product_type(path, hdus, primary)
    data_model = lowercase(_dict_string(primary, "DATAMODL"))
    name = lowercase(basename(String(path)))
    if occursin("x1dints", data_model) || occursin("_x1dints", name)
        return :x1dints
    end

    extensions = Set(uppercase(hdu.extname) for hdu in hdus)
    "COMBINE1D" in extensions && return :c1d
    "EXTRACT1D" in extensions && return :x1d

    for product in (:x1dints, :s3d, :s2d, :cal, :i2d, :rateints, :rate)
        occursin(String(product), data_model) && return product
        occursin("_$(product)", name) && return product
    end
    :unknown
end

function _spectrum_count(product, hdus)
    extension = product == :x1d ? "EXTRACT1D" : product == :c1d ? "COMBINE1D" : nothing
    isnothing(extension) && return 0
    matching = filter(hdu -> uppercase(hdu.extname) == extension, hdus)
    isempty(matching) && return 0

    sum(matching) do hdu
        wavelength_index = findfirst(==("WAVELENGTH"), hdu.columns)
        isnothing(wavelength_index) && return 0
        form = hdu.forms[wavelength_index]
        repeat = _form_repeat(form)
        repeat > 1 ? hdu.rows : 1
    end
end

function _form_repeat(form)
    matched = match(r"^(\d+)", strip(form))
    isnothing(matched) ? 1 : parse(Int, only(matched.captures))
end

_card_string(cards, key) = strip(String(get(cards, key, "")))

function _card_int(cards, key, default)
    value = get(cards, key, default)
    value isa Integer && return Int(value)
    value isa Real && return Int(round(value))
    something(tryparse(Int, strip(String(value))), default)
end

_dict_string(cards, key) = strip(String(get(cards, key, "")))

function _dict_int(cards, key, default)
    value = get(cards, key, default)
    value isa Integer && return Int(value)
    value isa Real && return Int(round(value))
    something(tryparse(Int, strip(String(value))), default)
end
