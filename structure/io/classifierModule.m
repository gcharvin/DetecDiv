classdef classifierModule
    % JSON classifier definitions share a separately stored ROI dataset.
    methods (Static)
        function file = resolveSource(source)
            validateattributes(source,{'char','string'},{'scalartext','nonempty'});
            assert(~ismissing(string(source)) && strlength(strtrim(string(source)))>0, ...
                'classifierModule:Source','Choose a classifier JSON, MAT file or folder.');
            source = absolutePath(source);
            if ~isfolder(source)
                [~,~,extension] = fileparts(source);
                if isempty(extension) && ~isfile(source) && isfile([source '.mat'])
                    source = [source '.mat']; extension = '.mat';
                end
                assert(isfile(source),'classifierModule:Missing','Classifier file or folder is unavailable: %s',source);
                assert(any(strcmpi(extension,{'.json','.mat'})), ...
                    'classifierModule:Source','Choose a classifier JSON, MAT file or folder.');
                file = source;
                return;
            end
            file = fullfile(source,'classifier.json');
            if isfile(file), return; end
            [~,name] = fileparts(source);
            file = fullfile(source,[name '_classification.mat']);
            if isfile(file), return; end
            entries = dir(fullfile(source,'*_classification.mat'));
            entries = entries(~[entries.isdir]);
            assert(~isempty(entries),'classifierModule:Missing', ...
                'No classifier.json or *_classification.mat file was found in %s.',source);
            assert(isscalar(entries),'classifierModule:Ambiguous', ...
                'More than one classifier MAT file was found in %s. Choose the file explicitly.',source);
            file = fullfile(source,entries.name);
        end

        function file = fork(source,parent,id)
            assert(isa(source,'classi') && isscalar(source) && isvalid(source), ...
                'classifierModule:Source','Select a classifier to use as the source.');
            id = char(strtrim(string(id)));
            assert(~isempty(regexp(id,'^[A-Za-z0-9][A-Za-z0-9_-]*$','once')), ...
                'classifierModule:Name','Use letters, digits, underscores or hyphens in the classifier name.');
            parent = absolutePath(parent);
            assert(isfolder(parent),'classifierModule:Folder','Choose an existing destination folder.');
            folder = fullfile(parent,id);
            assert(~isfolder(folder) && ~isfile(folder),'classifierModule:Exists', ...
                'Choose a new classifier folder. This path already exists: %s',folder);
            file = fullfile(folder,'classifier.json');

            datasetFile = source.datasetFile;
            createDataset = isempty(datasetFile);
            if createDataset
                datasetFile = fullfile(parent,[id '.dataset.json']);
                assert(~isfolder(datasetFile) && ~isfile(datasetFile),'classifierModule:Exists', ...
                    'This dataset file already exists: %s',datasetFile);
                dataset = captureDataset(source,parent);
                datasetText = jsonencode(dataset,'PrettyPrint',true);
            else
                assert(isfile(datasetFile),'classifierModule:Dataset','Dataset file is unavailable: %s',datasetFile);
            end
            module = definition(source,id,folder,datasetFile);
            moduleText = jsonencode(module,'PrettyPrint',true);

            [ok,message,messageId] = mkdir(folder);
            assert(ok && isempty(messageId),'classifierModule:Folder','Could not create a new folder: %s',message);
            datasetCreated = false;
            try
                if createDataset
                    writeFile(datasetFile,datasetText,false);
                    datasetCreated = true;
                end
                writeFile(file,moduleText,false);
            catch err
                if datasetCreated, delete(datasetFile); end
                rmdir(folder);
                rethrow(err);
            end
        end

        function c = load(file,ctx)
            if nargin < 2, ctx = struct(); end
            file = absolutePath(file);
            folder = fileparts(file);
            module = readFile(file,'detecdiv.classifier.v1');
            datasetFile = resolvePath(folder,module.dataset,ctx);
            dataset = readFile(datasetFile,'detecdiv.classifier_dataset.v1');
            c = classi(folder,'',[],'CreateFolder',false);
            c.strid = module.id;
            c.classifierPkg = module.package;
            c.datasetFile = datasetFile;
            c.datasetAnnotationSpec = decodeValue(dataset.annotationSpec);
            c.dataset = decodeValue(dataset.configuration);
            c.dataset.channels = decodeValue(module.training.inputChannels);
            c.trainingset = decodeValue(dataset.trainingIndices);
            c.bounds = decodeValue(dataset.frameBounds);
            c.trainingParam = decodeValue(module.training.parameters);
            c.executionParam = decodeValue(module.inference.parameters);
            c.trainingFun = module.training.functionName;
            c.classifyFun = module.inference.functionName;
            c.outputFun = module.inference.outputFunctionName;
            properties = decodeValue(module.properties);
            for key = moduleProperties()
                c.(key{1}) = properties.(key{1});
            end

            c.roi = roi.empty(1,0);
            for k = 1:numel(dataset.rois)
                item = dataset.rois(k);
                data = decodeValue(item.metadata);
                r = roi(item.id,data.value);
                r.path = resolvePath(fileparts(datasetFile),item.folder,ctx);
                r.linkedReadOnly = true;
                r.display = data.display;
                r.channelid = data.channelid;
                r.extraction = data.extraction;
                c.roi(k) = r;
            end
        end

        function save(c)
            folder = c.path;
            file = fullfile(folder,'classifier.json');
            assert(isfile(file),'classifierModule:Missing','Classifier file is unavailable: %s',file);
            module = definition(c,c.strid,folder,c.datasetFile);
            writeFile(file,jsonencode(module,'PrettyPrint',true),true);
        end
    end
end

function fields = moduleProperties()
fields = {'id','typeid','category','description','classes','channel','channelName','channelName2', ...
    'output','outputType','outputArg','colormap','runProfiles'};
end

function module = definition(source,id,folder,datasetFile)
properties = struct();
for key = moduleProperties()
    properties.(key{1}) = source.(key{1});
end
module = struct('schema','detecdiv.classifier.v1','type','classifier','id',id, ...
    'package',char(string(source.classifierPkg)), ...
    'dataset',referencePath(folder,datasetFile),'properties',encodeValue(properties), ...
    'training',struct('functionName',functionName(source.trainingFun), ...
        'inputChannels',encodeValue(source.getInputChannels()), ...
        'parameters',encodeValue(source.trainingParam)), ...
    'inference',struct('functionName',functionName(source.classifyFun), ...
        'outputFunctionName',functionName(source.outputFun), ...
        'parameters',encodeValue(source.executionParam)));
end

function dataset = captureDataset(source,folder)
entries = struct('id',{},'folder',{},'metadata',{});
for k = 1:numel(source.roi)
    r = source.roi(k);
    id = char(string(r.id));
    if isempty(id) && numel(source.roi) == 1 && isempty(r.image) && isempty(r.value), break; end
    assert(~isempty(id) && ~contains(id,{'/','\'}),'classifierModule:ROI','ROI %d needs a valid saved ID.',k);
    sourceFolder = char(string(r.path));
    assert(~isempty(sourceFolder) && isfolder(sourceFolder),'classifierModule:ROI', ...
        'ROI %s folder is unavailable: %s',id,sourceFolder);
    candidates = {['im_' id '.h5'],['im_' id '.mat'],['data_' id '.mat']};
    assert(any(isfile(fullfile(sourceFolder,candidates))),'classifierModule:ROI', ...
        'Save ROI %s in its original classifier before linking it.',id);
    data = struct('value',r.value,'display',r.display,'channelid',r.channelid,'extraction',r.extraction);
    entries(k) = struct('id',id,'folder',referencePath(folder,sourceFolder),'metadata',encodeValue(data)); %#ok<AGROW>
end
configuration = source.dataset;
if ~isstruct(configuration) || ~isscalar(configuration), configuration = struct(); end
if isfield(configuration,'channels'), configuration = rmfield(configuration,'channels'); end
dataset = struct('schema','detecdiv.classifier_dataset.v1','sourceClassifier',char(string(source.strid)), ...
    'annotationSpec',encodeValue(annotationManager.specForClassifier(source)), ...
    'configuration',encodeValue(configuration), 'trainingIndices',encodeValue(source.trainingset), ...
    'frameBounds',encodeValue(source.bounds),'rois',entries);
end

function name = functionName(value)
if isa(value,'function_handle'), name = func2str(value);
elseif isempty(value), name = '';
else, name = char(string(value));
end
end

function file = absolutePath(file)
file = char(java.io.File(char(file)).toPath().toAbsolutePath().normalize().toString());
end

function path = referencePath(folder,target)
root = java.io.File(absolutePath(folder)).toPath();
destination = java.io.File(absolutePath(target)).toPath();
if root.getRoot().equals(destination.getRoot())
    path = char(root.relativize(destination).toString());
    if isempty(path), path = '.'; end
else
    path = char(destination.toString());
    [path,~,~] = detecdiv_paths_map_module_path(path,struct(),'server');
end
path = strrep(path,'\','/');
end

function path = resolvePath(folder,reference,ctx)
reference = char(reference);
if startsWith(reference,'/') || java.io.File(reference).isAbsolute() || ...
        ~isempty(regexp(reference,'^[A-Za-z]:[/\\]','once'))
    if isfolder(reference) || isfile(reference)
        path = reference;
    else
        [path,~,~] = detecdiv_paths_map_module_path(reference,ctx,'local');
    end
else
    path = absolutePath(fullfile(folder,reference));
end
end

function data = readFile(file,schema)
assert(isfile(file),'classifierModule:Missing','File unavailable: %s',file);
fid = fopen(file,'r','n','UTF-8');
assert(fid >= 0,'classifierModule:Read','Could not read %s',file);
closeFile = onCleanup(@()fclose(fid));
data = jsondecode(fscanf(fid,'%c'));
assert(isstruct(data) && isscalar(data) && isfield(data,'schema') && strcmp(data.schema,schema), ...
    'classifierModule:Schema','Expected %s in %s',schema,file);
end

function writeFile(file,contents,replace)
temporary = [tempname(fileparts(file)) '.json'];
cleanup = onCleanup(@()removeFile(temporary));
fid = fopen(temporary,'w','n','UTF-8');
assert(fid >= 0,'classifierModule:Write','Could not open temporary file for %s',file);
closeFile = onCleanup(@()fclose(fid));
assert(fprintf(fid,'%s\n',contents) > 0,'classifierModule:Write','Could not write %s',file);
clear closeFile
if replace
    [ok,message] = movefile(temporary,file,'f');
else
    % Java move defaults to failure if a competing operation created the destination.
    java.nio.file.Files.move(java.io.File(temporary).toPath(),java.io.File(file).toPath(), ...
        javaArray('java.nio.file.CopyOption',0));
    ok = true; message = '';
end
assert(ok,'classifierModule:Write','Could not write %s. %s',file,message);
end

function removeFile(file)
if isfile(file), delete(file); end
end

function out = encodeValue(value)
% Preserve MATLAB shapes and types where JSON has no matching primitive.
if ischar(value) && (isrow(value) || isempty(value)) || ...
        isa(value,'double') && isscalar(value) && isreal(value) && isfinite(value) || ...
        islogical(value) && isscalar(value)
    out = value;
elseif isstruct(value) && isscalar(value) && ~isfield(value,'matlabType')
    out = struct();
    for key = reshape(fieldnames(value),1,[])
        out.(key{1}) = encodeValue(value.(key{1}));
    end
else
    out = struct('matlabType',class(value),'shape',size(value));
    if iscell(value)
        out.items = encodeItems(value);
    elseif isstruct(value)
        out.fields = fieldnames(value);
        out.items = encodeItems(struct2cell(value));
    elseif isstring(value)
        out.missing = find(ismissing(value(:)));
        value(ismissing(value)) = "";
        out.items = cellstr(value(:));
    elseif ischar(value)
        out.items = double(value(:));
    elseif (isnumeric(value) && isreal(value)) || islogical(value)
        if isa(value,'int64') || isa(value,'uint64')
            bits = typecast(value(:),'uint64');
            out.upper = double(bitshift(bits,-32));
            out.items = double(bitand(bits,uint64(4294967295)));
        else
            out.nan = find(isnan(value(:)));
            out.posinf = find(value(:)==Inf);
            out.neginf = find(value(:)==-Inf);
            value(~isfinite(value)) = 0;
            out.items = value(:);
        end
    else
        error('classifierModule:Value','The classifier definition contains an unsupported %s value.',class(value));
    end
end
end

function items = encodeItems(values)
items = repmat(struct('value',[]),numel(values),1);
for k = 1:numel(values)
    items(k).value = encodeValue(values{k});
end
end

function out = decodeValue(value)
out = value;
if ~isstruct(value), return; end
if ~isfield(value,'matlabType')
    for key = reshape(fieldnames(value),1,[])
        out.(key{1}) = decodeValue(value.(key{1}));
    end
    return;
end
shape = value.shape(:).';
items = value.items;
switch value.matlabType
    case 'cell'
        out = reshape(decodeItems(items),shape);
    case 'struct'
        fields = cellstr(string(value.fields));
        if isempty(fields)
            out = repmat(struct(),shape);
        else
            entries = reshape(decodeItems(items),[numel(fields) shape]);
            out = reshape(cell2struct(entries,fields,1),shape);
        end
    case 'string'
        out = reshape(string(items),shape);
        out(value.missing) = missing;
    case 'char'
        out = reshape(char(items),shape);
    case {'int64','uint64'}
        bits = bitor(bitshift(uint64(value.upper),32),uint64(items));
        out = reshape(typecast(bits,value.matlabType),shape);
    case {'double','single','logical','uint8','uint16','uint32','int8','int16','int32'}
        out = reshape(cast(items,value.matlabType),shape);
        if ~isempty(value.nan), out(value.nan) = NaN; end
        if ~isempty(value.posinf), out(value.posinf) = Inf; end
        if ~isempty(value.neginf), out(value.neginf) = -Inf; end
    otherwise
        error('classifierModule:Value','Unknown MATLAB value type in the classifier definition: %s',value.matlabType);
end
end

function values = decodeItems(items)
values = cell(numel(items),1);
for k = 1:numel(items)
    values{k} = decodeValue(items(k).value);
end
end
