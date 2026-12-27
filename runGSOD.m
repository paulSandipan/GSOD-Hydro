% runGSOD  Select and process daily GSOD station observations with processGSOD.
%
% Syntax
%   info = processGSOD(basePathIn,startYear,endYear,basePathOut)
%   info = processGSOD(basePathIn,startYear,endYear,basePathOut,variables)
%   info = processGSOD(basePathIn,startYear,endYear,basePathOut,variables,doSmooth)
%
% Description
%   processGSOD reads station CSV files from yearly folders and aligns the
%   observations by calendar day and station ID. It writes one MAT file per
%   selected variable, a separate file for each available attribute, and a
%   shared location file. All output files go directly into basePathOut.
%
%   To run this script, put processGSOD.m on the MATLAB path, edit the paths
%   and years in Section 1, and set variables in Section 2. Click Run once.
%   Type help runGSOD to display this reference without processing data.
%
% Examples
%   All 13 variables, without prompts
%       info = processGSOD(basePathIn,1951,2024,basePathOut,'all');
%
%   Mean temperature, dew point, sea-level pressure and station pressure
%       vars = {'TEMP','DEWP','SLP','STP'};
%       info = processGSOD(basePathIn,1951,2024,basePathOut,vars);
%
%   One variable, daily precipitation
%       info = processGSOD(basePathIn,1951,2024,basePathOut,'PRCP');
%
%   Interactive selection, with Enter accepting each variable
%       info = processGSOD(basePathIn,1951,2024,basePathOut);
%
%   Daily mean temperature with an additional smoothed series
%       info = processGSOD(basePathIn,1951,2024,basePathOut,'TEMP',true);
%
% Input Arguments
%   basePathIn   Parent folder containing YYYY/stationID.csv files.
%   startYear    First calendar year, inclusive.
%   endYear      Last calendar year, inclusive. Use equal years for one year.
%   basePathOut  Output folder. The function creates it if needed. Existing
%                output files are protected. Use a fresh folder when repeating
%                the same years, even if the selected variables change.
%   variables    'ask' (default), 'all', one field name, a cell array of
%                names, or a string array. GSOD names and MATLAB names below
%                are accepted regardless of case. Enter y, n or press Enter
%                for yes at each interactive prompt.
%   doSmooth     false (default) or true. If true, each station's values
%                outside the 1st to 99th percentiles are masked before a
%                centered 15-day moving mean that ignores NaNs. Requires
%                prctile. The additional series (e.g. smoothTa) can bridge
%                gaps. Original observations stay intact. FRSHTT is skipped.
%
% Variable Reference
%   GSOD     MATLAB   Unit    Attribute    Description
%   TEMP     Ta       degC    attrTa       Mean air temperature
%   DEWP     Td       degC    attrTd       Mean dew point temperature
%   SLP      Pmsl     hPa     attrPmsl     Mean sea-level pressure
%   STP      Pmst     hPa     attrPmst     Mean station pressure
%   VISIB    Visib    km      attrVisib    Mean visibility
%   WDSP     Wdsp     m/s     attrWdsp     Mean wind speed
%   MXSPD    Mxspd    m/s     none         Maximum sustained wind speed
%   GUST     Gust     m/s     none         Maximum wind gust
%   MAX      Tmax     degC    attrTmax     Maximum air temperature
%   MIN      Tmin     degC    attrTmin     Minimum air temperature
%   PRCP     Prcp     mm      attrPrcp     Daily precipitation
%   SNDP     Sndp     mm      none         Snow depth
%   FRSHTT   Frshtt   code    none         Six weather indicators
%
% Output Arguments
%   info is a structure with the following fields.
%   variables         Selected GSOD codes in reference order.
%   dataFiles         MAT file paths in the same order as info.variables.
%   attributeFiles    Matching paths, empty for fields without attributes.
%   locationFile      Path to the shared station and calendar metadata.
%   stationCount      Number of unique station IDs across the selected years.
%   dayCount          Number of calendar days, including leap days.
%   fileCount         Number of input CSV files found.
%   validStationDays  Total valid station-days for each selected variable.
%
% Notes
%   Each daily matrix has one row per date (dtTot) and one column per
%   station (uqSt). IDs are strings to retain leading zeros. Measurements
%   are single precision. Missing days and invalid codes are stored as NaN.
%   Attribute matrices are uint8. The first six fields above have observation
%   counts. MAX, MIN and PRCP use flag codes. For all attributes, 255 means
%   missing. A count of zero is retained. For flags, 0 denotes a reported
%   blank, 42 means '*', and 65 through 73 represent 'A' through 'I'.
%   Display a valid FRSHTT value with sprintf('%06d',value).
%
%   Wait for 100% before using outputs. Incomplete matrices can contain
%   unwritten zeros. Check isComplete in each data or attribute file after
%   an interruption and move incomplete files aside before restarting.
%
% See also processGSOD, matfile, load.

%% 1. Set the input folder, period and output folder
basePathIn  = fullfile(pwd,'GSOD_Data');
basePathOut = fullfile(pwd,'GSOD_Processed');
startYear = 1951;
endYear   = 2024;

%% 2. Choose the variables and optional smoothing
% Replace the active variables assignment with ONE of the examples below.
% variables = 'all';                            % All 13 fields
% variables = {'TEMP','DEWP','SLP','STP'};      % Four selected fields
% variables = {'MAX','MIN'};                   % Daily temperature extremes
% variables = 'TEMP';                          % Mean air temperature only
% variables = 'PRCP';                          % Precipitation only
variables = 'ask';                             % Prompt for each field

doSmooth = false;                              % Set true for extra smoothed data

%% 3. Run the selected configuration once
info = processGSOD(basePathIn,startYear,endYear,basePathOut,variables,doSmooth);

%% 4. Review the output paths and coverage
fprintf('\nProcessed %d stations over %d calendar days.\n',info.stationCount,info.dayCount);
fprintf('Station metadata: %s\n',info.locationFile);
for k = 1:numel(info.variables)
    fprintf('%-6s  %d valid station-days\n',info.variables{k},info.validStationDays(k));
    fprintf('        Data: %s\n',info.dataFiles{k});
    if ~isempty(info.attributeFiles{k})
        fprintf('        Attributes: %s\n',info.attributeFiles{k});
    end
end

%% 5. Optional example: read one station without loading the global matrix
% After processing TEMP, uncomment the following lines and run this section.
% k = find(strcmp(info.variables,'TEMP'),1);
% assert(~isempty(k),'Include TEMP in the variable selection first.');
% L = load(info.locationFile,'dtTot','uqSt','stLat','stLon','stElev','nValid');
% [~,station] = max(L.nValid(:,k));       % Station with most valid TEMP days
% D = matfile(info.dataFiles{k});
% A = matfile(info.attributeFiles{k});
% assert(D.isComplete && A.isComplete,'The files are incomplete.');
% Ta = D.Ta(:,station);                   % Daily temperature in deg C
% count = double(A.attrTa(:,station));    % Convert before assigning NaN
% count(count == 255) = NaN;
% series = timetable(L.dtTot,Ta,count,'VariableNames',{'Ta_degC','NumObs'});
% disp(L.uqSt(station))
% disp(head(series))
