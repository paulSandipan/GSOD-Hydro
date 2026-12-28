function info = processGSOD(basePathIn,startYear,endYear,basePathOut,variables,doSmooth)
%PROCESSGSOD Convert NOAA GSOD station CSV files to daily, station-wise MAT files.
%   processGSOD(inDir,1951,2024,outDir)              % prompt for each field
%   processGSOD(inDir,1951,2024,outDir,'all')        % no prompts
%   info = processGSOD(inDir,1951,2024,outDir,{'TEMP','DEWP','SLP','STP'});
%   processGSOD(inDir,1951,2024,outDir,{'TEMP','DEWP'},true)
%
% Input layout: inDir/YYYY/stationID.csv, one station per file. IDs come
% from the filenames and retain leading zeros and letters. Years are inclusive.
% Files are written directly to basePathOut. Existing outputs are protected.
% Wait for 100% before use. Interrupted runs can leave partial files with
% isComplete=false. Move those files aside before restarting.
% All matrices use rows = dtTot, columns = uqSt. For example:
%   S = matfile(info.dataFiles{1}); A = matfile(info.attributeFiles{1});
%   oneStation = S.Ta(:,1);  counts = A.attrTa(:,1); % TEMP selected first
%   L = load(info.locationFile);  % stLon, stLat, stElev and annual locations
% Empty attribute paths indicate fields without a NOAA attribute column.
% L.nRecords(year,station) counts CSV rows. L.nValid(station,variable)
% counts valid days. Use L.spec for the output order, units and conversions.
% For STP, zero counts mask pressure and 0xx.x with positive count gains 1000 hPa.
% Counts are uint8 (255 = missing, 0 is retained). Flags use ASCII bytes:
% 0 = reported blank, 42 = '*', 65:73 = A:I, 255 = missing. FRSHTT is a
% six-digit decimal indicator code; use sprintf('%06d',value) for valid rows.
% Temperatures are in deg C, pressure hPa, visibility km, wind m/s, and
% precipitation and snow depth mm. All observations are single, gaps are NaN.
% Optional doSmooth=true adds smooth<Field> to each continuous data file.
% Uses a whole-period 1st/99th percentile filter per station then a centered
% 15-day moving mean. The smoothed series can bridge gaps. Raw data and
% attributes are never filtered. Smoothing needs prctile. FRSHTT is skipped.
% Source: https://www.ncei.noaa.gov/data/global-summary-of-the-day/doc/readme.pdf

if nargin < 5 || isempty(variables), variables = 'ask'; end
if nargin < 6, doSmooth = false; end
validateattributes(startYear,{'numeric'},{'scalar','integer','>=',1000,'<=',9999});
validateattributes(endYear,{'numeric'},{'scalar','integer','>=',startYear,'<=',9999});
validateattributes(doSmooth,{'numeric','logical'},{'scalar','binary'});
basePathIn = char(basePathIn);
basePathOut = char(basePathOut);
if ~isfolder(basePathIn), error('Input folder not found: %s',basePathIn); end
if doSmooth && isempty(which('prctile'))
    error('Smoothing needs prctile. Run with doSmooth=false to save raw data only.');
end
spec = selectFields(variables);
years = double(startYear):double(endYear);
[ids,present] = inventory(basePathIn,years);
uqSt = string(ids(:));
dtTot = (datetime(years(1),1,1):datetime(years(end),12,31)).';
nD = numel(dtTot); nS = numel(ids); nV = numel(spec); nY = numel(years);
% A lookup handles irregular dates, out-of-order records and leap years.
dayMap = zeros(1231,nY);
dayMap(sub2ind(size(dayMap),100*month(dtTot)+day(dtTot),year(dtTot)-years(1)+1)) = 1:nD;

if ~isfolder(basePathOut)
    [ok,msg] = mkdir(basePathOut);
    if ~ok, error('%s',msg); end
end
suffix = sprintf('_%04d_%04d.mat',years(1),years(end));
dataNames = cell(nV,1); attrNames = repmat({''},nV,1);
hasAttr = ~strcmp({spec.kind},'none');
for v = 1:nV
    dataNames{v} = ['Station_Wise_TimeSeries_' spec(v).name suffix];
    if hasAttr(v), attrNames{v} = ['Station_Wise_Attributes_' spec(v).name suffix]; end
end
locName = ['Station_Wise_Location' suffix];
outputs = [dataNames; attrNames(hasAttr(:)); {locName}];
for k = 1:numel(outputs)
    target = fullfile(basePathOut,outputs{k});
    if isfile(target), error('File exists: %s. Choose a fresh output folder.',target); end
end
% Until every station has been written, preallocated cells can contain zeros.
isComplete = false;
data = cell(nV,1); attrs = cell(nV,1);
info.dataFiles = cell(nV,1); info.attributeFiles = repmat({''},nV,1);
for v = 1:nV
    field = spec(v);
    field.smoothing = logical(doSmooth && ~strcmp(field.source,'FRSHTT'));
    p = fullfile(basePathOut,dataNames{v});
    save(p,'dtTot','uqSt','field','isComplete','-v7.3');
    f = matfile(p,'Writable',true);
    f.(field.name)(nD,nS) = single(NaN);
    if field.smoothing, f.(['smooth' field.name])(nD,nS) = single(NaN); end
    data{v} = f;
    info.dataFiles{v} = fullfile(basePathOut,dataNames{v});
    if hasAttr(v)
        p = fullfile(basePathOut,attrNames{v});
        attrMissing = uint8(255);
        save(p,'dtTot','uqSt','field','attrMissing','isComplete','-v7.3');
        f = matfile(p,'Writable',true);
        f.(['attr' field.name])(nD,nS) = attrMissing;
        attrs{v} = f;
        info.attributeFiles{v} = fullfile(basePathOut,attrNames{v});
    end
end

% Bound the working buffers independently of the number of stations.
blockSize = min(128,max(1,floor(192*1024^2/(nD*(4*nV+nnz(hasAttr))))));
locations = NaN(nY,nS,3,'single');
nRecords = zeros(nY,nS,'uint16');
nValid = zeros(nS,nV,'uint32');
fprintf('%d stations, %d CSV files, %d days, %d variables.\n',nS,nnz(present),nD,nV);
fprintf('✅ Progress :  0%%\n');
timer = tic;
for first = 1:blockSize:nS
    cols = first:min(first+blockSize-1,nS);
    nb = numel(cols);
    x = NaN(nD,nb,nV,'single');
    a = repmat(uint8(255),nD,nb,nnz(hasAttr));
    for b = 1:nb
        i = cols(b);
        for y = find(present(:,i)).'
            csvPath = fullfile(basePathIn,num2str(years(y)),[ids{i} '.csv']);
            try
                [rows,values,flags,loc] = readStation(csvPath,ids{i},years(y),dayMap(:,y),spec);
            catch cause
                error('processGSOD:BadCSV','%s\n%s',csvPath,cause.message);
            end
            if isempty(rows), continue; end
            x(rows,b,:) = reshape(values,numel(rows),1,nV);
            if any(hasAttr), a(rows,b,:) = reshape(flags,numel(rows),1,nnz(hasAttr)); end
            locations(y,i,:) = reshape(loc,1,1,3);
            nRecords(y,i) = uint16(numel(rows));
        end
        if i < nS, progressPromt(i,nS); end
    end
    attrIndex = 0;
    for v = 1:nV
        name = spec(v).name;
        f = data{v};
        f.(name)(1:nD,cols) = x(:,:,v);
        nValid(cols,v) = uint32(sum(~isnan(x(:,:,v)),1).');
        if doSmooth && ~strcmp(spec(v).source,'FRSHTT')
            smoothed = processVariables(x(:,:,v));
            f.(['smooth' name])(1:nD,cols) = smoothed;
        end
        if hasAttr(v)
            attrIndex = attrIndex+1;
            f = attrs{v};
            f.(['attr' name])(1:nD,cols) = a(:,:,attrIndex);
        end
    end
    clear x a smoothed
end
% Mark the directly written matrices complete only after all batches succeed.
for v = 1:nV
    data{v}.isComplete = true;
    if hasAttr(v), attrs{v}.isComplete = true; end
end
clear data attrs f
% Annual coordinates use the first reported row per station-year. For the
% legacy vectors, take the last year with a valid latitude/longitude pair.
stLonYear = locations(:,:,1); stLatYear = locations(:,:,2); stElevYear = locations(:,:,3);
stLon = NaN(nS,1,'single'); stLat = stLon; stElev = stLon;
for y = 1:nY
    good = isfinite(stLonYear(y,:)) & isfinite(stLatYear(y,:));
    stLon(good) = stLonYear(y,good); stLat(good) = stLatYear(y,good);
    stElev(good) = stElevYear(y,good);
end
save(fullfile(basePathOut,locName),'dtTot','uqSt','years','spec','stLon','stLat','stElev',...
    'stLonYear','stLatYear','stElevYear','nRecords','nValid','-v7.3');
info.locationFile = fullfile(basePathOut,locName);
info.variables = {spec.source};
info.stationCount = nS; info.dayCount = nD; info.fileCount = nnz(present);
info.validStationDays = sum(double(nValid),1);
progressPromt(nS,nS);
fprintf('Completed in %.2f min. Output: %s\n',toc(timer)/60,basePathOut);
end

function spec = selectFields(request)
% Source, output, unit, raw NOAA sentinel, subtract, multiply, attribute type
defs = {
    'TEMP',   'Ta',     'degC', 9999.9, 32, 5/9,     'count'
    'DEWP',   'Td',     'degC', 9999.9, 32, 5/9,     'count'
    'SLP',    'Pmsl',   'hPa',  9999.9, 0,  1,       'count'
    'STP',    'Pmst',   'hPa',  9999.9, 0,  1,       'count'
    'VISIB',  'Visib',  'km',    999.9, 0,  1.609344,'count'
    'WDSP',   'Wdsp',   'm/s',   999.9, 0,  1852/3600,'count'
    'MXSPD',  'Mxspd',  'm/s',   999.9, 0,  1852/3600,'none'
    'GUST',   'Gust',   'm/s',   999.9, 0,  1852/3600,'none'
    'MAX',    'Tmax',   'degC', 9999.9, 32, 5/9,     'flag'
    'MIN',    'Tmin',   'degC', 9999.9, 32, 5/9,     'flag'
    'PRCP',   'Prcp',   'mm',    99.99, 0,  25.4,    'flag'
    'SNDP',   'Sndp',   'mm',    999.9, 0,  25.4,    'none'
    'FRSHTT', 'Frshtt', 'code',    Inf, 0,  1,       'none'
};
spec = cell2struct(defs,{'source','name','unit','sentinel','offset','factor','kind'},2);
if ischar(request) || isstring(request), request = cellstr(request); end
if ~iscellstr(request), error('Use ''all'', ''ask'', or a list of GSOD field names.'); end
keep = false(numel(spec),1);
if isscalar(request) && strcmpi(request{1},'all')
    keep(:) = true;
elseif isscalar(request) && strcmpi(request{1},'ask')
    for j = 1:numel(spec)
        while true
            reply = strtrim(input(sprintf('Process %-6s (%s, %s)? [Y/n] ',...
                spec(j).source,spec(j).name,spec(j).unit),'s'));
            if isempty(reply) || any(strcmpi(reply,{'y','yes'})), keep(j) = true; break; end
            if any(strcmpi(reply,{'n','no'})), break; end
            fprintf('Enter y, n, or press Enter for yes.\n');
        end
    end
else
    for j = 1:numel(request)
        key = strtrim(request{j});
        hit = strcmpi(key,{spec.source}) | strcmpi(key,{spec.name});
        if ~any(hit), error('Unknown GSOD field: %s',key); end
        keep(hit) = true;
    end
end
if ~any(keep), error('No variables selected. No files were written.'); end
spec = spec(keep);
end

function [ids,present] = inventory(base,years)
annual = cell(numel(years),1);
for y = 1:numel(years)
    folder = fullfile(base,num2str(years(y)));
    files = dir(fullfile(folder,'*.csv'));
    files = files(~[files.isdir]);
    if isempty(files)
        warning('processGSOD:EmptyYear','No CSV files in %s. Leaving this year missing.',folder);
        annual{y} = cell(0,1);
    else
        annual{y} = regexprep({files.name}.','\.csv$','');
    end
end
ids = unique(vertcat(annual{:}));
if isempty(ids), error('No annual station CSV files found under %s.',base); end
present = false(numel(years),numel(ids));
for y = 1:numel(years)
    [~,ix] = ismember(annual{y},ids);
    present(y,ix) = true;
end
end

function [rows,x,a,loc] = readStation(path,id,yr,map,spec)
% %q reads both quoted and unquoted fields, including names with commas.
fid = fopen(path,'rt');
if fid < 0, error('Cannot open file.'); end
closer = onCleanup(@() fclose(fid)); 
header = fgetl(fid);
if ~ischar(header), error('CSV file has no header.'); end
header = regexprep(header,'^[^A-Za-z"]*','');
names = strtrim(strsplit(strrep(header,'"',''),',','CollapseDelimiters',false));
names{1} = regexprep(names{1},'^[^A-Za-z]*','');
withAttr = ~strcmp({spec.kind},'none');
attrKeys = cell(1,0);
if any(withAttr), attrKeys = strcat({spec(withAttr).source},'_ATTRIBUTES'); end
keys = [{'STATION','DATE','LONGITUDE','LATITUDE','ELEVATION'},{spec.source},attrKeys];
[ok,idx] = ismember(keys,names);
if ~all(ok), error('Missing CSV column: %s',keys{find(~ok,1)}); end
raw = textscan(fid,repmat('%q',1,numel(names)),'Delimiter',',',...
    'MultipleDelimsAsOne',false,'ReturnOnError',false);
n = numel(raw{idx(2)});
if any(cellfun(@numel,raw) ~= n), error('Malformed CSV row or column count.'); end
rows = []; x = []; a = []; loc = [];
if n == 0, return; end
if ~all(strcmp(strtrim(raw{idx(1)}),id))
    error('STATION differs from filename ID %s. Check leading zeros and file contents.',id);
end
rows = dateRows(raw{idx(2)},yr,map);
loc = str2double([raw{idx(3)}(1),raw{idx(4)}(1),raw{idx(5)}(1)]);
loc(loc == -9999 | ~isfinite(loc)) = NaN;
if abs(loc(1)) > 180 || abs(loc(2)) > 90, error('Invalid station coordinates.'); end
nV = numel(spec);
x = NaN(n,nV,'single');
a = repmat(uint8(255),n,nnz(withAttr));
j = 0;
for v = 1:nV
    key = spec(v).source;
    z = parseNumbers(raw{idx(5+v)},key);
    % Check sentinels BEFORE converting units or casting to single.
    z(z == -9999 | z == spec(v).sentinel) = NaN;
    if strcmp(key,'MXSPD'), z(z == 999) = NaN; end
    if strcmp(key,'STP')
        % NCEI GSOD CSV may drop the thousands digit, e.g. 015.4.
        % See https://github.com/ropensci/GSODR/issues/117
        % Use text, not a blanket test on low numeric pressures.
        stpText = strtrim(raw{idx(5+v)});
        stpCount = parseNumbers(strtrim(raw{idx(5+nV+j+1)}),'STP_ATTRIBUTES');
        z(stpCount == 0) = NaN; % 999.9 can also be a genuine observation.
        truncated = ~cellfun('isempty',regexp(stpText,'^0[0-9]{2}[.][0-9]$','once'));
        restore = truncated & isfinite(z) & stpCount > 0;
        z(restore) = z(restore) + 1000;
        if any(isfinite(z) & (z < 100 | (z == 999.9 & ~(stpCount > 0))))
            error('Ambiguous STP value or missing observation count. Inspect source CSV.');
        end
    end
    if strcmp(key,'FRSHTT')
        valid = z(~isnan(z));
        if any(valid < 0 | valid > 111111 | valid ~= fix(valid))
            error('Invalid FRSHTT code.');
        end
        for digit = 1:6
            if any(mod(valid,10) > 1), error('Invalid FRSHTT digit.'); end
            valid = floor(valid/10);
        end
    end
    x(:,v) = single((z-spec(v).offset)*spec(v).factor);
    if ~withAttr(v), continue; end
    j = j+1;
    t = strtrim(raw{idx(5+nV+j)});
    if strcmp(spec(v).kind,'count')
        count = parseNumbers(t,[key '_ATTRIBUTES']);
        good = ~isnan(count) & count ~= -9999;
        if any(count(good) < 0 | count(good) >= 255 | count(good) ~= fix(count(good)))
            error('Invalid observation count for %s. Expected 0..254, blank or -9999.',key);
        end
        a(good,j) = uint8(count(good));
    else
        % Preserve flags even for missing values (e.g. PRCP flag I).
        blank = cellfun('isempty',t);
        a(blank & ~isnan(z),j) = uint8(0);
        flagged = ~blank & ~strcmp(t,'-9999') & ~strcmpi(t,'NaN');
        if any(cellfun('length',t(flagged)) ~= 1)
            error('Unexpected multi-character flag in %s_ATTRIBUTES.',key);
        end
        if any(flagged), a(flagged,j) = uint8(char(t(flagged))); end
    end
end
end

function z = parseNumbers(t,key)
z = str2double(t);
bad = ~isfinite(z);
if any(bad)
    s = strtrim(t(bad));
    if ~all(cellfun('isempty',s) | strcmpi(s,'NaN') | strcmpi(s,'NA'))
        error('Unexpected non-numeric entry in %s.',key);
    end
    z(bad) = NaN;
end
end

function rows = dateRows(t,yr,map)
% Fast ISO dates, compact YYYYMMDD, or US M/D/YYYY as in older GSOD files.
s = strtrim(t);
if any(s{1} == '/')
    d = regexp(s,'^(\d{1,2})/(\d{1,2})/(\d{4})$','tokens','once');
    if any(cellfun('isempty',d)), error('Expected M/D/YYYY dates.'); end
    parts = reshape(str2double([d{:}]),3,[]).';
    code = parts(:,3)*10000+parts(:,1)*100+parts(:,2);
else
    code = str2double(strrep(s,'-',''));
end
md = code-yr*10000;
if any(~isfinite(md) | md ~= fix(md) | md < 101 | md > 1231)
    error('Missing, invalid or out-of-year DATE for %d.',yr);
end
rows = map(md);
if any(rows == 0), error('Invalid calendar date in year %d.',yr); end
if numel(unique(rows)) ~= numel(rows), error('Duplicate station-date in %d.',yr); end
end

function vec = processVariables(vec)
% Each column is an independent station. No mixing across stations.
bounds = reshape(prctile(vec,[1; 99],1),2,[]);
vec(vec < bounds(1,:) | vec > bounds(2,:)) = NaN;
vec = single(movmean(vec,15,1,'omitnan'));
end

function progressPromt(i,n)
pct = floor(100*i/n);
if pct > floor(100*(i-1)/n)
    fprintf('✅ Progress : %3d%%  (%d/%d stations)\n',pct,i,n);
end
end
