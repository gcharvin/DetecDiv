function logparf = classifyData(classiobj, roiobj, varargin)
% High level function to classify data
%
% classiobj : @classi
% roiobj    : array of @roi
%
% varargin (legacy + new):
%   'Classifier'      : provide classifier object (otherwise loads from disk)
%   'ClassifierCNN'   : flag (compare cnn+lstm)
%   'Frames'          : numeric array or cell array (per-roi)
%   'Channel'         : cell array (per-roi) or single item
%   'Progress'        : uiprogressdlg handle
%   'Parallel'        : enable parfeval
%   'RoiWithGT'       : classify only rois/frames with GT
%   'GPU'             : execute on GPU
%   'OutputName'      : (NEW) output name used for:
%                        (1) dataseries.groupid
%                        (2) results/prob channel names created in ROIpreprocessing
%                       default = classiobj.strid
%
% NOTES
% - GT lookup remains based on classiobj.strid (training channels).
% - OutputName controls output channels prefix and dataseries grouping.

% -----------------------------
% Parse inputs
% -----------------------------
para          = 0;
frames        = [];
p             = [];
channel       = [];
classifierCNN = [];
classifier    = [];
CNNflag       = 0;
roiwithgt     = 0;
gpu           = 0;
ctxBase       = struct();

outputName    = "";   % NEW
cachePolicy   = 'auto';
saveMode      = 'immediate';

for i = 1:numel(varargin)
    key = varargin{i};
    if isstring(key), key = char(key); end
    if ~ischar(key)
        continue;
    end

    if strcmp(key,'Classifier')
        classifier = varargin{i+1};
    end
    if strcmp(key,'ClassifierCNN')
        CNNflag = 1;
        if i < numel(varargin)
            nextValue = varargin{i+1};
            if ~(ischar(nextValue) || (isstring(nextValue) && isscalar(nextValue)))
                classifierCNN = nextValue;
            end
        end
    end
    if strcmp(key,'Frames')
        frames = varargin{i+1};
    end
    if strcmp(key,'Progress')
        p = varargin{i+1};
    end
    if strcmp(key,'Channel')
        channel = varargin{i+1};
    end
    if strcmp(key,'Parallel')
        para = 1;
    end
    if strcmp(key,'RoiWithGT')
        roiwithgt = 1;
    end
    if strcmp(key,'GPU')
        gpu = 1;
    end
    if strcmp(key,'Ctx')
        ctxBase = varargin{i+1};
        if isempty(ctxBase) || ~isstruct(ctxBase)
            ctxBase = struct();
        end
    end

    % NEW (accept aliases)
if any(strcmpi(key, {'OutputName','GroupId','GroupID'}))
    outputName = string(varargin{i+1});
end

end

% Default output name = classif.strid
if strlength(strtrim(outputName))==0
    outputName = string(classiobj.strid);
else
    outputName = strtrim(outputName);
end

classifierStore = classifier;
cachePolicy = resolveCachePolicyLocal(classiobj);
saveMode = resolveSaveModeLocal(ctxBase, classiobj);

classi     = classiobj;
[classifyFun, usesPkg] = resolveClassifyFun(classi);
if isempty(classifyFun)
    error('classifyData:NoClassifyFun','No classification function available for this classifier.');
end
% Prepare once per invocation before model loading or ROI output changes.
% The shared handle cache also pins the selected runtime across ROI-major
% pipeline calls, while direct classifier callers retain the same boundary.
if usesPkg && exist('pipelineModulePrepare', 'file') == 2
    if ~isfield(ctxBase, 'names') || ~isstruct(ctxBase.names) || ~isscalar(ctxBase.names)
        ctxBase.names = struct();
    end
    % This option is authoritative for the later ROI call as well. Include
    % it in preparation so a pinned output stem preserves standalone names.
    ctxBase.names.outputName = char(outputName);
    [ctxBase, ~] = pipelineModulePrepare(localInferPkg(classifyFun), classiobj, ctxBase);
end
fhandle   = eval(['@' classifyFun]);
isPipelineFun = usesPkg || any(strcmpi(classifyFun, {'classifyImageLSTMNetFun','cnn_lstm.classify'}));
requiresRoiImages=true;
if usesPkg
    specFun=[char(string(classi.classifierPkg)) '.executionSpec'];
    if ~isempty(which(specFun))
        imageSpec=feval(specFun,classi);
        if isfield(imageSpec,'requiresRoiImages'),requiresRoiImages=logical(imageSpec.requiresRoiImages);end
    end
end

disp(['Classifying roi data using ' classifyFun]);
if usesPkg
    disp(['[PKG CLASSIFY] ' classifyFun]);
    try
        if ismethod(classi,'runMsg')
            classi.runMsg('PKG CLASSIFY %s', classifyFun);
        end
    catch
    end
end

if ~isempty(p)
    p.Value   = 0.1;
    p.Message = 'Preparing classification....';
end

% -----------------------------
% Load classifiers if needed
% -----------------------------
mustload = isempty(classifier) && packageRequiresRuntimeClassifierLocal(classi);

if CNNflag==1
    if isempty(classifierCNN)
        [classifierCNN, loadedPath] = loadAuxiliaryClassifierCNNLocal(classi);
        if ~isempty(classifierCNN)
            disp(['Loading CNN classifier: ' loadedPath]);
        end
    end
else
    if isempty(classifierCNN) && shouldPreloadAuxiliaryClassifierCNNLocal(classifyFun)
        [classifierCNN, loadedPath] = loadAuxiliaryClassifierCNNLocal(classi);
        if ~isempty(classifierCNN)
            disp(['Preloaded auxiliary CNN classifier: ' loadedPath]);
        end
    else
        classifierCNN = [];
    end
end

if mustload
    disp(['Loading classifier: ' classi.strid]);
    classifier = [];
    classifier = classi.loadClassifier('force'); % avoid pb if already loaded
    classifierStore = classifier;

    if isempty(classifierStore)
        disp('WARNING : could not load main classifier....');
    end
end

if ~isempty(p)
    p.Value   = 0.2;
    p.Message = 'Classifier is loaded.';
end

disp([num2str(numel(roiobj)) ' ROIs to classify, be patient...']);

if para
    logparf(1:numel(roiobj)) = parallel.FevalFuture;
    hadImageByIdx = false(1, numel(roiobj));
    hadDataByIdx = false(1, numel(roiobj));
    if isPipelineFun
        ctxByIdx = cell(1, numel(roiobj));
    end
else
    logparf = 1;
end

% Channel list expansion if user forced "classify all ROIs"
if iscell(channel) && numel(channel) < numel(roiobj) && numel(channel) > 0
    channel(numel(channel)+1:numel(roiobj)) = {channel{end}};
end

% -----------------------------
% Main loop
% -----------------------------
for i = 1:numel(roiobj)
    checkClassifyCancellation(classiobj, ctxBase, p);
    updateClassifyProgress(ctxBase, p, i-1, numel(roiobj), 'Classifying');

    goclassif = 1;
    roiIdStr = '';
    try
        if isempty(roiobj(i).id)
            roiIdStr = ['#' num2str(i)];
        else
            roiIdStr = num2str(roiobj(i).id);
        end
    catch
        roiIdStr = ['#' num2str(i)];
    end
    disp(['[DEBUG] classifyData: ROI ' num2str(i) '/' num2str(numel(roiobj)) ' id=' roiIdStr]);
    hadImageInMemory = ~isempty(roiobj(i).image);
    % roi.data historically defaults to a scalar, empty dataseries handle.
    % Treat that placeholder as an empty cache; otherwise cachePolicy=auto
    % mistakes it for caller-owned data and retains every image loaded by
    % this loop.
    hadDataInMemory = hasMaterializedRoiDataLocal(roiobj(i).data);
    if requiresRoiImages
        ensureRequiredChannelsLoadedLocal(roiobj(i), ctxBase, channelForRoiLocal(channel, i));
    else
        classifierBinding.numericSeries(roiobj(i));
    end
    if para
        hadImageByIdx(i) = hadImageInMemory;
        hadDataByIdx(i) = hadDataInMemory;
    end

    % ---------------------------------------------------------
    % Optional: classify only ROIs/frames with GT available
    % NOTE: GT lookup must remain based on classiobj.strid
    % ---------------------------------------------------------
    if roiwithgt==1
        switch classiobj.category{1}
            case 'Pixel'
                ch = roiobj(i).findChannelID(classiobj.strid);

                if ~isempty(ch)
                    if isempty(roiobj(i).image)
                        roiobj(i).load;
                    end

                    im   = roiobj(i).image;
                    imch = im(:,:,ch,:);

                    if sum(imch(:))>0
                        goclassif = 1;
                    else
                        goclassif = 0;
                    end
                else
                    goclassif = 0;
                end

            otherwise % image classification
                classistr = classiobj.strid;
                goclassif = 0;
                if ~isempty(roiobj(i).train) && isfield(roiobj(i).train, classistr)
                    if isfield(roiobj(i).train.(classistr),'id') && ~isempty(roiobj(i).train.(classistr).id)
                        ids = roiobj(i).train.(classistr).id;
                        if sum(ids)>0 || (numel(ids)==1 && ~isnan(ids))
                            goclassif = 1;
                        end
                    end
                end
        end
    end

    if goclassif==0
        if roiwithgt==1
            disp(['[DEBUG] classifyData: RoiWithGT enabled and no GT for ROI ' roiIdStr ' -> skipping']);
        else
            disp(['[DEBUG] classifyData: goclassif=0 for ROI ' roiIdStr ' -> skipping']);
        end
        disp(['There is no groundtruth available for roi ' num2str(roiobj(i).id) ' , skipping roi...']);
        continue;
    end

    % ---------------------------------------------------------
    % Load ROI image if needed
    % ---------------------------------------------------------
    if requiresRoiImages && isempty(roiobj(i).image)
        disp(['[DEBUG] classifyData: ROI ' roiIdStr ' has empty image -> loading']);
        loadRoiImageForClassificationLocal(roiobj(i), ctxBase, channelForRoiLocal(channel, i));
    end
    if requiresRoiImages && isempty(roiobj(i).image)
        warning(['ROI is empty; skipping... (ROI ' roiIdStr ')']);
        continue;
    end
    try
        disp(['[DEBUG] classifyData: ROI ' roiIdStr ' image size = ' mat2str(size(roiobj(i).image))]);
    catch
    end

    % ---------------------------------------------------------
    % Prepare output channels (NEW: depends on outputName)
    % ---------------------------------------------------------
    if requiresRoiImages,ROIpreprocessing(roiobj(i),classiobj,outputName);end
    if requiresRoiImages
        roiFrameCount=size(roiobj(i).image,4);
    else
        roiFrameCount=annotationManager.frameCount(roiobj(i));
    end
    fra = 1:roiFrameCount;
    reqFraStr = 'all';

    if ~isempty(frames)
        if iscell(frames)
            if numel(frames) >= i
                fra = frames{i};
                reqFraStr = mat2str(fra);
            end
        else
            fra = frames;
            reqFraStr = mat2str(fra);
        end
    end

    % Ensure requested frames are compatible
    if ~isequal(fra,-1)
        fra = intersect(fra, 1:roiFrameCount);
    else
        fra = 1:roiFrameCount;
    end
    try
        disp(['[DEBUG] classifyData: ROI ' roiIdStr ' frames req=' reqFraStr ' -> using ' mat2str(fra)]);
    catch
    end
    if isempty(fra)
        disp(['[DEBUG] classifyData: ROI ' roiIdStr ' has no frames after intersection -> skipping']);
        continue;
    end

    % Channel selection
    if isempty(channel)
        try
            cha = classiobj.getInputChannels();
        catch
            cha = classiobj.channelName;
        end
    else
        cha = channelForRoiLocal(channel, i);
        if iscell(cha) && numel(cha) == 1
            cha = cha{1};
        end
    end
    cha = resolveClassificationChannelsLocal(roiobj(i), classiobj, cha);
    ensureChannelIndicesAddressableLocal(roiobj(i), cha);
    try
        if iscell(cha)
            chaStr = strjoin(cha, ',');
        elseif isnumeric(cha)
            chaStr = mat2str(cha);
        else
            chaStr = char(string(cha));
        end
        disp(['[DEBUG] classifyData: ROI ' roiIdStr ' channels=' chaStr]);
    catch
    end

    if ~isempty(p)
        updateClassifyProgress(ctxBase, p, i-1, numel(roiobj), 'Classifying');
    end
    checkClassifyCancellation(classiobj, ctxBase, p);

    % ---------------------------------------------------------
    % Dispatch
    % ---------------------------------------------------------
    if para
        if isPipelineFun
            ctx = buildPipelineClassifyCtx(ctxBase, fra, cha, gpu, classifierStore, classifierCNN, outputName, cachePolicy);
            ctx = setRoiProgressWindowLocal(ctx, i, numel(roiobj));
            try
                ctx = classi.buildCtx('classify', ctx);
            catch
            end
            ctxByIdx{i} = ctx; %#ok<AGROW>
            logparf(i) = parfeval(fhandle, 1, roiobj(i), classi, ctx);
        else
            if ~isempty(classifierCNN)
                logparf(i) = parfeval( ...
                    fhandle, 2, roiobj(i), classi, classifierStore, ...
                    'classifierCNN', classifierCNN, ...
                    'Frames', fra, 'Channel', cha, 'Exec', gpu, ...
                    'OutputName', char(outputName)); % NEW
            else
                logparf(i) = parfeval( ...
                    fhandle, 2, roiobj(i), classi, classifierStore, ...
                    'Frames', fra, 'Channel', cha, 'Exec', gpu, ...
                    'OutputName', char(outputName)); % NEW
            end
        end
    else
        if isPipelineFun
            ctx = buildPipelineClassifyCtx(ctxBase, fra, cha, gpu, classifierStore, classifierCNN, outputName, cachePolicy);
            ctx = setRoiProgressWindowLocal(ctx, i, numel(roiobj));
            try
                ctx = classi.buildCtx('classify', ctx);
            catch
            end
            out = feval(fhandle, roiobj(i), classi, ctx);
            if isstruct(out) && isfield(out,'patch') && patchHasPersistableOutput(out.patch) && exist('roiApplyPatch','file') == 2
                try
                    disp(['[DEBUG] classifyData: using roiApplyPatch for ROI ' num2str(roiobj(i).id)]);
                catch
                    disp('[DEBUG] classifyData: using roiApplyPatch for ROI (id unavailable)');
                end
                applyAndPersistClassifierPatch(roiobj(i), out.patch, ctx, outputName, classiobj, cachePolicy, hadImageInMemory, hadDataInMemory, saveMode);
            else
                if exist('roiApplyPatch','file') ~= 2
                    warning('roiApplyPatch not found on path; falling back to ROIManagement.');
                end
                if isstruct(out) && (isfield(out,'data') || isfield(out,'image'))
                    if ~isfield(out,'data'), out.data = []; end
                    if ~isfield(out,'image'), out.image = []; end
                    try
                    disp(['[DEBUG] classifyData: using ROIManagement for ROI ' num2str(roiobj(i).id)]);
                catch
                    disp('[DEBUG] classifyData: using ROIManagement for ROI (id unavailable)');
                end
                    ROIManagement(roiobj(i), out.data, out.image, outputName, classiobj, cachePolicy, hadImageInMemory, hadDataInMemory, saveMode, ctx);
                end
            end
            disp(['Classified (pipeline) ' num2str(roiobj(i).id)]);
        else
            if ~isempty(classifierCNN)
                [data, image] = feval( ...
                    fhandle, roiobj(i), classi, classifierStore, ...
                    'classifierCNN', classifierCNN, ...
                    'Frames', fra, 'Channel', cha, 'Exec', gpu, ...
                    'OutputName', char(outputName)); % NEW
                disp(['Classified with separate CNN ' num2str(roiobj(i).id)]);
            else
                [data, image] = feval( ...
                    fhandle, roiobj(i), classi, classifierStore, ...
                    'Frames', fra, 'Channel', cha, 'Exec', gpu, ...
                    'OutputName', char(outputName)); % NEW
                disp(['Classified ' num2str(roiobj(i).id)]);
            end

            ROIManagement(roiobj(i),data,image, outputName, classiobj, cachePolicy, hadImageInMemory, hadDataInMemory, saveMode, ctxBase)
        end
        updateClassifyProgress(ctxBase, p, i, numel(roiobj), 'Classified');
    end
end

% -----------------------------
% Parallel fetch / management
% -----------------------------
if para
    disp('Waiting for job to complete...');
    if ~isempty(p)
        p.Message = 'Waiting for job to complete...';
    end

    for i = 1:numel(logparf)
        checkClassifyCancellation(classiobj, ctxBase, p);
        if isPipelineFun
            [idx, out] = fetchNext(logparf(i));
            ctx = ctxByIdx{idx};
            if isstruct(out) && isfield(out,'patch') && patchHasPersistableOutput(out.patch) && exist('roiApplyPatch','file') == 2
                try
                    disp(['[DEBUG] classifyData: using roiApplyPatch for ROI ' num2str(roiobj(idx).id)]);
                catch
                    disp('[DEBUG] classifyData: using roiApplyPatch for ROI (id unavailable)');
                end
                applyAndPersistClassifierPatch(roiobj(idx), out.patch, ctx, outputName, classiobj, cachePolicy, hadImageByIdx(idx), hadDataByIdx(idx), saveMode);
            else
                if exist('roiApplyPatch','file') ~= 2
                    warning('roiApplyPatch not found on path; falling back to ROIManagement.');
                end
                if isstruct(out) && (isfield(out,'data') || isfield(out,'image'))
                    if ~isfield(out,'data'), out.data = []; end
                    if ~isfield(out,'image'), out.image = []; end
                    try
                        disp(['[DEBUG] classifyData: using ROIManagement for ROI ' num2str(roiobj(idx).id)]);
                    catch
                        disp('[DEBUG] classifyData: using ROIManagement for ROI (id unavailable)');
                    end
                    ROIManagement(roiobj(idx), out.data, out.image, outputName, classiobj, cachePolicy, hadImageByIdx(idx), hadDataByIdx(idx), saveMode, ctx);
                end
            end
        else
            [idx, data, image] = fetchNext(logparf(i));
            ROIManagement(roiobj(idx),data,image, outputName, classiobj, cachePolicy, hadImageByIdx(idx), hadDataByIdx(idx), 'immediate', ctxBase);
        end
        updateClassifyProgress(ctxBase, p, i, numel(logparf), 'Classified');

    end
end

if ~isempty(p)
    p.Value   = 0.9;
    p.Message = 'Saving project...Please wait...';
end

end % classifyData

function checkClassifyCancellation(classiobj, ctxBase, progressDlg)
if nargin < 2 || isempty(ctxBase)
    ctxBase = struct();
end
if nargin < 3
    progressDlg = [];
end
try
    cancelInfo = [];
    if isprop(classiobj, 'runProfiles') && isstruct(classiobj.runProfiles) ...
            && isfield(classiobj.runProfiles, 'classify') && isstruct(classiobj.runProfiles.classify) ...
            && isfield(classiobj.runProfiles.classify, 'cancel')
        cancelInfo = classiobj.runProfiles.classify.cancel;
    end
    if (~isstruct(cancelInfo) || isempty(fieldnames(cancelInfo))) && isstruct(ctxBase) ...
            && isfield(ctxBase,'cancel') && isstruct(ctxBase.cancel)
        cancelInfo = ctxBase.cancel;
    end
    requested = false;
    tokenFile = '';
    if isstruct(cancelInfo) && isfield(cancelInfo, 'tokenFile') && ~isempty(cancelInfo.tokenFile)
        tokenFile = char(string(cancelInfo.tokenFile));
        requested = exist(tokenFile, 'file') == 2;
    end
    try
        if ~isempty(progressDlg) && isvalid(progressDlg) && isprop(progressDlg,'CancelRequested') && progressDlg.CancelRequested
            requested = true;
            if ~isempty(tokenFile) && exist(tokenFile, 'file') ~= 2
                fid = fopen(tokenFile, 'w');
                if fid > 0
                    fprintf(fid, 'cancel requested at %s\n', char(datetime('now')));
                    fclose(fid);
                end
            end
        end
    catch
    end
    if requested
        try
            pe = pyenv;
            if pe.Status == "Loaded"
                terminate(pyenv);
            end
        catch
        end
        error('runPipeline:Cancelled', 'Pipeline run cancelled by user between classifier ROIs.');
    end
catch ME
    rethrow(ME);
end
end

function updateClassifyProgress(ctx, progressDlg, roiIndex, totalRois, verb)
if nargin < 5 || isempty(verb)
    verb = 'Classifying';
end
totalRois = max(1, totalRois);
roiFrac = max(0, min(1, double(roiIndex) ./ totalRois));
nodeIndex = 1;
totalNodes = 1;
startedTic = [];
nodeId = '';
try
    if isstruct(ctx) && isfield(ctx,'progress') && isstruct(ctx.progress)
        if isfield(ctx.progress,'currentNodeIndex'), nodeIndex = max(1, double(ctx.progress.currentNodeIndex)); end
        if isfield(ctx.progress,'totalNodes'), totalNodes = max(1, double(ctx.progress.totalNodes)); end
        if isfield(ctx.progress,'startedTic'), startedTic = ctx.progress.startedTic; end
        if isfield(ctx.progress,'currentNodeId'), nodeId = char(string(ctx.progress.currentNodeId)); end
    end
catch
end
value = max(0, min(1, (nodeIndex - 1 + roiFrac) ./ totalNodes));
etaText = '';
try
    if ~isempty(startedTic) && value > 0.02
        elapsed = toc(startedTic);
        eta = elapsed * (1 - value) / value;
        etaText = [' | ETA ' formatDurationShortLocal(eta)];
    end
catch
end
displayIndex = max(1, min(totalRois, roiIndex));
progressMessage = sprintf('%s ROI %d/%d%s%s', char(string(verb)), ...
    displayIndex, totalRois, ...
    ternaryLocal(~isempty(nodeId), [' | ' nodeId], ''), etaText);
if exist('detecdiv_progress', 'file') == 2
    detecdiv_progress(ctx, roiFrac, progressMessage, ...
        'Scope', 'roi', 'Current', roiIndex, 'Total', totalRois);
end
try
    if ~isempty(progressDlg) && isvalid(progressDlg)
        progressDlg.Indeterminate = 'off';
        progressDlg.Value = value;
        progressDlg.Message = progressMessage;
        drawnow limitrate;
    end
catch
end
end

function txt = formatDurationShortLocal(secondsValue)
secondsValue = max(0, double(secondsValue));
if secondsValue < 60
    txt = sprintf('%ds', round(secondsValue));
elseif secondsValue < 3600
    txt = sprintf('%dm%02ds', floor(secondsValue/60), round(mod(secondsValue,60)));
else
    txt = sprintf('%dh%02dm', floor(secondsValue/3600), floor(mod(secondsValue,3600)/60));
end
end

function out = ternaryLocal(cond, a, b)
if cond
    out = a;
else
    out = b;
end
end

function ctx = setRoiProgressWindowLocal(ctx, roiIndex, totalRois)
if ~isstruct(ctx)
    ctx = struct();
end
if ~isfield(ctx, 'progress') || ~isstruct(ctx.progress)
    ctx.progress = struct();
end
totalRois = max(1, double(totalRois));
roiIndex = max(1, min(totalRois, double(roiIndex)));
ctx.progress.localBase = (roiIndex - 1) / totalRois;
ctx.progress.localSpan = 1 / totalRois;
end


% ========================================================================
% ROI preprocessing
%   - Creates/resets result channels before classification
%   - NEW: channel names use outputName instead of classif.strid
% ========================================================================
function ROIpreprocessing(roiobj, classif, outputName)

    if nargin < 3 || strlength(strtrim(string(outputName)))==0
        outputName = string(classif.strid);
    else
        outputName = strtrim(string(outputName));
    end

    if ~strcmp(classif.category, 'Pixel')
        return;
    end

    try
        if isprop(classif, 'classifierPkg') && strcmpi(char(string(classif.classifierPkg)), 'deeplab_pixel_classification')
            return;
        end
    catch
    end

    gfp = roiobj.image;
    nY  = size(gfp,1);
    nX  = size(gfp,2);
    nF  = size(gfp,4);

    % --- Detect instance segmentation types
    isCPSAM = false;
    isSAM31 = false;
    cellposeOwnsOutputChannels = false;

    if isprop(classif,'classifierPkg') && strcmpi(char(string(classif.classifierPkg)), 'cellposesam')
        isCPSAM = true;
        cellposeOwnsOutputChannels = true;
    elseif isprop(classif,'classifierPkg') && strcmpi(char(string(classif.classifierPkg)), 'sam31')
        isSAM31 = true;
    elseif isprop(classif,'classifyFun') && any(strcmpi(char(string(classif.classifyFun)), {'classifyCPSAMFun','cellposesam.classify'}))
        isCPSAM = true;
        cellposeOwnsOutputChannels = strcmpi(char(string(classif.classifyFun)), 'cellposesam.classify');
    elseif isprop(classif,'classifyFun') && any(strcmpi(char(string(classif.classifyFun)), {'sam31.classify'}))
        isSAM31 = true;
    elseif isprop(classif,'description') && ~isempty(classif.description)
        desc = lower(string(classif.description));
        isCPSAM = any(contains(desc, 'cellpose'));
        isSAM31 = any(contains(desc, 'sam31')) || any(contains(desc, 'sam3'));
    end

    % CellposeSAM owns its output-channel lifecycle.  In particular, its
    % backend reloads an existing HDF5 result channel before a partial or
    % repeated run so that frames outside the current selection are kept.
    % Pre-creating the channel here is unsafe with a compact image cache:
    % findChannelID only sees loaded planes, while display.channel can still
    % describe the on-disk result.  addChannel would then append a second
    % logical channel with the same name and roi.save correctly rejects it.
    if cellposeOwnsOutputChannels
        return;
    end

    isInstanceSeg = (strcmp(classif.description{1}, 'YOLO instance segmentation') || ...
                     strcmp(classif.description{1}, 'Cell-TRACKTR')               || ...
                     isCPSAM || isSAM31);

    if isInstanceSeg
        localDropChannelIfPresent(roiobj, ['results_' char(outputName)]);

        for c = 1:numel(classif.classes)
            chname      = ['results_' char(outputName) '_' classif.classes{c}];
            rgb         = [1 1 1];
            intensity   = [0 0 0];
            indexedFlag = 1;
            ensureResultChannel(roiobj, chname, rgb, intensity, indexedFlag, nY, nX, nF);
        end

        if isCPSAM && localClassiWantsProbabilityOutput(classif)
            chNameProba = [char(outputName) '_cellprob'];
            pixproba = findChannelID(roiobj, chNameProba);
            if isempty(pixproba)
                matrix = zeros(nY, nX, 1, nF, 'single');
                roiobj.addChannel(matrix, chNameProba, [1 0 1], [1 1 1]); % magenta continuous
                pixproba = size(roiobj.image,3);
            end
            enforceResultChannelDisplay(roiobj, pixproba, [1 0 1], [1 1 1], false);
        elseif isCPSAM
            localDropChannelIfPresent(roiobj, 'results');
            localDropChannelIfPresent(roiobj, ['results_' char(outputName)]);
            localDropChannelIfPresent(roiobj, [char(outputName) '_cellprob']);
            for c = 1:numel(classif.classes)
                localDropChannelIfPresent(roiobj, ['prob_' char(outputName) '_' classif.classes{c}]);
            end
        end

        return;
    end

    % --- Not instance segmentation -> follow outputType logic
    outType = '';
    if isprop(classif,'outputType') && ~isempty(classif.outputType)
        outType = classif.outputType;
    end

    switch outType
        case {'proba',''}
            for c = 1:numel(classif.classes)
                chname = ['prob_' char(outputName) '_' classif.classes{c}];
                rgb    = [1 1 1];

                intensity   = [1 1 1];
                indexedFlag = 0;

                if numel(classif.description) >= 3 && strcmp(classif.description{3}, 'Yolov11')
                    intensity   = [0 0 0];
                    indexedFlag = 1;
                end

                ensureResultChannel(roiobj, chname, rgb, intensity, indexedFlag, nY, nX, nF);
            end

        otherwise
            chname = ['results_' char(outputName)];
            rgb    = [1 1 1];

            if strcmp(classif.description{1}, 'Image pixel regression')
                intensity   = [1 1 1];
                indexedFlag = 0;
            else
                intensity   = [0 0 0];
                indexedFlag = 1;
            end

            ensureResultChannel(roiobj, chname, rgb, intensity, indexedFlag, nY, nX, nF);
    end
end


function localDropChannelIfPresent(roiobj, channelName)
try
    if ~isempty(findChannelID(roiobj, channelName))
        roiobj.removeChannel(channelName);
    end
catch ME
    warning('classifyData:DropProbabilityChannelFailed', ...
        'Could not drop stale probability channel "%s": %s', channelName, ME.message);
end
end

function ensureResultChannel(roiobj, chname, rgb, intensity, indexedFlag, nY, nX, nF)
    pixid = findChannelID(roiobj, chname);

    if isempty(pixid)
        matrix = uint16(zeros(nY, nX, 1, nF));
        roiobj.addChannel(matrix, chname, rgb, intensity);
        pixid = size(roiobj.image,3);
    else
        roiobj.image(:,:,pixid,:) = uint16(zeros(nY, nX, 1, nF));
    end
    enforceResultChannelDisplay(roiobj, pixid, rgb, intensity, indexedFlag);
end

function enforceResultChannelDisplay(roiobj, pixid, rgb, intensity, indexedFlag)
    if isempty(pixid) || ~isprop(roiobj,'channelid') || isempty(roiobj.channelid)
        return;
    end

    selectid = roiobj.channelid(pixid(1));

    if ~isfield(roiobj.display,'indexed') || isempty(roiobj.display.indexed)
        roiobj.display.indexed = zeros(0,1);
    end

    [roiobj.display.rgb, roiobj.display.intensity, roiobj.display.indexed] = ...
        ensureDisplayRows(roiobj.display.rgb, roiobj.display.intensity, roiobj.display.indexed, selectid);

    roiobj.display = localEnsureDisplayScalarField(roiobj.display, 'selectedchannel', 1, selectid);
    roiobj.display = localEnsureDisplayScalarField(roiobj.display, 'contour', 0, selectid);
    roiobj.display = localEnsureDisplayScalarField(roiobj.display, 'alpha', 1, selectid);
    roiobj.display = localEnsureDisplayScalarField(roiobj.display, 'width', 0, selectid);

    roiobj.display.rgb(selectid,:)           = rgb;
    roiobj.display.intensity(selectid,:)     = intensity;
    roiobj.display.indexed(selectid,1)       = logical(indexedFlag);
    roiobj.display.selectedchannel(selectid) = true;

    if indexedFlag
        roiobj.display.contour(selectid) = 1;
        roiobj.display.alpha(selectid) = 0.35;
        roiobj.display.width(selectid) = 1.5;
    else
        roiobj.display.contour(selectid) = 0;
        roiobj.display.alpha(selectid) = 1;
        roiobj.display.width(selectid) = 0;
    end
end

function [rgbTab, intTab, indexedTab] = ensureDisplayRows(rgbTab, intTab, indexedTab, idx)
    if isempty(rgbTab),     rgbTab     = ones(0,3); end
    if isempty(intTab),     intTab     = ones(0,3); end
    if isempty(indexedTab), indexedTab = zeros(0,1); end

    need = max(0, idx - size(rgbTab,1));
    if need > 0
        rgbTab(end+1:idx, :)     = 1;
        intTab(end+1:idx, :)     = 0;
        indexedTab(end+1:idx, 1) = 0;
    end
end


% ========================================================================
% ROI management + saving
%   NEW: apply outputName to dataseries.groupid (NO HEURISTICS)
% ========================================================================
function ROIManagement(roiobj, data, image, outputName, classiobj, cachePolicyLocal, hadImageBefore, hadDataBefore, saveMode, ctx)

    % --- Only re-group classification outputs that belong to this classifier ---
    if nargin >= 5 && ~isempty(outputName) && isa(data,'dataseries')
        data = remapOnlyClassifierDataseries(data, classiobj, outputName);
    end
    if nargin < 6 || isempty(cachePolicyLocal)
        cachePolicyLocal = 'auto';
    end
    if nargin < 7, hadImageBefore = false; end
    if nargin < 8, hadDataBefore = false; end
    if nargin < 9 || isempty(saveMode), saveMode = 'immediate'; end
    if nargin < 10 || isempty(ctx), ctx = struct(); end

    hadDataOutput = ~isempty(data);
    hadImageOutput = ~isempty(image);
    if hadDataOutput
        dataCache = data;
    else
        dataCache = roiobj.data;
    end
    if hadImageOutput
        imageCache = image;
    else
        imageCache = roiobj.image;
    end
    roiobj.data  = dataCache;
    roiobj.image = imageCache;
    localNormalizeIndexedResultChannels(roiobj);
    lineageDataChanged = maybeApplyPostClassifierLineageLocal(roiobj, classiobj, outputName, ctx);
    if lineageDataChanged
        dataCache = roiobj.data;
    end

    if roiobj.linkedReadOnly
        channels = localClassifierImageOutputChannels(roiobj, outputName, classiobj);
        saveLinkedClassifierOutput(roiobj,ctx,channels,outputName);
        applyRoiCacheRetentionLocal(roiobj,imageCache,dataCache,hadImageBefore,hadDataBefore);
        return;
    end

    if shouldDeferSaveLocal(saveMode)
        imageSaveChannels = {};
        if hadImageOutput
            imageSaveChannels = localClassifierImageOutputChannels(roiobj, outputName, classiobj);
        end
        markDeferredDirtyLocal(roiobj, hadDataOutput, hadImageOutput, imageSaveChannels);
        disp('[DEBUG] ROIManagement: defer save requested, ROI kept in memory.');
        return;
    end

    if hadImageOutput
        try
            disp(['[DEBUG] ROIManagement: calling roi.save for ROI ' num2str(roiobj.id)]);
        catch
            disp('[DEBUG] ROIManagement: calling roi.save (id unavailable)');
        end
        imageSaveChannels = localClassifierImageOutputChannels(roiobj, outputName, classiobj);
        if ~isempty(imageSaveChannels) && localRoiH5Exists(roiobj)
            try
                disp(['[DEBUG] ROIManagement: saving classifier output channels only: ' strjoin(imageSaveChannels, ', ')]);
            catch
            end
            if lineageDataChanged
                roiobj.data = dataCache;
                roiobj.save('data');
                roiobj.image = imageCache;
            end
            roiobj.save(imageSaveChannels);
        else
            roiobj.save;   % sauvegarde tout
        end
        flushAfterSave = shouldFlushRoiCacheAfterClassifierOutput(classiobj, cachePolicyLocal);
        [keepImage, keepData] = resolveRoiCacheRetentionLocal( ...
            cachePolicyLocal, hadImageBefore, hadDataBefore, flushAfterSave);
        applyRoiCacheRetentionLocal(roiobj, imageCache, dataCache, keepImage, keepData);
        if flushAfterSave
            disp('[DEBUG] ROIManagement: roi.save done, classifier output cache flushed for HDF5 reload.');
        elseif keepImage || keepData
            disp(sprintf('[DEBUG] ROIManagement: roi.save done, cache retained (image=%d, data=%d).', ...
                keepImage, keepData));
        else
            disp('[DEBUG] ROIManagement: roi.save done, transient cache released.');
        end
    else
        try
            disp(['[DEBUG] ROIManagement: calling roi.save(''data'') for ROI ' num2str(roiobj.id)]);
        catch
            disp('[DEBUG] ROIManagement: calling roi.save(''data'') (id unavailable)');
        end
        roiobj.save('data');  % seulement les metadonnees
        flushAfterSave = shouldFlushRoiCacheAfterClassifierOutput(classiobj, cachePolicyLocal);
        [keepImage, keepData] = resolveRoiCacheRetentionLocal( ...
            cachePolicyLocal, hadImageBefore, hadDataBefore, flushAfterSave);
        applyRoiCacheRetentionLocal(roiobj, imageCache, dataCache, keepImage, keepData);
        disp(sprintf('[DEBUG] ROIManagement: roi.save(''data'') done, cache retained (image=%d, data=%d).', ...
            keepImage, keepData));
    end
end

function applyAndPersistClassifierPatch(roiobj, patch, ctx, outputName, classiobj, cachePolicyLocal, hadImageBefore, hadDataBefore, saveMode)
    if nargin < 6 || isempty(cachePolicyLocal)
        cachePolicyLocal = 'auto';
    end
    if nargin < 7, hadImageBefore = false; end
    if nargin < 8, hadDataBefore = false; end
    if nargin < 9 || isempty(saveMode), saveMode = 'immediate'; end

    imageCache = roiobj.image;
    dataCacheBefore = roiobj.data;
    roiApplyPatch(roiobj, patch, ctx);
    lineageDataChanged = maybeApplyPostClassifierLineageLocal(roiobj, classiobj, outputName, ctx);
    dataCacheAfter = roiobj.data;

    patchDataChanged = patchHasDataseries(patch);
    hasDataPatch = patchDataChanged || lineageDataChanged;
    hasImagePatch = patchHasImageWrite(patch);
    expectedOutput = char(string(outputName));

    if patchDataChanged && ~roiHasDataseries(roiobj, expectedOutput)
        error('classifyData:MissingPatchOutput', ...
            'Classifier patch did not create expected dataseries "%s" for ROI "%s".', ...
            expectedOutput, safeRoiIdLocal(roiobj));
    end

    if roiobj.linkedReadOnly
        saveLinkedClassifierOutput(roiobj,ctx,patchImageChannels(patch),expectedOutput);
        applyRoiCacheRetentionLocal(roiobj,imageCache,dataCacheBefore,hadImageBefore,hadDataBefore);
        return;
    end

    if shouldDeferSaveLocal(saveMode)
        if ~hasImagePatch && ~hasDataPatch
            error('classifyData:EmptyPatchOutput', ...
                'Classifier patch contained no image or dataseries output for ROI "%s".', ...
                safeRoiIdLocal(roiobj));
        end
        channelsToSave = {};
        if hasImagePatch
            channelsToSave = patchImageChannels(patch);
        end
        markDeferredDirtyLocal(roiobj, hasDataPatch, hasImagePatch, channelsToSave);
        disp('[DEBUG] classifyData: defer save requested, classifier patch kept in memory.');
        return;
    end

    if hasImagePatch
        channelsToSave = patchImageChannels(patch);
        if ~isempty(channelsToSave) && localRoiH5Exists(roiobj)
            if lineageDataChanged
                roiobj.data = dataCacheAfter;
                roiobj.save('data');
                roiobj.image = imageCache;
            end
            roiobj.save(channelsToSave);
        else
            roiobj.save;
        end
    elseif hasDataPatch
        roiobj.save('data');
    else
        error('classifyData:EmptyPatchOutput', ...
            'Classifier patch contained no image or dataseries output for ROI "%s".', ...
            safeRoiIdLocal(roiobj));
    end

    flushAfterSave = shouldFlushRoiCacheAfterClassifierOutput(classiobj, cachePolicyLocal);
    [keepImage, keepData] = resolveRoiCacheRetentionLocal( ...
        cachePolicyLocal, hadImageBefore, hadDataBefore, flushAfterSave);
    applyRoiCacheRetentionLocal(roiobj, imageCache, dataCacheAfter, keepImage, keepData);
end

function saveLinkedClassifierOutput(source,ctx,channels,outputName)
    assert(isfield(ctx,'io') && isfield(ctx.io,'linkedClassifierResults'), ...
        'classifyData:LinkedOutputPath','Linked ROI predictions need a run output folder.');
    folder = ctx.io.linkedClassifierResults;
    if ~isfolder(folder), mkdir(folder); end
    output = roi(source.id,source.value);
    output.path = folder;
    for name = reshape(channels,1,[])
        planes = source.findChannelID(name{1});
        channel = find(strcmp(source.display.channel,name{1}),1);
        output.addChannel(source.image(:,:,planes,:),name{1}, ...
            source.display.rgb(channel,:),source.display.intensity(channel,:));
    end
    if ~isempty(source.data)
        output.data = source.data(strcmp({source.data.groupid},outputName));
    end
    assert(~isempty(output.image) || ~isempty(output.data),'classifyData:LinkedOutputEmpty', ...
        'Classifier did not identify predictions to save for ROI %s.',source.id);
    assert(output.save([],false),'classifyData:LinkedOutputSave', ...
        'Could not save predictions for ROI %s in %s.',source.id,folder);
    fprintf('[classifier] Saved predictions for %s in %s\n',source.id,folder);
end

function changed = maybeApplyPostClassifierLineageLocal(roiobj, classiobj, outputName, ctx)
    changed = false;
    if ~localIsSam31Classifier(classiobj)
        return;
    end
    if ~localClassifierBoolParam(classiobj, ctx, {'inferBudPairing','runBudPairing','enableBudPairing'}, true)
        return;
    end
    try
        report = sam31.applyBudPairing(roiobj, classiobj, 'OutputName', outputName, 'Ctx', ctx);
        if isstruct(report) && isfield(report, 'changed')
            changed = logical(report.changed);
        end
        if isstruct(report) && isfield(report, 'reason') && ~strcmp(char(string(report.reason)), 'disabled')
            try
                fprintf('[SAM31 bud pairing] ROI %s: %s, events=%d, assigned=%d\n', ...
                    safeRoiIdLocal(roiobj), char(string(report.reason)), ...
                    localStructNumber(report, 'nEvents', 0), ...
                    localStructNumber(report, 'nAssignedToMotherOf', 0));
            catch
            end
        end
    catch ME
        warning('classifyData:SAM31BudPairingFailed', ...
            'SAM31 bud-mother pairing failed for ROI "%s": %s', ...
            safeRoiIdLocal(roiobj), ME.message);
    end
end

function tf = localIsSam31Classifier(classiobj)
    tf = false;
    try
        if isprop(classiobj, 'classifierPkg') && strcmpi(char(string(classiobj.classifierPkg)), 'sam31')
            tf = true;
            return;
        end
    catch
    end
    try
        if isprop(classiobj, 'classifyFun')
            fun = char(string(classiobj.classifyFun));
            tf = contains(lower(fun), 'sam31.classify');
        end
    catch
        tf = false;
    end
end

function value = localStructNumber(s, fieldName, fallback)
    value = fallback;
    try
        if isstruct(s) && isfield(s, fieldName)
            value = double(s.(fieldName));
        end
    catch
        value = fallback;
    end
end

function tf = localClassifierBoolParam(classiobj, ctx, names, defaultValue)
    tf = defaultValue;
    sources = {};
    try
        if isstruct(ctx) && isfield(ctx, 'params') && isstruct(ctx.params)
            sources{end+1} = ctx.params; %#ok<AGROW>
        end
    catch
    end
    try
        if isprop(classiobj, 'runProfiles') && isstruct(classiobj.runProfiles) && ...
                isfield(classiobj.runProfiles, 'classify') && ...
                isfield(classiobj.runProfiles.classify, 'params') && ...
                isstruct(classiobj.runProfiles.classify.params)
            sources{end+1} = classiobj.runProfiles.classify.params; %#ok<AGROW>
        end
    catch
    end
    for s = 1:numel(sources)
        src = sources{s};
        fields = fieldnames(src);
        for n = 1:numel(names)
            hit = find(strcmpi(fields, names{n}), 1, 'first');
            if ~isempty(hit)
                tf = localValueToBool(src.(fields{hit}), defaultValue);
                return;
            end
        end
    end
end

function tf = localValueToBool(value, defaultValue)
    tf = defaultValue;
    try
        if islogical(value)
            tf = logical(value(1));
        elseif isnumeric(value)
            tf = value(1) ~= 0;
        elseif ischar(value) || (isstring(value) && isscalar(value))
            txt = lower(strtrim(char(string(value))));
            if any(strcmp(txt, {'1','true','yes','on','oui'}))
                tf = true;
            elseif any(strcmp(txt, {'0','false','no','off','non'}))
                tf = false;
            end
        end
    catch
        tf = defaultValue;
    end
end

function tf = patchHasDataseries(patch)
    tf = false;
    try
        if isfield(patch,'roi')
            patch = patch.roi;
        end
        tf = isfield(patch,'dataseries') && isfield(patch.dataseries,'upsert') && ~isempty(patch.dataseries.upsert);
    catch
        tf = false;
    end
end

function tf = patchHasPersistableOutput(patch)
    tf = patchHasDataseries(patch) || patchHasImageWrite(patch);
end

function tf = patchHasImageWrite(patch)
    tf = false;
    try
        if isfield(patch,'roi')
            patch = patch.roi;
        end
        tf = isfield(patch,'image') && isfield(patch.image,'write') && ~isempty(patch.image.write);
    catch
        tf = false;
    end
end

function channels = patchImageChannels(patch)
    channels = {};
    try
        if isfield(patch,'roi')
            patch = patch.roi;
        end
        if ~isfield(patch,'image') || ~isfield(patch.image,'write')
            return;
        end
        writes = patch.image.write;
        if isstruct(writes), writes = num2cell(writes); end
        for iWrite = 1:numel(writes)
            w = writes{iWrite};
            if isfield(w,'channel') && (ischar(w.channel) || isstring(w.channel))
                channels{end+1} = char(string(w.channel)); %#ok<AGROW>
            end
        end
        channels = unique(channels, 'stable');
    catch
        channels = {};
    end
end

function tf = roiHasDataseries(roiobj, groupid)
    tf = false;
    if isempty(groupid)
        return;
    end
    try
        if isempty(roiobj.data)
            return;
        end
        tf = any(arrayfun(@(ds) isprop(ds,'groupid') && strcmp(char(string(ds.groupid)), groupid), roiobj.data));
    catch
        tf = false;
    end
end

function roiId = safeRoiIdLocal(roiobj)
    roiId = '<unknown>';
    try
        roiId = char(string(roiobj.id));
    catch
    end
end

function localNormalizeIndexedResultChannels(roiobj)
try
    if ~isprop(roiobj,'display') || isempty(roiobj.display) || ~isstruct(roiobj.display)
        return;
    end
    if ~isfield(roiobj.display,'channel') || isempty(roiobj.display.channel)
        return;
    end

    nLog = numel(roiobj.display.channel);
    if ~isfield(roiobj.display,'indexed') || isempty(roiobj.display.indexed)
        roiobj.display.indexed = zeros(1, nLog);
    elseif numel(roiobj.display.indexed) < nLog
        roiobj.display.indexed(end+1:nLog) = 0;
    end

    if ~isfield(roiobj.display,'intensity') || isempty(roiobj.display.intensity)
        roiobj.display.intensity = ones(nLog, 3);
    elseif size(roiobj.display.intensity,1) < nLog
        roiobj.display.intensity(end+1:nLog,:) = 1;
    end

    if ~isfield(roiobj.display,'alpha') || isempty(roiobj.display.alpha)
        roiobj.display.alpha = ones(1, nLog);
    elseif numel(roiobj.display.alpha) < nLog
        roiobj.display.alpha(end+1:nLog) = 1;
    end

    if ~isfield(roiobj.display,'width') || isempty(roiobj.display.width)
        roiobj.display.width = ones(1, nLog);
    elseif numel(roiobj.display.width) < nLog
        roiobj.display.width(end+1:nLog) = 1;
    end

    if ~isfield(roiobj.display,'contour') || isempty(roiobj.display.contour)
        roiobj.display.contour = zeros(1, nLog);
    elseif numel(roiobj.display.contour) < nLog
        roiobj.display.contour(end+1:nLog) = 0;
    end

    for iLog = 1:nLog
        chName = lower(string(roiobj.display.channel{iLog}));
        isMaskLike = startsWith(chName, "results_") || contains(chName, "mask") || contains(chName, "track");
        if ~isMaskLike
            continue;
        end
        roiobj.display.intensity(iLog,:) = [0 0 0];
        roiobj.display.indexed(iLog) = 1;
        roiobj.display.contour(iLog) = 1;
        if roiobj.display.alpha(iLog) <= 0 || roiobj.display.alpha(iLog) > 0.5
            roiobj.display.alpha(iLog) = 0.35;
        end
        if roiobj.display.width(iLog) <= 0
            roiobj.display.width(iLog) = 1.5;
        end
    end
catch
end
end

function displayStruct = localEnsureDisplayScalarField(displayStruct, fieldName, defaultValue, idx)
if ~isfield(displayStruct, fieldName) || isempty(displayStruct.(fieldName))
    displayStruct.(fieldName) = repmat(defaultValue, 1, idx);
else
    value = displayStruct.(fieldName);
    value = value(:).';
    if numel(value) < idx
        value(end+1:idx) = defaultValue;
    end
    displayStruct.(fieldName) = value;
end
end

function channels = localClassifierImageOutputChannels(roiobj, outputName, classiobj)
channels = {};
try
    if nargin < 2 || strlength(strtrim(string(outputName))) == 0
        if nargin >= 3 && isprop(classiobj,'strid')
            outputName = string(classiobj.strid);
        else
            return;
        end
    end
    outputName = char(strtrim(string(outputName)));
    if isempty(outputName) || ~isprop(roiobj,'display') || ~isstruct(roiobj.display) ...
            || ~isfield(roiobj.display,'channel') || isempty(roiobj.display.channel)
        return;
    end

    names = roiobj.display.channel;
    if isstring(names), names = cellstr(names); end
    if ischar(names), names = {names}; end

    prefixes = {['results_' outputName '_']};
    exactNames = {['results_' outputName]};
    if localClassiWantsProbabilityOutput(classiobj)
        prefixes{end+1} = ['prob_' outputName '_']; %#ok<AGROW>
        exactNames{end+1} = [outputName '_cellprob']; %#ok<AGROW>
    end

    keep = false(1, numel(names));
    for iName = 1:numel(names)
        nm = char(string(names{iName}));
        keep(iName) = any(strcmpi(nm, exactNames));
        for iPrefix = 1:numel(prefixes)
            keep(iName) = keep(iName) || startsWith(nm, prefixes{iPrefix}, 'IgnoreCase', true);
        end
    end
    channels = names(keep);
catch
    channels = {};
end
end

function tf = localClassiWantsProbabilityOutput(classif)
tf = false;
try
    if ~(isprop(classif,'outputType') && ~isempty(classif.outputType))
        return;
    end
    outType = lower(strtrim(char(string(classif.outputType))));
    outType = strrep(outType, 'probability', 'proba');
    tf = any(strcmp(outType, {'proba','both'}));
catch
    tf = false;
end
end

function tf = localRoiH5Exists(roiobj)
tf = false;
try
    if ~isprop(roiobj,'path') || isempty(roiobj.path) || ~isprop(roiobj,'id') || isempty(roiobj.id)
        return;
    end
    tf = exist(fullfile(roiobj.path, ['im_' char(string(roiobj.id)) '.h5']), 'file') == 2;
catch
    tf = false;
end
end

function [keepImage, keepData] = resolveRoiCacheRetentionLocal(policy, hadImageBefore, hadDataBefore, forceFlush)
    if nargin < 4, forceFlush = false; end
    if forceFlush
        keepImage = false;
        keepData = false;
        return;
    end

    switch lower(char(string(policy)))
        case 'memory'
            keepImage = true;
            keepData = true;
        case 'auto'
            % Image and dataseries caches are independent. In particular,
            % preloaded dataseries must never retain an image that was loaded
            % only for the current ROI classification.
            keepImage = logical(hadImageBefore);
            keepData = logical(hadDataBefore);
        otherwise
            keepImage = false;
            keepData = false;
    end
end

function applyRoiCacheRetentionLocal(roiobj, imageCache, dataCache, keepImage, keepData)
    if keepImage
        roiobj.image = imageCache;
    else
        roiobj.image = [];
    end

    if keepData
        roiobj.data = dataCache;
    else
        roiobj.data = dataseries.empty;
    end
end

function tf = hasMaterializedRoiDataLocal(dataCache)
    tf = false;
    if isempty(dataCache)
        return;
    end
    if ~isa(dataCache, 'dataseries')
        tf = true;
        return;
    end

    try
        dataCache = dataCache(isvalid(dataCache));
    catch
    end
    for iData = 1:numel(dataCache)
        try
            hasGroup = ~isempty(dataCache(iData).groupid);
            hasTable = istable(dataCache(iData).data) && width(dataCache(iData).data) > 0;
            if hasGroup || hasTable
                tf = true;
                return;
            end
        catch
        end
    end
end

function tf = shouldFlushRoiCacheAfterClassifierOutput(classiobj, cachePolicyLocal)
    tf = false;
    policy = char(string(cachePolicyLocal));
    if strcmpi(policy, 'memory')
        return;
    end
    try
        tf = localIsInstanceSegmentationClassifier(classiobj);
    catch
        tf = false;
    end
end

function tf = localIsInstanceSegmentationClassifier(classiobj)
    tf = false;
    try
        if isprop(classiobj,'classifierPkg')
            pkg = char(string(classiobj.classifierPkg));
            if any(strcmpi(pkg, {'sam31','cellposesam','trackastra'}))
                tf = true;
                return;
            end
        end
    catch
    end
    try
        if isprop(classiobj,'classifyFun')
            fun = lower(char(string(classiobj.classifyFun)));
            if contains(fun, 'sam31.classify') || contains(fun, 'cellposesam.classify') || ...
                    contains(fun, 'trackastra.classify') || contains(fun, 'classifycpsamfun')
                tf = true;
                return;
            end
        end
    catch
    end
    try
        if isprop(classiobj,'description') && ~isempty(classiobj.description)
            desc = lower(string(classiobj.description));
            tf = any(contains(desc, 'sam31')) || any(contains(desc, 'sam3')) || ...
                any(contains(desc, 'cellpose')) || any(contains(desc, 'yolo instance segmentation')) || ...
                any(contains(desc, 'cell-tracktr'));
        end
    catch
        tf = false;
    end
end

function policy = resolveCachePolicyLocal(classiobj)
    policy = 'auto';
    try
        if isprop(classiobj,'runProfiles') && isstruct(classiobj.runProfiles) && isfield(classiobj.runProfiles,'classify')
            rp = classiobj.runProfiles.classify;
            if isstruct(rp)
                if isfield(rp,'io') && isstruct(rp.io) && isfield(rp.io,'cachePolicy') && ~isempty(rp.io.cachePolicy)
                    policy = lower(char(string(rp.io.cachePolicy)));
                elseif isfield(rp,'store') && isstruct(rp.store) && isfield(rp.store,'cacheMode') && ~isempty(rp.store.cacheMode)
                    policy = lower(char(string(rp.store.cacheMode)));
                elseif isfield(rp,'cachePolicy') && ~isempty(rp.cachePolicy)
                    policy = lower(char(string(rp.cachePolicy)));
                end
            end
        end
    catch
        policy = 'auto';
    end
    if ~any(strcmp(policy, {'auto','memory','disk'}))
        policy = 'auto';
    end
end

function mode = resolveSaveModeLocal(ctxBase, classiobj)
    mode = 'immediate';
    try
        if isstruct(ctxBase) && isfield(ctxBase,'io') && isstruct(ctxBase.io)
            if isfield(ctxBase.io,'deferredSave') && ~isempty(ctxBase.io.deferredSave) && logical(ctxBase.io.deferredSave)
                mode = 'defer';
                return;
            end
            if isfield(ctxBase.io,'saveMode') && ~isempty(ctxBase.io.saveMode)
                mode = normalizeSaveModeLocal(ctxBase.io.saveMode);
                return;
            end
        end
    catch
    end
    try
        if isprop(classiobj,'runProfiles') && isstruct(classiobj.runProfiles) && isfield(classiobj.runProfiles,'classify')
            rp = classiobj.runProfiles.classify;
            if isstruct(rp) && isfield(rp,'io') && isstruct(rp.io)
                if isfield(rp.io,'deferredSave') && ~isempty(rp.io.deferredSave) && logical(rp.io.deferredSave)
                    mode = 'defer';
                    return;
                end
                if isfield(rp.io,'saveMode') && ~isempty(rp.io.saveMode)
                    mode = normalizeSaveModeLocal(rp.io.saveMode);
                end
            end
        end
    catch
        mode = 'immediate';
    end
end

function mode = normalizeSaveModeLocal(mode)
    mode = lower(strtrim(char(string(mode))));
    switch mode
        case {'defer','deferred','roi','roi_final','roi_finalized','final','finalized','memory'}
            mode = 'defer';
        otherwise
            mode = 'immediate';
    end
end

function tf = shouldDeferSaveLocal(mode)
    tf = strcmp(normalizeSaveModeLocal(mode), 'defer');
end

function markDeferredDirtyLocal(roiobj, hasData, hasImage, saveChannels)
    if nargin < 4
        saveChannels = {};
    end
    try
        if ~isstruct(roiobj.results)
            roiobj.results = struct();
        end
        dirty = struct('data', false, 'image', false, 'fullImage', false, 'channels', {{}});
        if isfield(roiobj.results, 'pipelineDeferredDirty') && isstruct(roiobj.results.pipelineDeferredDirty)
            dirty = roiobj.results.pipelineDeferredDirty;
            if ~isfield(dirty,'data'), dirty.data = false; end
            if ~isfield(dirty,'image'), dirty.image = false; end
            if ~isfield(dirty,'fullImage'), dirty.fullImage = false; end
            if ~isfield(dirty,'channels'), dirty.channels = {}; end
        end
        dirty.data = logical(dirty.data || hasData);
        dirty.image = logical(dirty.image || hasImage);
        if hasImage && isempty(saveChannels)
            dirty.fullImage = true;
            dirty.channels = {};
        elseif hasImage && ~dirty.fullImage
            dirty.channels = unique([cellstr(string(dirty.channels(:)))' cellstr(string(saveChannels(:)))'], 'stable');
        end
        roiobj.results.pipelineDeferredDirty = dirty;
    catch
    end
end

function io = buildCacheIoStruct(cachePolicy)
    io = struct('cachePolicy', cachePolicy);
end

function tf = shouldPreloadAuxiliaryClassifierCNNLocal(classifyFun)
tf = false;
try
    fun = lower(strtrim(char(string(classifyFun))));
    tf = contains(fun, 'cnn_lstm') || contains(fun, 'lstm');
catch
    tf = false;
end
end

function [classifierCNN, filePath] = loadAuxiliaryClassifierCNNLocal(classi)
classifierCNN = [];
filePath = '';
try
    filePath = fullfile(char(string(classi.path)), ['netCNN_' char(string(classi.strid)) '.mat']);
    if exist(filePath, 'file') ~= 2
        return;
    end
    S = load(filePath);
    fields = {'classifier','netCNN','net'};
    for i = 1:numel(fields)
        if isfield(S, fields{i}) && ~isempty(S.(fields{i}))
            classifierCNN = S.(fields{i});
            return;
        end
    end
    names = fieldnames(S);
    if ~isempty(names)
        classifierCNN = S.(names{1});
    end
catch
    classifierCNN = [];
end
end

function ctx = buildPipelineClassifyCtx(ctxBase, fra, cha, gpu, classifierStore, classifierCNN, outputName, cachePolicy)
    if nargin < 1 || isempty(ctxBase) || ~isstruct(ctxBase)
        ctx = struct();
    else
        ctx = ctxBase;
    end

    if ~isfield(ctx,'sel') || ~isstruct(ctx.sel)
        ctx.sel = struct();
    end
    ctx.sel.frames = fra;
    ctx.sel.channels = cha;

    if ~isfield(ctx,'io') || ~isstruct(ctx.io)
        ctx.io = buildCacheIoStruct(cachePolicy);
    elseif ~isfield(ctx.io,'cachePolicy') || isempty(ctx.io.cachePolicy)
        ctx.io.cachePolicy = cachePolicy;
    end

    if ~isfield(ctx,'store') || ~isstruct(ctx.store)
        ctx.store = struct('cacheMode', cachePolicy);
    elseif ~isfield(ctx.store,'cacheMode') || isempty(ctx.store.cacheMode)
        ctx.store.cacheMode = cachePolicy;
    end

    if ~isfield(ctx,'exec') || ~isstruct(ctx.exec)
        ctx.exec = struct();
    end
    ctx.exec.gpu = gpu;
    ctx.exec.classifier = classifierStore;
    ctx.exec.classifierCNN = classifierCNN;
    ctx.exec.classifierProvided = ~isempty(classifierStore);
    ctx.exec.classifierCNNProvided = ~isempty(classifierCNN);

    if ~isfield(ctx,'names') || ~isstruct(ctx.names)
        ctx.names = struct();
    end
    ctx.names.outputName = char(outputName);
end

function out = remapOnlyClassifierDataseries(in, classiobj, outputName)
% Keep all existing dataseries unchanged EXCEPT those corresponding to
% this classifier's outputs (historically groupid == classiobj.strid).
%
% Behavior:
% - If outputName == classiobj.strid -> no change
% - Else:
%   - For each dataseries whose groupid == classiobj.strid:
%       -> copy it (new dataseries handle) and set groupid = outputName
%   - Remove any existing dataseries already having groupid == outputName
%     (to avoid duplicates), then append the copied ones.

    out = in;

    old = char(string(classiobj.strid));
    new = char(string(outputName));

    if isempty(new) || strcmp(new, old)
        return
    end

    % indices of "classifier outputs" to remap
    gid = arrayfun(@(d) char(string(d.groupid)), out, 'UniformOutput', false);
    isOld = strcmp(gid, old);

    if ~any(isOld)
        return
    end

    % remove already-present "new" outputs (avoid duplicates)
    isNew = strcmp(gid, new);
    out(isNew) = [];

    % copy only the old outputs and retag them
    oldSeries = in(isOld);
    newSeries = repmat(dataseries, size(oldSeries));
    for k = 1:numel(oldSeries)
        % deep-ish copy: new handle, same content
        newSeries(k) = oldSeries(k).copyData();
        newSeries(k).groupid = new;
    end

    % append
    out = [out(:).' newSeries(:).'];
end


function data = applyGroupIdToDataseries(data, outputName)
% Apply dataseries.groupid = outputName
% Works for:
% - dataseries array
% - cell arrays containing dataseries
% - structs/tables that contain dataseries fields (optional support)

    on = char(string(outputName));

    % direct dataseries array
    if isa(data, 'dataseries')
        for k = 1:numel(data)
            data(k).groupid = on;
        end
        return
    end

    % cell array container
    if iscell(data)
        for k = 1:numel(data)
            data{k} = applyGroupIdToDataseries(data{k}, outputName);
        end
        return
    end

    % struct container (best-effort but still type-safe)
    if isstruct(data)
        f = fieldnames(data);
        for ii = 1:numel(f)
            try
                v = data.(f{ii});
                if isa(v,'dataseries') || iscell(v) || isstruct(v)
                    data.(f{ii}) = applyGroupIdToDataseries(v, outputName);
                end
            catch
            end
        end
        return
    end

    % table container (best-effort but type-safe)
    if istable(data)
        vn = data.Properties.VariableNames;
        for ii = 1:numel(vn)
            try
                v = data.(vn{ii});
                if isa(v,'dataseries') || iscell(v) || isstruct(v)
                    data.(vn{ii}) = applyGroupIdToDataseries(v, outputName);
                end
            catch
            end
        end
        return
    end
end

function [fun, usesPkg] = resolveClassifyFun(classif)
% Prefer standardized package dispatch if available.
usesPkg = false;
fun = '';

pkg = '';
if isprop(classif,'classifierPkg') && ~isempty(classif.classifierPkg)
    pkg = classif.classifierPkg;
else
    if isprop(classif,'classifyFun') && ~isempty(classif.classifyFun)
        pkg = localInferPkg(classif.classifyFun);
    end
end

if ~isempty(pkg)
    cand = [pkg '.classify'];
    if ~isempty(which(cand))
        fun = cand;
        usesPkg = true;
        return;
    end
end

if isprop(classif,'classifyFun')
    fun = classif.classifyFun;
end
end

function tf = packageRequiresRuntimeClassifierLocal(classif)
% Package classifiers may own their model artifact and not use the legacy
% <classifier-id>.mat network convention.
tf = true;
pkg = '';
try
    if isprop(classif,'classifierPkg') && ~isempty(classif.classifierPkg)
        pkg = char(string(classif.classifierPkg));
    elseif isprop(classif,'classifyFun') && ~isempty(classif.classifyFun)
        pkg = localInferPkg(classif.classifyFun);
    end
catch
    pkg = '';
end
if isempty(pkg), return; end
try
    specFun = str2func([pkg '.executionSpec']);
    spec = specFun(classif);
    if isstruct(spec) && isfield(spec,'requiresRuntimeClassifier') && ...
            ~isempty(spec.requiresRuntimeClassifier)
        tf = logical(spec.requiresRuntimeClassifier);
    end
catch
end
end

function ensureRequiredChannelsLoadedLocal(roiobjLocal, ctx, fallbackChannels)
channels = requiredChannelsFromContextLocal(ctx, fallbackChannels);
if isempty(channels)
    return;
end
if ~strictRequiredChannelsLocal(ctx)
    % Preserve the historical tolerant pipeline behavior. Some pipeline
    % contexts accumulate advisory requiredChannels across nodes; those
    % names must not make every downstream classifier strict.
    channels = filterExistingChannelNamesLocal(roiobjLocal, channels);
    if isempty(channels)
        return;
    end
    try
        roiobjLocal.load('Channel', channels, 'Silent');
    catch ME
        warning('classifyData:RequiredChannelLoadFailed', ...
            'Could not preload required ROI channel(s) %s for ROI "%s": %s', ...
            strjoin(channels, ', '), safeRoiIdLocal(roiobjLocal), ME.message);
    end
    return;
end

% A pipeline mutation refresh deliberately keeps a compact image cache and
% may load only the newly produced channel.  findChannelID consequently
% answers whether a channel is addressable in that cache, not whether the
% channel exists in the ROI HDF5 file.  Do not filter required names through
% findChannelID before asking roi.load to resolve them from disk.
channelsToLoad = channels(~cellfun( ...
    @(name) isChannelLoadedInMemoryLocal(roiobjLocal, name), channels));
if ~isempty(channelsToLoad)
    try
        roiobjLocal.load('Channel', channelsToLoad, ...
            'Data', false, 'Silent');
    catch ME
        error('classifyData:RequiredChannelLoadFailed', ...
            ['Could not load required ROI channel(s) %s for ROI "%s": ' ...
             '%s'], strjoin(channelsToLoad, ', '), ...
            safeRoiIdLocal(roiobjLocal), ME.message);
    end
end

missing = channels(~cellfun( ...
    @(name) isChannelLoadedInMemoryLocal(roiobjLocal, name), channels));
if ~isempty(missing)
    error('classifyData:RequiredChannelUnavailable', ...
        ['Required ROI channel(s) %s are not addressable after loading ' ...
         'ROI "%s".'], strjoin(missing, ', '), ...
        safeRoiIdLocal(roiobjLocal));
end
end

function tf = strictRequiredChannelsLocal(ctx)
tf = false;
try
    tf = isstruct(ctx) && isfield(ctx, 'io') && isstruct(ctx.io) && ...
        isfield(ctx.io, 'strictRequiredChannels') && ...
        isscalar(ctx.io.strictRequiredChannels) && ...
        logical(ctx.io.strictRequiredChannels);
catch
    tf = false;
end
end

function tf = isChannelLoadedInMemoryLocal(roiobjLocal, channelName)
tf = false;
try
    if isempty(channelName) || isempty(roiobjLocal.image)
        return;
    end
    indices = roiobjLocal.findChannelID(char(string(channelName)), 'exact');
    tf = ~isempty(indices) && all(indices >= 1) && ...
        all(indices <= size(roiobjLocal.image, 3));
catch
    tf = false;
end
end

function loadRoiImageForClassificationLocal(roiobjLocal, ctx, fallbackChannels)
requiredChannels = requiredChannelsFromContextLocal(ctx, fallbackChannels);
requiredChannels = filterExistingChannelNamesLocal(roiobjLocal, requiredChannels);

if isempty(requiredChannels)
    roiobjLocal.load;
    return;
end

try
    roiobjLocal.load('Channel', requiredChannels, 'Silent');
catch ME
    warning('classifyData:RequiredChannelLoadFailed', ...
        'Could not load required ROI channel(s) %s for ROI "%s": %s. Falling back to full ROI load.', ...
        strjoin(requiredChannels, ', '), safeRoiIdLocal(roiobjLocal), ME.message);
    roiobjLocal.load;
end
end

function channels = requiredChannelsFromContextLocal(ctx, fallbackChannels)
if nargin < 2
    fallbackChannels = {};
end
channels = {};
try
    if isstruct(ctx) && isfield(ctx, 'io') && isstruct(ctx.io) && ...
            isfield(ctx.io, 'requiredChannels') && ~isempty(ctx.io.requiredChannels)
        channels = normalizeChannelListLocal(ctx.io.requiredChannels);
    end
catch
    channels = {};
end
if isempty(channels)
    channels = normalizeChannelListLocal(fallbackChannels);
end
end

function channels = channelForRoiLocal(channelArg, idx)
channels = {};
try
    if isempty(channelArg)
        return;
    end
    if iscell(channelArg) && numel(channelArg) >= idx
        channels = channelArg{idx};
    else
        channels = channelArg;
    end
catch
    channels = {};
end
end

function channels = normalizeChannelListLocal(value)
channels = {};
if isempty(value)
    return;
end
if ischar(value)
    s = strtrim(value);
    if isempty(s) || startsWith(s, '<') || any(strcmpi(s, {'none','auto','n/a','<all>'}))
        return;
    end
    channels = {s};
    return;
end
if isstring(value)
    vals = cellstr(value(:));
    for i = 1:numel(vals)
        s = strtrim(char(vals{i}));
        if isempty(s) || startsWith(s, '<') || any(strcmpi(s, {'none','auto','n/a','<all>'}))
            continue;
        end
        channels{end+1} = s; %#ok<AGROW>
    end
    channels = unique(channels(~cellfun(@isempty, channels)), 'stable');
    return;
end
if iscell(value)
    for i = 1:numel(value)
        channels = [channels normalizeChannelListLocal(value{i})]; %#ok<AGROW>
    end
    channels = unique(channels(~cellfun(@isempty, channels)), 'stable');
    return;
end
vals = cellstr(string(value(:)));
for i = 1:numel(vals)
    s = strtrim(char(string(vals{i})));
    if isempty(s) || startsWith(s, '<') || any(strcmpi(s, {'none','auto','n/a','<all>'}))
        continue;
    end
    channels{end+1} = s; %#ok<AGROW>
end
channels = unique(channels(~cellfun(@isempty, channels)), 'stable');
end

function channels = filterExistingChannelNamesLocal(roiobjLocal, channels)
channels = normalizeChannelListLocal(channels);
if isempty(channels)
    return;
end
keep = true(size(channels));
for i = 1:numel(channels)
    try
        keep(i) = ~isempty(roiobjLocal.findChannelID(channels{i}));
    catch
        keep(i) = false;
    end
end
channels = channels(keep);
end

function channels = resolveClassificationChannelsLocal(roiobjLocal, classiobjLocal, channels)
requested = normalizeChannelListLocal(channels);
existing = filterExistingChannelNamesLocal(roiobjLocal, requested);
if ~isempty(existing)
    if numel(existing) == 1
        channels = existing{1};
    else
        channels = existing;
    end
    return;
end

if ~isempty(requested)
    warning('classifyData:InvalidInputChannel', ...
        'Requested input channel(s) %s not found for ROI "%s"; using classifier input channel(s).', ...
        strjoin(requested, ', '), safeRoiIdLocal(roiobjLocal));
end

try
    fallback = classiobjLocal.getInputChannels();
catch
    fallback = classiobjLocal.channelName;
end
fallback = filterExistingChannelNamesLocal(roiobjLocal, fallback);
if numel(fallback) == 1
    channels = fallback{1};
else
    channels = fallback;
end
end

function ensureChannelIndicesAddressableLocal(roiobjLocal, channels)
if isempty(roiobjLocal.image)
    return;
end
channelNames = normalizeChannelListLocal(channels);
if isempty(channelNames)
    return;
end
try
    pix = [];
    for i = 1:numel(channelNames)
        pix = [pix roiobjLocal.findChannelID(channelNames{i})]; %#ok<AGROW>
    end
    pix = pix(~isnan(pix) & pix > 0);
    if isempty(pix)
        return;
    end
    if max(pix) > size(roiobjLocal.image, 3)
        disp(['[DEBUG] classifyData: ROI ' safeRoiIdLocal(roiobjLocal) ...
            ' has partially loaded channels but classifier needs global channel indices -> reloading full ROI']);
        roiobjLocal.load('Silent');
    end
catch ME
    warning('classifyData:ChannelAddressabilityCheckFailed', ...
        'Could not verify loaded channel indices for ROI "%s": %s', ...
        safeRoiIdLocal(roiobjLocal), ME.message);
end
end

function pkg = localInferPkg(funSpec)
pkg = '';
f = funSpec;
if isa(f,'function_handle'), f = func2str(f); end
if isstring(f), f = char(f); end
dot = strfind(f, '.');
if ~isempty(dot)
    pkg = f(1:dot(1)-1);
    return;
end

if any(strcmp(f, {'trainImageLSTMNetFun','classifyImageLSTMNetFun'}))
    pkg = 'cnn_lstm';
    elseif any(strcmp(f, {'trainImageGoogleNetFun','classifyImageGoogleNetFun'}))
        pkg = 'cnn';
    elseif any(strcmp(f, {'trainCPSAMFun','classifyCPSAMFun'}))
        pkg = 'cellposesam';
    end
end
