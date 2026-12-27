# GSOD-Hydro: A harmonized global archive of daily meteorological station observations for hydroclimatic research
**GSOD-Hydro** organizes daily observations from NOAA’s [Global Surface Summary of the Day (GSOD)](https://www.ncei.noaa.gov/data/global-summary-of-the-day/access/) by meteorological variable. Each file uses the same calendar and station identifiers, so observations can be paired across variables without joining thousands of station files.

**74 years** · **27,029 dates** · **25,854 unique station identifiers** · **13 variables** · **9 companion attributes**

**Data:** The processed GSOD-Hydro dataset will be available on Zenodo. This GitHub repository contains the download and processing code.
<!-- After publication, replace the line above with the following one, substituting the public DOI. -->
<!-- **Data and code** — The processed GSOD-Hydro dataset is available on [Zenodo](https://doi.org/INSERT_PUBLIC_DATASET_DOI). This GitHub repository contains the download and processing code. -->

[Choose files](#choose-files) · [Interpret attributes](#interpret-attributes) · [Read one station](#read-one-station) · [Process data in MATLAB](#process-data-in-matlab) · [Download original files with Python](#download-original-files-with-python)

## Choose files

For a single variable, use its time-series file and, where available, its companion attribute file. Add the shared location file for coordinates and coverage. For example, to study daily mean air temperature, use these three files.

| File | Contents |
|---|---|
| `Station_Wise_TimeSeries_Ta_1951_2024.mat` | Daily mean air temperature, `Ta`, in °C |
| `Station_Wise_Attributes_Ta_1951_2024.mat` | Number of observations contributing to each mean, `attrTa` |
| `Station_Wise_Location_1951_2024.mat` | Station identifiers, annual coordinates, elevation and coverage statistics |

For other variables, replace `Ta` in the filename with the **MATLAB field** below. For example, the precipitation attribute file is `Station_Wise_Attributes_Prcp_1951_2024.mat` and its matrix is `attrPrcp`. A full run produces **23 MAT files**. Six attributes are observation counts and three are flags.

### Variable reference

| Daily variable | NOAA field | MATLAB field | Stored unit | Attribute field | Meaning |
|---|---|---|---|---|---|
| Mean air temperature | `TEMP` | `Ta` | °C | `attrTa` | Count |
| Mean dew point temperature | `DEWP` | `Td` | °C | `attrTd` | Count |
| Mean sea-level pressure | `SLP` | `Pmsl` | hPa | `attrPmsl` | Count |
| Mean station pressure | `STP` | `Pmst` | hPa | `attrPmst` | Count |
| Mean visibility | `VISIB` | `Visib` | km | `attrVisib` | Count |
| Mean wind speed | `WDSP` | `Wdsp` | m/s | `attrWdsp` | Count |
| Maximum sustained wind speed | `MXSPD` | `Mxspd` | m/s | — | — |
| Maximum wind gust | `GUST` | `Gust` | m/s | — | — |
| Maximum air temperature | `MAX` | `Tmax` | °C | `attrTmax` | Source flag |
| Minimum air temperature | `MIN` | `Tmin` | °C | `attrTmin` | Source flag |
| Precipitation amount | `PRCP` | `Prcp` | mm | `attrPrcp` | Accumulation flag |
| Snow depth | `SNDP` | `Sndp` | mm | — | — |
| Weather occurrences | `FRSHTT` | `Frshtt` | Six-digit code | — | — |

### Matrix layout and units

Each MATLAB v7.3 time-series file contains a `single` matrix. **Rows are dates** (`dtTot`, including leap days) and **columns are station identifiers** (`uqSt`, stored as text to retain leading zeros). The full matrix has 27,029 rows and 25,854 columns. For example, `Ta(i,j)` and `Td(i,j)` refer to the same date and station in the full archive. Station coverage varies by year and variable. The station count is the union of identifiers over the full period. When combining separate runs, match `uqSt` and `dtTot` before pairing observations. Station columns may change when the period or input inventory changes. Missing days and source missing values, including `-9999` and variable-specific codes, are represented by `NaN`. The default workflow preserves gaps and applies no smoothing. The archive aligns records and standardizes units. Station relocations, changes in reporting schedules and breaks in long records still require consideration in trend analyses.

<details>
<summary>Unit conversions and weather indicators</summary>

The `field` structure in each time-series and attribute file records the source name, MATLAB field name, unit, missing code, offset, factor, attribute type and smoothing setting. The stored values **already include** the conversion `(source − offset) × factor`. Missing codes are removed first.

| Source measurement | Conversion applied |
|---|---|
| Air and dew point temperatures, including extrema | (°F − 32) × 5/9 |
| Sea-level and station pressures | 1 mb = 1 hPa |
| Visibility | miles × 1.609344 |
| Wind speeds and gusts | knots × 1852/3600 |
| Precipitation and snow depth | inches × 25.4 |

For a valid `Frshtt` value, use `sprintf('%06d',value)` to restore leading zeros. From left to right the digits indicate fog, rain or drizzle, snow or ice pellets, hail, thunder, and tornado or funnel cloud. A digit of 1 means reported and 0 means absent or unreported.

</details>

## Interpret attributes

Each `uint8` attribute matrix has the same dimensions as its time series. **255 means missing** in every attribute file. Convert to `double` before replacing 255 with `NaN`. A stored zero has a separate meaning.

- **Observation counts** — For `Ta`, `Td`, `Pmsl`, `Pmst`, `Visib` and `Wdsp`, the attribute gives the number of subdaily observations used in that variable’s mean. A count of zero is preserved. Counts alone cannot establish which hours were sampled. A stricter threshold can change the geographical coverage of an analysis.
- **Temperature extrema** — For `attrTmax` and `attrTmin`, 0 represents a blank flag accompanying an explicitly reported extreme. The value 42 (ASCII `*`) indicates an extreme derived from hourly or synoptic observations.
- **Precipitation** — `attrPrcp` records the source and accumulation period. Values 65–73 encode letters A–I. A blank flag with a valid amount is stored as 0. A source flag can be present even when `Prcp` is missing.

| Stored byte | NOAA flag | Interpretation |
|---|---|---|
| 65–68 | A–D | One, two, three or four 6-hour amounts, respectively |
| 69–70 | E–F | One or two 12-hour amounts, respectively |
| 71 | G | One 24-hour amount |
| 72 | H | Zero amount with at least one reported occurrence of precipitation. A trace is possible and the record is incomplete. |
| 73 | I | No precipitation amount or occurrence reported. Precipitation may still have occurred. |

For dry-spell analyses, avoid automatically classifying H or I as a dry day. See the [NOAA GSOD field documentation](https://www.ncei.noaa.gov/data/global-summary-of-the-day/doc/readme.pdf) for reporting conventions.

### Station metadata

The shared location file is written **at the end of processing**. The following indices refer to entries in `years`, `uqSt` and `spec`, respectively.

| Field | Description |
|---|---|
| `dtTot`, `uqSt`, `years` | Daily calendar, station IDs and selected calendar years |
| `spec` | Selected variables in output order, with units, conversions and attribute types |
| `stLonYear`, `stLatYear`, `stElevYear` | Year × station arrays from the first row of each nonempty station-year file. Coordinates are in decimal degrees and elevation is in metres. |
| `stLon`, `stLat`, `stElev` | One entry per station, taken from the last year with a valid longitude–latitude pair |
| `nRecords` | Year × station count of source rows, irrespective of individual variable availability |
| `nValid` | Station × variable count of nonmissing days over the selected period, in `spec` order |

Use `uqSt` to identify stations. Station names remain in the original CSV files.

## Read one station

Place the three temperature example files in `GSOD_Processed` under the current MATLAB folder, or change `folder` below. This example chooses the station with the most valid temperature days. A full temperature matrix occupies about 2.60 GiB in memory. Only one column of each daily matrix is read.

```matlab
folder = fullfile(pwd,'GSOD_Processed');
L = load(fullfile(folder,'Station_Wise_Location_1951_2024.mat'));
D = matfile(fullfile(folder,'Station_Wise_TimeSeries_Ta_1951_2024.mat'));
A = matfile(fullfile(folder,'Station_Wise_Attributes_Ta_1951_2024.mat'));
assert(D.isComplete && A.isComplete,'One or both matrices are incomplete.')

k = find(strcmp({L.spec.name},'Ta'),1);
assert(~isempty(k),'The location file must include Ta.')
[~,j] = max(L.nValid(:,k));
disp(L.uqSt(j))

Ta = D.Ta(:,j);
nObs = double(A.attrTa(:,j));
nObs(nObs == 255) = NaN;
series = timetable(L.dtTot,Ta,nObs,'VariableNames',{'Ta_degC','nObs'});
disp(head(series))
```

To select a known station instead, replace the line assigning `j` with `j = find(L.uqSt == "03562399999",1);` and check that `j` is nonempty. Keep the identifier in quotes.

## Process data in MATLAB

Use [processGSOD.m](processGSOD.m) to build the archive for one year, a range of years or a subset of variables. [runGSOD.m](runGSOD.m) provides an editable example. If you need the source files, start with the [Python downloader](#download-original-files-with-python).

### Setup and help

1. Open the folder containing both MATLAB files or add it to the MATLAB path. The code uses MATLAB string arrays, datetime values and v7.3 MAT files with partial access through `matfile`.
2. Use one folder per year, for example `GSOD_Data/1972/03562399999.csv`. Keep only original station CSV files in each year folder. The downloader’s JSON logs can remain there.
3. For a guided run, edit the paths and years in Section 1 of `runGSOD.m`, set `variables` and `doSmooth` in Section 2, and click **Run**.

For detailed help in the MATLAB Command Window, enter the following without running the processing script.

```matlab
help runGSOD
help processGSOD
```

### Function arguments

```matlab
info = processGSOD(basePathIn,startYear,endYear,basePathOut,variables,doSmooth);
```

| Input | Purpose |
|---|---|
| `basePathIn` | Parent of the yearly folders, for example `fullfile(pwd,'GSOD_Data')`. |
| `startYear`, `endYear` | Inclusive calendar years. Use the same year twice for a single year. |
| `basePathOut` | Destination for the MAT files. Created if needed. Files are written directly here. |
| `variables` | Optional. Omit or use `'ask'` for prompts. Use `'all'`, one name, a cell array or a string array. Both NOAA and MATLAB names are accepted, regardless of case. |
| `doSmooth` | Optional. Defaults to `false`. Use this default to reproduce the unsmoothed archive. |

### Examples

Set the paths once and choose a call below. Each example has a distinct destination to avoid overwriting files.

```matlab
inDir = fullfile(pwd,'GSOD_Data');
outDir = fullfile(pwd,'GSOD_Processed');
```

**One variable for one year**

```matlab
info = processGSOD(inDir,2024,2024,fullfile(outDir,'rain_2024'),'PRCP');
```

**Several variables for a range of years**

```matlab
vars = {'TEMP','DEWP','SLP','STP'};
info = processGSOD(inDir,2000,2024,fullfile(outDir,'four_fields'),vars);
```

**Interactive selection** — Press Enter or type `y` to include each variable. Type `n` to skip it.

```matlab
info = processGSOD(inDir,2020,2024,fullfile(outDir,'selected'));
```

**All 13 variables for the full period**

```matlab
info = processGSOD(inDir,1951,2024,outDir,'all',false);
```

The returned structure lists `info.variables`, `info.dataFiles`, `info.attributeFiles` and `info.locationFile`. An empty attribute path indicates that the variable has no companion file. For coverage summaries, inspect `info.stationCount`, `info.dayCount`, `info.fileCount` and `info.validStationDays`.

**Completion and recovery.** Wait for 100% progress and the location file. Incomplete matrices may contain unwritten zeros. Check `isComplete` in the time-series and attribute files before use. MATLAB protects existing outputs. After an interruption, use a fresh output directory or move the partial set aside. A missing input year triggers a warning and leaves that year missing. A successful run alone cannot establish that all NOAA station files were downloaded.

<details>
<summary>Check a full 1951–2024 run before sharing the files</summary>

This optional check compares the calendar, station IDs, completion flags, array sizes and data types across all 23 files. It reads the index fields and file headers without loading the global observation matrices. Set `folder` to the directory containing the completed files. This checks structure only. It does not verify the observations against NOAA.

```matlab
folder = fullfile(pwd,'GSOD_Processed');
L = load(fullfile(folder,'Station_Wise_Location_1951_2024.mat'));
expected = (datetime(1951,1,1):datetime(2024,12,31)).';
assert(isequal(L.dtTot,expected) && numel(L.uqSt) == 25854 && numel(unique(L.uqSt)) == 25854)
assert(isequal(size(L.nValid),[25854 13]) && numel(L.spec) == 13)
assert(isequal(size(L.nRecords),[74 25854]))
checked = 1;
for k = 1:numel(L.spec)
    key = L.spec(k).name;
    for kind = 1:2
        if kind == 1
            prefix = 'TimeSeries'; name = key; type = 'single';
        else
            if strcmp(L.spec(k).kind,'none'), continue; end
            prefix = 'Attributes'; name = ['attr' key]; type = 'uint8';
        end
        file = fullfile(folder,sprintf('Station_Wise_%s_%s_1951_2024.mat',prefix,key));
        S = load(file,'isComplete','dtTot','uqSt');
        assert(S.isComplete && isequal(S.dtTot,L.dtTot) && isequal(S.uqSt,L.uqSt), ...
               'Incomplete file or index mismatch in %s',file)
        W = whos('-file',file,name);
        assert(isscalar(W) && isequal(W.size,[27029 25854]) && strcmp(W.class,type), ...
               'Unexpected matrix in %s',file)
        checked = checked + 1;
    end
end
assert(checked == 23)
disp('All 23 files passed the structural checks.')
```

</details>

<details>
<summary>Optional smoothing for exploratory analysis</summary>

Passing `true` as the sixth argument adds a matrix such as `smoothTa`. Values outside each station’s 1st and 99th percentiles over the selected period are masked before a centred 15-day moving mean is computed with missing values omitted. This can bridge gaps and suppress extremes. The original matrix and attributes remain unchanged. The option requires `prctile` and skips `Frshtt`.

</details>

## Download original files with Python

[download_gsod.py](download_gsod.py) retrieves complete station CSVs directly from [NOAA NCEI](https://www.ncei.noaa.gov/data/global-summary-of-the-day/access/). It uses Python 3.9 or later and the standard library. No additional packages are required. The source files are saved unchanged. Variable selection and unit conversion take place in MATLAB.

### Interactive download

From the repository directory, run the following command in a terminal. Use `python3` if that is the name of your Python executable.

```bash
python download_gsod.py
```

| Prompt | Default on Enter | Example |
|---|---|---|
| Output directory | `./GSOD_Data` | `/data/GSOD_Data` |
| Start year | `1951` | `2020` |
| End year | `2024` | `2024` |

Both endpoints are included. The legacy downloader accepts 1929–2025, with partial coverage in 2025. Downloading the entire 1951–2024 source collection requires approximately 40 GB of storage, plus space for the processed files.

### Command-line examples

```bash
# Small test in a separate folder
python download_gsod.py --output ./GSOD_test --start-year 2024 --end-year 2024 --limit 2

# Download every available station for 2024
python download_gsod.py --output ./GSOD_Data --start-year 2024 --end-year 2024

# Download the full study period
python download_gsod.py --output ./GSOD_Data --start-year 1951 --end-year 2024 --workers 8
```

| Option | Behavior |
|---|---|
| `--output` | Parent folder for `YYYY/stationID.csv`. Created if needed. |
| `--start-year`, `--end-year` | First and last calendar years. Omitted inputs are requested interactively. |
| `--workers` | Concurrent downloads, 1–32. Default 8. |
| `--attempts` | Maximum attempts per request. Default 5. |
| `--timeout` | Network timeout in seconds. Default 90. |
| `--limit` | First N station files per year for testing. Omit for full coverage. |
| `--overwrite` | Refresh previously downloaded files. |
| `--help` | Display the full command reference. |

Rerun the same command to resume. Completed files matching the byte counts in each year’s `download_manifest.json` are skipped. Interrupted transfers restart. Use one downloader per destination and check `download_failures.json` before processing. A successful run records an empty list (`[]`). For a full archive, also check that the run was made without `--limit`.

## Citation and provenance

Please cite the Data Note, the version of the processed archive used and the original NOAA dataset.

- **Data Note** — *A harmonized global archive of daily meteorological station observations for hydroclimatic research*. Publication details pending.
- **Source** — NOAA National Centers for Environmental Information (1999). [Global Surface Summary of the Day – GSOD, version 1.0](https://www.ncei.noaa.gov/access/metadata/landing-page/bin/iso?id=gov.noaa.ncdc%3AC00516). Specify the years used and the date accessed.

GSOD-Hydro is an independent reorganization of NOAA observations. NOAA maintains the original GSOD files. See NOAA’s [source documentation](https://www.ncei.noaa.gov/data/global-summary-of-the-day/doc/readme.pdf) and [distribution information](https://registry.opendata.aws/noaa-gsod/) for the original product.
