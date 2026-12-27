# GSOD-Hydro: A harmonized global archive of daily meteorological station observations for hydroclimatic research
**GSOD-Hydro** organizes daily observations from NOAA’s [Global Surface Summary of the Day (GSOD)](https://www.ncei.noaa.gov/data/global-summary-of-the-day/access/) by meteorological variable. Each file uses the same calendar and station identifiers, so observations can be paired across variables without joining thousands of station files.

**Data:** The processed GSOD-Hydro dataset will be available on Zenodo [74 years · 27,029 dates · 25,854 unique station identifiers · 13 variables · 9 companion attributes]. This GitHub repository contains the download and processing code.
<!-- After publication, replace the line above with the following one, substituting the public DOI. -->
<!-- **Data and code** — The processed GSOD-Hydro dataset is available on [Zenodo](https://doi.org/INSERT_PUBLIC_DATASET_DOI). This GitHub repository contains the download and processing code. -->

[Process data in MATLAB](#process-data-in-matlab) · [Download original files with Python](#download-original-files-with-python)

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
