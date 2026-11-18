function out = format(classif, rois, ctx)
% cellposesam.format  Build a Cellpose/CellposeSAM training set framebank.

if nargin < 3 || isempty(ctx)
    ctx = struct();
end

out = cellposesam.utils.outInitSafe('cellposesam.format');
out.refs.trainingScope = classifierBinding.trainingScopeSpec(classif);

if nargin < 2 || isempty(rois)
    try
        if isprop(classif,'dataset') && isstruct(classif.dataset) && ...
                isfield(classif.dataset,'split') && isfield(classif.dataset.split,'train') && ...
                ~isempty(classif.dataset.split.train)
            rois = classif.dataset.split.train;
        else
            rois = classif.trainingset;
        end
    catch
        rois = classif.trainingset;
    end
end

foldername = 'trainingdataset';
if isfield(ctx,'params') && isstruct(ctx.params) && isfield(ctx.params,'foldername')
    foldername = ctx.params.foldername;
end

frames = [];
if isfield(ctx, 'sel') && isstruct(ctx.sel) && isfield(ctx.sel, 'frames')
    frames = ctx.sel.frames;
elseif isfield(ctx, 'params') && isstruct(ctx.params) && isfield(ctx.params, 'Frames')
    frames = ctx.params.Frames;
elseif isfield(ctx, 'params') && isstruct(ctx.params) && isfield(ctx.params, 'frames')
    frames = ctx.params.frames;
end

% Export only the intersection of reviewed frames, classifier bounds, and
% any caller-provided frame selection.
frames = annotationManager.reviewedFramesForClassifier( ...
    classif, rois, 'Frames', frames);

[output, skippedInputChannelRois, roiFrameSummary, maxTrainImages, ...
    eligibleFrameCountBeforeCap, objectCount] = formatPixelTrainingSetCPSAMInternal( ...
    foldername, classif, rois, [], 'Frames', frames);

out.status = "OK";
out.metrics.outputCount = output;
out.metrics.outputUnit = 'image-bank frames';
out.metrics.objectCount = objectCount;
out.metrics.checkedInputChannelRoiCount = numel(rois);
out.metrics.skippedInputChannelRois = skippedInputChannelRois;
out.metrics.requiredInputChannel = localChannelLabel(classif.channelName);
out.metrics.roiFrameSummary = roiFrameSummary;
out.metrics.maxTrainImages = maxTrainImages;
out.metrics.eligibleFrameCountBeforeCap = eligibleFrameCountBeforeCap;
end

function [output, skippedInputChannelRois, roiFrameSummary, ...
        MaxTrainImages, eligibleFrameCountBeforeCap, objectCount] = ...
        formatPixelTrainingSetCPSAMInternal( ...
        foldername, classif, trainrois, valrois, varargin)
% formatPixelTrainingSetCPSAM  Build a Cellpose/CellposeSAM training set
% stocké dans un framebank HDF5 au lieu d'images individuelles.
%
% HDF5 structure (dans classif.path/<strid>_framebank*.h5) :
%   /images      : uint8  [Hmax Wmax C N], padded copies (C = 1 ou 3)
%   /masks       : uint16 [Hmax Wmax N], padded copies (0 = background)
%   /original_size : int32 [2 N]      ([height; width] before padding)
%   /pad_offset    : int32 [2 N]      ([top; left], zero based)
%   /split       : uint8  [N 1]
%                  0 = test (hold-out, jamais utilisé pour le training)
%                  1 = train
%                  2 = val (validation interne pour CellposeSAM)
%   /roi_id      : int32  [N 1]       (ID de ROI dans classif.roi)
%   /frame_idx   : int32  [N 1]       (index de frame dans la ROI)
%
% Parameters
%   foldername : ignoré (compatibilité)
%   classif    : classification project object
%   trainrois  : indices de ROI pour split train
%   valrois    : ignoré ici (on ne met que les trainROIs dans le framebank)
%
% Returns
%   output     : nombre de frames exportées (N)

output = 0;
objectCount = 0;
skippedInputChannelRois = struct('roiIndex', {}, 'roiId', {}, ...
    'requiredChannel', {}, 'missingChannels', {}, 'availableChannels', {});
summaryTemplate = struct( ...
    'roiIndex', 0, ...
    'roiId', '', ...
    'inputChannelAvailable', false, ...
    'missingInputChannels', '', ...
    'reviewedInScopeFrameCount', 0, ...
    'passedMaskFilterFrameCount', 0, ...
    'excludedByMaskFilterFrameCount', 0, ...
    'eligibleBeforeGlobalCap', 0, ...
    'excludedByNegativeSamplingFrameCount', 0, ...
    'keptAfterGlobalCapFrameCount', 0, ...
    'exportedFrameCount', 0, ...
    'exportedFrameIndices', zeros(1, 0));
roiFrameSummary = repmat(summaryTemplate, 0, 1);
MaxTrainImages = 0;
eligibleFrameCountBeforeCap = 0;
warning('off','all');  %#ok<WNOFF>

p = inputParser;
p.addParameter('Frames', [], @(x) isempty(x) || isnumeric(x) || islogical(x) || ischar(x) || isstring(x) || iscell(x) || isstruct(x));
p.parse(varargin{:});
framesSpec = p.Results.Frames;

% -------------------------------------------------------------------------
% 1) Chemin de base du framebank (pourra être modifié plus bas)
% -------------------------------------------------------------------------

base = classif.path;  % dossier de la classif
annotationSpec = annotationManager.specForClassifier(classif);
groundTruthId = annotationSpec.classifierId;
fnameBase    = sprintf('%s_framebank.h5', classif.strid);
framebankPath = fullfile(base, fnameBase);  % pourra devenir *_framebank_001.h5, etc.

% -------------------------------------------------------------------------
% 2) Seuils depuis classif.trainingParam (optionnel)
% -------------------------------------------------------------------------

min_train_masks  = 0;
min_train_pixels = 0;

tp = [];
try
    if (isprop(classif, 'trainingParam') || isfield(classif, 'trainingParam')) ...
            && ~isempty(classif.trainingParam)
        tp = classif.trainingParam;
        if isfield(tp, 'min_train_masks')  && ~isempty(tp.min_train_masks)
            min_train_masks = max(0, round(double(tp.min_train_masks)));
        end
        if isfield(tp, 'min_train_pixels') && ~isempty(tp.min_train_pixels)
            min_train_pixels = tp.min_train_pixels;
        end
    end
catch
end

fprintf('Using thresholds: min_train_masks = %d, min_train_pixels = %d\n', ...
    min_train_masks, min_train_pixels);

% -------------------------------------------------------------------------
% Paramètres de training / formatage (MaxTrainImages, Seed, NegDownsampleTrainRatio)
% -------------------------------------------------------------------------
MaxTrainImages          = 0;   % 0 = pas de limite (utilise toutes les frames)
Seed                    = [];
NegDownsampleTrainRatio = 0;   % 0 = pas de downsampling spécifique des négatifs
ValFraction             = 0;   % fraction interne val pour CPSAM

try
    if ~isempty(tp)
        if isfield(tp, 'MaxTrainImages') && ~isempty(tp.MaxTrainImages)
            MaxTrainImages = tp.MaxTrainImages;
            if isempty(MaxTrainImages) || MaxTrainImages <= 0
                MaxTrainImages = 0;  % normalisation
            end
        end
        if isfield(tp, 'Seed') && ~isempty(tp.Seed)
            Seed = tp.Seed;
        end
        if isfield(tp, 'NegDownsampleTrainRatio') && ~isempty(tp.NegDownsampleTrainRatio)
            NegDownsampleTrainRatio = tp.NegDownsampleTrainRatio;
            if isempty(NegDownsampleTrainRatio) || NegDownsampleTrainRatio <= 0
                NegDownsampleTrainRatio = 0;
            end
        end
        if isfield(tp,'CPSAM_ValFraction') && ~isempty(tp.CPSAM_ValFraction)
            ValFraction = tp.CPSAM_ValFraction;
        end

        % On va interpréter CPSAM_ValFraction comme fraction de VAL **et** de TEST
        % Exemple : CPSAM_ValFraction = 0.2  ->  60% train, 20% val, 20% test
        if isempty(ValFraction)
            ValFraction = 0;
        end
        % On évite d'avoir 2*ValFraction >= 1
        if ValFraction < 0
            ValFraction = 0;
        elseif ValFraction >= 0.5
            warning('CPSAM_ValFraction=%.3f >= 0.5, clamp to 0.25 (train≈50%%, val≈25%%, test≈25%%).', ValFraction);
            ValFraction = 0.25;
        end


    end
catch
end

if MaxTrainImages > 0
    fprintf('MaxTrainImages set to %d (frames will be randomly subsampled if more are available).\n', MaxTrainImages);
else
    fprintf('MaxTrainImages not set or <= 0: using all available frames.\n');
end

% -------------------------------------------------------------------------
% 3) Paramètres généraux
% -------------------------------------------------------------------------

channel = classif.channelName;
channelLabel = localChannelLabel(channel);
cltmp   = classif.roi;

% On ne prend QUE les trainROIs dans le framebank (le "val" Python
% sera géré en interne via ValFraction, uniquement parmi ces frames).
all_rois = trainrois(:).';
roiFrameSummary = repmat(summaryTemplate, numel(all_rois), 1);

fprintf('Scanning ROIs to build frame index...\n');

idx_roi   = [];
idx_frame = [];
idx_split = [];   % 1 = train (CPSAM split sera géré plus tard)
H = [];
W = [];
C = 0;
excludedCount = 0;
hasMaskVec = false(0,1);   % logical vide
idx_height = zeros(0,1,'int32');
idx_width  = zeros(0,1,'int32');

% -------------------------------------------------------------------------
% 4) 1ère passe : H, W, C, frames gardées
% -------------------------------------------------------------------------

for ii = 1:numel(all_rois)
    roi_id = all_rois(ii);
    fprintf('  [scan] ROI %d...\n', roi_id);

    roiName = '';
    try
        roiName = char(string(cltmp(roi_id).id));
    catch
    end
    if isempty(roiName)
        roiName = sprintf('ROI_%d', roi_id);
    end
    roiFrameSummary(ii).roiIndex = roi_id;
    roiFrameSummary(ii).roiId = roiName;

    cltmp(roi_id).load;
    im = cltmp(roi_id).image;  % H x W x C x T

    T = size(im, 4);
    frameList = normalizeTrainingFrameSelection(framesSpec, T, ...
        'RoiId', roi_id, 'RoiPosition', ii);
    roiFrameSummary(ii).reviewedInScopeFrameCount = numel(frameList);

    [pix, missingInputChannels] = localResolveInputChannels( ...
        cltmp(roi_id), channel);
    if ~isempty(missingInputChannels)
        roiFrameSummary(ii).missingInputChannels = ...
            strjoin(missingInputChannels, ', ');
        warning('No channel found for "%s" in ROI %d, skipping.', channelLabel, roi_id);
        skippedInputChannelRois(end+1,1) = struct( ...
            'roiIndex', roi_id, ...
            'roiId', roiName, ...
            'requiredChannel', channelLabel, ...
            'missingChannels', strjoin(missingInputChannels, ', '), ...
            'availableChannels', localAvailableChannelNames(cltmp(roi_id))); %#ok<AGROW>
        cltmp(roi_id).clear;
        continue;
    end
    roiFrameSummary(ii).inputChannelAvailable = true;

    Hloc = size(im, 1);
    Wloc = size(im, 2);

    % H/W describe only the padded export canvas; cltmp itself is untouched.
    if isempty(H)
        H = Hloc; W = Wloc;
    else
        H = max(H, Hloc);
        W = max(W, Wloc);
    end

    splitFlag = uint8(1);   % tout ce qu'on met dans le framebank = "train" (au sens global)

    for jj = frameList
        instMask    = zeros(Hloc, Wloc, 'uint16');
        instCounter = uint16(0);

        for kk = 1:numel(classif.classes)
            chName = [groundTruthId '_' classif.classes{kk}];
            cc     = cltmp(roi_id).findChannelID(chName);
            if isempty(cc), continue; end

            lab   = cltmp(roi_id).image(:, :, cc, jj);
            lab   = uint32(lab);
            maxId = max(lab(:));
            if maxId < 1, continue; end

            for id = 1:maxId
                pixz = (lab == id);
                if any(pixz(:))
                    instCounter = instCounter + 1;
                    writeIdx    = pixz & instMask == 0;
                    instMask(writeIdx) = instCounter;
                end
            end
        end

        n_masks  = double(max(instMask(:)));
        n_pixels = nnz(instMask);

        if n_masks == 0 || n_masks < min_train_masks || n_pixels < min_train_pixels
            excludedCount = excludedCount + 1;
            roiFrameSummary(ii).excludedByMaskFilterFrameCount = ...
                roiFrameSummary(ii).excludedByMaskFilterFrameCount + 1;
            fprintf('  [exclude] %s (id=%d), frame %d: masks=%d, pixels=%d\n', ...
                roiName, roi_id, jj, n_masks, n_pixels);
            continue;
        end

        if numel(pix) >= 3
            Cframe = 3;
        else
            Cframe = 1;
        end
        C = max(C, Cframe);
        idx_height(end+1,1) = int32(Hloc);
        idx_width(end+1,1)  = int32(Wloc);

        idx_roi(end+1,1)    = int32(roi_id);    %#ok<AGROW>
        idx_frame(end+1,1)  = int32(jj);        %#ok<AGROW>
        idx_split(end+1,1)  = splitFlag;        %#ok<AGROW>
        hasMaskVec(end+1,1) = (n_masks > 0);    %#ok<AGROW>  % true = positif (au moins un masque)
        roiFrameSummary(ii).passedMaskFilterFrameCount = ...
            roiFrameSummary(ii).passedMaskFilterFrameCount + 1;
    end

    cltmp(roi_id).clear;
end

fprintf('Excluded %d frames not satisfying criteria (min_train_masks=%d, min_train_pixels=%d).\n', ...
    excludedCount, min_train_masks, min_train_pixels);

% -------------------------------------------------------------------------
% 4a) Sous-échantillonnage des frames négatives (train uniquement, ici tout est train)
% -------------------------------------------------------------------------

Ntotal = numel(idx_roi);

if Ntotal == 0
    eligibleFrameCountBeforeCap = 0;
    warning('formatPixelTrainingSetCPSAM:Empty', ...
        'No frames with instances found after filtering. Nothing written.');
    warning('on','all');
    return;
end

if NegDownsampleTrainRatio > 0
    if numel(hasMaskVec) ~= Ntotal
        warning('Inconsistent hasMaskVec size (%d) vs Ntotal (%d). Skipping negative downsampling.', ...
            numel(hasMaskVec), Ntotal);
    else
        posIdx = find(hasMaskVec);      % frames avec au moins un masque
        negIdx = find(~hasMaskVec);     % frames sans masque

        nPos = numel(posIdx);
        nNeg = numel(negIdx);

        if nPos == 0
            fprintf('[NegDownsample] No positive frames found (nPos=0). Negative downsampling is skipped.\n');
        elseif nNeg == 0
            fprintf('[NegDownsample] No negative frames, nothing to downsample.\n');
        else
            maxNegTrain = min(nNeg, floor(NegDownsampleTrainRatio * nPos));

            if maxNegTrain < nNeg
                if ~isempty(Seed) && isnumeric(Seed) && isscalar(Seed)
                    rng(Seed);
                end
                permNeg      = randperm(nNeg, maxNegTrain);
                keepNegIdx   = negIdx(permNeg);
            else
                keepNegIdx   = negIdx;
            end

            keepPosIdx = posIdx;                  % on garde tous les positifs
            idxKeep    = [keepPosIdx; keepNegIdx];
            idxKeep    = idxKeep(randperm(numel(idxKeep)));

            % Filtrer tous les vecteurs
            idx_roi    = idx_roi(idxKeep);
            idx_frame  = idx_frame(idxKeep);
            idx_split  = idx_split(idxKeep);      % restera tout à 1
            idx_height = idx_height(idxKeep);
            idx_width  = idx_width(idxKeep);
            hasMaskVec = hasMaskVec(idxKeep);

            Ntotal = numel(idx_roi);

            fprintf(['Negative downsampling: kept %d positive and %d negative frames ' ...
                '(requested ratio <= %.2f, effective ratio = %.2f).\n'], ...
                numel(keepPosIdx), numel(keepNegIdx), ...
                NegDownsampleTrainRatio, ...
                numel(keepNegIdx)/max(1,numel(keepPosIdx)));
        end
    end
end

% Count the per-ROI pool presented to MaxTrainImages. This is after the
% reviewed-frame, input-channel, GT-mask, and negative-sampling filters.
eligibleFrameCountBeforeCap = Ntotal;
for iRoi = 1:numel(roiFrameSummary)
    roiId = int32(roiFrameSummary(iRoi).roiIndex);
    roiFrameSummary(iRoi).eligibleBeforeGlobalCap = sum(idx_roi == roiId);
    roiFrameSummary(iRoi).excludedByNegativeSamplingFrameCount = max(0, ...
        roiFrameSummary(iRoi).passedMaskFilterFrameCount - ...
        roiFrameSummary(iRoi).eligibleBeforeGlobalCap);
end

fprintf('DEBUG: after NegDownsample, train=%d (pos=%d, neg=%d), val=%d.\n', ...
    sum(idx_split==1), ...
    sum(idx_split==1 & hasMaskVec), ...
    sum(idx_split==1 & ~hasMaskVec), ...
    sum(idx_split==2));


% -------------------------------------------------------------------------
% 4b) Sous-échantillonnage global en fonction de MaxTrainImages
%     (ratio final contrôlé par NegDownsampleTrainRatio si >0)
% -------------------------------------------------------------------------

if MaxTrainImages > 0 && MaxTrainImages < Ntotal
    if ~isempty(Seed) && isnumeric(Seed) && isscalar(Seed)
        rng(Seed);
    end

    posAll = find(hasMaskVec);
    negAll = find(~hasMaskVec);

    nPosAll = numel(posAll);
    nNegAll = numel(negAll);

    if nPosAll == 0
        warning('No positive frames at all, cannot balance dataset. Random subsampling only.');
        idxKeep = randperm(Ntotal, MaxTrainImages);

    else
        if NegDownsampleTrainRatio > 0
            % --- Mode "contrôle du ratio" ---
            R = NegDownsampleTrainRatio;   % ratio neg/pos souhaité au max
            % fraction théorique de positifs = 1 / (1+R)
            fracPos = 1 / (1 + R);
        else
            % --- Mode "pas de rebalance global" ---
            % On garde le ratio tel qu'il est dans le pool courant
            fracPos = nPosAll / max(1, (nPosAll + nNegAll));
        end

        % nombre cible de positifs dans le framebank final
        targetPos = min(nPosAll, max(1, round(MaxTrainImages * fracPos)));
        targetNeg = MaxTrainImages - targetPos;

        % on ne peut pas dépasser les négatifs disponibles
        targetNeg = min(nNegAll, max(0, targetNeg));

        % si on n'atteint pas MaxTrainImages, on complète au mieux
        if targetPos + targetNeg < MaxTrainImages
            deficit  = MaxTrainImages - (targetPos + targetNeg);
            % essayer de compléter d'abord avec des positifs, puis négatifs
            extraPos = min(deficit, nPosAll - targetPos);
            targetPos = targetPos + extraPos;
            deficit   = MaxTrainImages - (targetPos + targetNeg);
            extraNeg  = min(deficit, nNegAll - targetNeg);
            targetNeg = targetNeg + extraNeg;
        end

        % tirage aléatoire
        permPos = randperm(nPosAll, targetPos);
        permNeg = randperm(nNegAll, targetNeg);

        idxKeep = [posAll(permPos); negAll(permNeg)];
        idxKeep = idxKeep(randperm(numel(idxKeep)));  % mélange
    end

    % appliquer
    idx_roi    = idx_roi(idxKeep);
    idx_frame  = idx_frame(idxKeep);
    idx_split  = idx_split(idxKeep);      % tout = 1 (train)
    idx_height = idx_height(idxKeep);
    idx_width  = idx_width(idxKeep);
    hasMaskVec = hasMaskVec(idxKeep);

    N = numel(idx_roi);

    nPosFinal = sum(hasMaskVec);
    nNegFinal = sum(~hasMaskVec);

    fprintf(['GLOBAL subsampling %d/%d (MaxTrainImages) -> ' ...
        '%d frames total, %d pos, %d neg (%.1f%%%% pos, ratio neg/pos=%.2f)\n'], ...
        N, Ntotal, N, nPosFinal, nNegFinal, ...
        100*nPosFinal/max(1,N), nNegFinal/max(1,nPosFinal));
else
    if MaxTrainImages > 0 && MaxTrainImages >= Ntotal
        fprintf('MaxTrainImages (%d) >= available frames (%d): using all frames.\n', ...
            MaxTrainImages, Ntotal);
    end
    N = Ntotal;
end

for iRoi = 1:numel(roiFrameSummary)
    roiId = int32(roiFrameSummary(iRoi).roiIndex);
    roiFrameSummary(iRoi).keptAfterGlobalCapFrameCount = sum(idx_roi == roiId);
end


% -------------------------------------------------------------------------
% 4c) Split global train / val / test (pour CellposeSAM)
%     /split :
%       0 = test (hold-out, jamais utilisé pour le training)
%       1 = train
%       2 = val
%
%     On utilise CPSAM_ValFraction comme fraction de VAL et de TEST :
%       f_val   = ValFraction
%       f_test  = ValFraction
%       f_train = 1 - 2*ValFraction
% -------------------------------------------------------------------------

idx_split = uint8(zeros(N,1));  % initialement tout en "test" (0)

if ValFraction <= 0
    % Pas de val/test : tout en train
    idx_split(:) = uint8(1);
    nTrain = N;
    nVal   = 0;
    nTest  = 0;
else
    % Fractions théoriques
    f_val   = ValFraction;
    f_test  = ValFraction;
    f_train = 1 - 2*ValFraction;   % ex : 0.6 pour ValFraction=0.2

    if f_train <= 0
        % Sécurité (ne devrait pas arriver car clampé plus haut)
        warning('Computed f_train=%.3f <= 0, using fallback fractions 0.6/0.2/0.2.', f_train);
        f_train = 0.6;
        f_val   = 0.2;
        f_test  = 0.2;
    end

    % Nombres de frames par split (arrondis)
    nVal   = round(f_val   * N);
    nTest  = round(f_test  * N);
    nTrain = N - nVal - nTest;

    % Corrige au cas où les arrondis seraient trop agressifs
    if nTrain < 1
        nTrain = 1;
        remaining = N - nTrain;
        nVal   = floor(remaining/2);
        nTest  = remaining - nVal;
    elseif nVal < 0
        nVal = 0;
        nTest = N - nTrain;
    elseif nTest < 0
        nTest = 0;
        nVal = N - nTrain;
    end

    if nTrain + nVal + nTest ~= N
        % Sécurité finale si un off-by-one traîne
        diffN = N - (nTrain + nVal + nTest);
        nTrain = nTrain + diffN;
    end

    % Tirage aléatoire reproductible pour répartir les indices
    if ~isempty(Seed) && isnumeric(Seed) && isscalar(Seed)
        rng(Seed);
    end
    perm = randperm(N);

    trainIdx = perm(1:nTrain);
    valIdx   = perm(nTrain+1 : nTrain+nVal);
    testIdx  = perm(nTrain+nVal+1 : nTrain+nVal+nTest);

    idx_split(trainIdx) = uint8(1);  % train
    idx_split(valIdx)   = uint8(2);  % val
    idx_split(testIdx)  = uint8(0);  % test
end

nTrain = sum(idx_split == 1);
nVal   = sum(idx_split == 2);
nTest  = sum(idx_split == 0);

fprintf('Global split: %d train, %d val, %d test frames (ValFraction=%.3f -> f_train≈%.3f, f_val≈%.3f, f_test≈%.3f).\n', ...
    nTrain, nVal, nTest, ValFraction, ...
    nTrain/max(1,N), nVal/max(1,N), nTest/max(1,N));

output = N;
fprintf('Final selection: %d frames -> %d train, %d val, %d test (H=%d, W=%d, C=%d).\n', ...
    N, nTrain, nVal, nTest, H, W, C);

pad_top  = int32(floor((double(H) - double(idx_height)) / 2));
pad_left = int32(floor((double(W) - double(idx_width)) / 2));
original_size = [idx_height.'; idx_width.'];
pad_offset    = [pad_top.'; pad_left.'];

% -------------------------------------------------------------------------
% 5) Choix robuste du chemin HDF5 + création des datasets
% -------------------------------------------------------------------------

% Choisir un chemin de framebank "sain":
% - si <strid>_framebank.h5 existe et est supprimable -> on le réutilise
% - s'il est vérolé/verrouillé -> on essaie <strid>_framebank_001.h5, etc.
framebankPath = chooseFramebankPath(framebankPath);

fprintf('Creating framebank HDF5: %s\n', framebankPath);

h5create(framebankPath, '/images',    [H, W, C, N], 'Datatype', 'uint8');
h5create(framebankPath, '/masks',     [H, W,    N], 'Datatype', 'uint16');
h5create(framebankPath, '/split',     [N, 1],       'Datatype', 'uint8');
h5create(framebankPath, '/roi_id',    [N, 1],       'Datatype', 'int32');
h5create(framebankPath, '/frame_idx', [N, 1],       'Datatype', 'int32');
h5create(framebankPath, '/original_size', [2, N],    'Datatype', 'int32');
h5create(framebankPath, '/pad_offset',    [2, N],    'Datatype', 'int32');

h5write(framebankPath, '/split',     idx_split, [1 1], [N 1]);
h5write(framebankPath, '/roi_id',    idx_roi,   [1 1], [N 1]);
h5write(framebankPath, '/frame_idx', idx_frame, [1 1], [N 1]);
h5write(framebankPath, '/original_size', original_size, [1 1], [2 N]);
h5write(framebankPath, '/pad_offset',    pad_offset,    [1 1], [2 N]);

% -------------------------------------------------------------------------
% 6) 2e passe : écriture images / masks
% -------------------------------------------------------------------------

fprintf('Filling framebank with image/mask data...\n');

k     = 0;
cltmp = classif.roi;

for ii = 1:numel(all_rois)
    roi_id = all_rois(ii);
    fprintf('  [write] ROI %d...\n', roi_id);

    cltmp(roi_id).load;
    im  = cltmp(roi_id).image;
    pix = localResolveInputChannels(cltmp(roi_id), channel);
    if isempty(pix)
        cltmp(roi_id).clear;
        continue;
    end

    T = size(im, 4);
    Hloc = size(im, 1);
    Wloc = size(im, 2);

    % Ne garder que les frames sélectionnés pour CE ROI
    mask_roi       = (idx_roi == int32(roi_id));
    frames_for_roi = idx_frame(mask_roi);

    % Si aucun frame de ce ROI n'a été retenu après le sous-échantillonnage,
    % on passe simplement au suivant.
    if isempty(frames_for_roi)
        cltmp(roi_id).clear;
        continue;
    end

    for jj = reshape(frames_for_roi, 1, [])
        % Ne traiter que les frames explicitement retenus à la 1ère passe
        writeIndex = find(idx_roi == int32(roi_id) & idx_frame == int32(jj), 1, 'first');
        if isempty(writeIndex)
            error('formatPixelTrainingSetCPSAM:MissingFrameIndex', ...
                'No framebank index for ROI %d frame %d.', roi_id, jj);
        end
        instMask    = zeros(Hloc, Wloc, 'uint16');
        instCounter = uint16(0);

        for kk = 1:numel(classif.classes)
            chName = [groundTruthId '_' classif.classes{kk}];
            cc     = cltmp(roi_id).findChannelID(chName);
            if isempty(cc), continue; end

            lab   = cltmp(roi_id).image(:, :, cc, jj);
            lab   = uint32(lab);
            maxId = max(lab(:));
            if maxId < 1, continue; end

            for id = 1:maxId
                pixz = (lab == id);
                if any(pixz(:))
                    instCounter = instCounter + 1;
                    writeIdx    = pixz & instMask == 0;
                    instMask(writeIdx) = instCounter;
                    objectCount = objectCount + any(writeIdx(:));
                end
            end
        end

        % --- gestion des frames sans masque ---
        if max(instMask(:)) == 0
            warning('[warn] ROI %d frame %d had empty instMask in 2nd pass, skipping', roi_id, jj);
            continue;
        end

        % ---- image locale ----
        if numel(pix) >= 3
            useCh  = pix(1:3); %#ok<NASGU>
            imgLoc = im(:, :, useCh, jj);
            tmpC   = size(imgLoc,3);
            for c = 1:tmpC
                ch = imgLoc(:, :, c);
                if ~isa(ch, 'uint8')
                    ch = uint8(255 * mat2gray(ch));
                end
                imgLoc(:, :, c) = ch;
            end
        else
            useCh = pix(1); %#ok<NASGU>
            ch    = im(:, :, useCh, jj);
            if ~isa(ch, 'uint8')
                imgLoc = uint8(255 * mat2gray(ch));
            else
                imgLoc = ch;
            end
            imgLoc = reshape(imgLoc, Hloc, Wloc, 1);
        end

        % ---- padded training copy, exactly [H W C] ----
        imgWrite = zeros(H, W, C, 'uint8');

        if size(imgLoc,1) ~= Hloc || size(imgLoc,2) ~= Wloc
            error('Unexpected local image size [%d %d], expected [%d %d].', ...
                size(imgLoc,1), size(imgLoc,2), Hloc, Wloc);
        end

        top  = floor((H - Hloc) / 2);
        left = floor((W - Wloc) / 2);
        rows = top + (1:Hloc);
        cols = left + (1:Wloc);

        if size(imgLoc,3) == C
            imgWrite(rows,cols,:) = imgLoc;
        elseif C == 3 && size(imgLoc,3) == 1
            imgWrite(rows,cols,1) = imgLoc(:,:,1);
            imgWrite(rows,cols,2) = imgLoc(:,:,1);
            imgWrite(rows,cols,3) = imgLoc(:,:,1);
        elseif C == 1 && size(imgLoc,3) == 3
            imgWrite(rows,cols,1) = imgLoc(:,:,1); % on prend le 1er canal
        else
            error('Inconsistent channel configuration: imgLoc has %d channels, C=%d.', ...
                size(imgLoc,3), C);
        end

        if ~isa(instMask, 'uint16')
            instMask = uint16(instMask);
        end
        maskWrite = zeros(H, W, 'uint16');
        maskWrite(rows,cols) = instMask;

        k = k + 1;
        if k > N
            error('formatPixelTrainingSetCPSAM:IndexOverflow', ...
                'Internal indexing bug (k > N).');
        end

        if k == 1
            fprintf('[DEBUG] First imgWrite size: [%d %d %d], H=%d, W=%d, C=%d\n', ...
                size(imgWrite,1), size(imgWrite,2), size(imgWrite,3), H, W, C);
        end

        % /images : [H W C N]
        h5write(framebankPath, '/images', imgWrite, [1 1 1 writeIndex], [H W C 1]);
        % /masks : [H W N]
        h5write(framebankPath, '/masks',  maskWrite, [1 1 writeIndex],  [H W 1]);
        summaryIndex = find([roiFrameSummary.roiIndex] == roi_id, 1, 'first');
        if ~isempty(summaryIndex)
            roiFrameSummary(summaryIndex).exportedFrameCount = ...
                roiFrameSummary(summaryIndex).exportedFrameCount + 1;
            roiFrameSummary(summaryIndex).exportedFrameIndices(end+1) = jj;
        end
    end

    cltmp(roi_id).clear;
end

if k ~= N
    warning('formatPixelTrainingSetCPSAM:CountMismatch', ...
        'Expected %d frames, actually wrote %d.', N, k);
end

output = k;
fprintf('Per-ROI framebank contribution (exported / eligible before MaxTrainImages):\n');
for iRoi = 1:numel(roiFrameSummary)
    item = roiFrameSummary(iRoi);
    fprintf('  %s (ROI %d): %d/%d frames', item.roiId, item.roiIndex, ...
        item.exportedFrameCount, item.eligibleBeforeGlobalCap);
    if ~item.inputChannelAvailable
        fprintf('; missing input channel: %s', item.missingInputChannels);
    elseif item.reviewedInScopeFrameCount > item.passedMaskFilterFrameCount
        fprintf('; %d excluded by GT mask/threshold filters', ...
            item.reviewedInScopeFrameCount - item.passedMaskFilterFrameCount);
    end
    if item.excludedByNegativeSamplingFrameCount > 0
        fprintf('; %d removed by negative-frame sampling', ...
            item.excludedByNegativeSamplingFrameCount);
    end
    if item.eligibleBeforeGlobalCap > item.keptAfterGlobalCapFrameCount
        fprintf('; %d not selected by MaxTrainImages', ...
            item.eligibleBeforeGlobalCap - item.keptAfterGlobalCapFrameCount);
    end
    fprintf('\n');
end

warning('on','all');
fprintf('Exported %d frames to HDF5 framebank:\n  %s\n', output, framebankPath);

fprintf('Exported %d frames to HDF5 framebank:\n  %s\n', output, framebankPath);

% -------------------------------------------------------------------------
% 7) Copie de traçabilité dans un sous-dossier "framebank" avec timestamp
% -------------------------------------------------------------------------
try
    backupDir = fullfile(classif.path, 'framebank');
    if ~exist(backupDir, 'dir')
        mkdir(backupDir);
        fprintf('[INFO] Created framebank backup directory: %s\n', backupDir);
    end

    % Timestamp compact, ex: 20251208_140512
    ts = datestr(now, 'yyyymmdd_HHMMSS');

    % baseName = nom du fichier sans chemin ni extension
    [~, baseName, ext] = fileparts(framebankPath);
    backupName = sprintf('%s_%s%s', baseName, ts, ext);
    backupPath = fullfile(backupDir, backupName);

    copyfile(framebankPath, backupPath);
    fprintf('[INFO] Framebank backup copy saved to: %s\n', backupPath);
catch ME
    warning('[WARN] Could not create framebank backup copy: %s', ME.message);
end

warning('on','all');
fprintf('Exported %d frames to HDF5 framebank:\n  %s\n', output, framebankPath);



% =========================================================================
% === Nested helper functions =============================================
% =========================================================================

    function tf = tryDeleteSafe(fpath)
        % Essaye de supprimer 'fpath' et vérifie qu'il a vraiment disparu.
        % Renvoie true si supprimé ou absent, false si encore présent.
        tf = false;
        if ~exist(fpath, 'file')
            tf = true;    % déjà absent
            return;
        end

        try
            delete(fpath);
        catch
            % delete() a échoué -> fichier suspect
            return;
        end

        % Attente brève (filesystem / cache / NFS)
        for kk = 1:20
            pause(0.05); % 50 ms
            if ~exist(fpath, 'file')
                tf = true;
                return;
            end
        end

        % Toujours présent -> fichier vérolé / fantôme
        tf = false;
    end

    function fbPath = chooseFramebankPath(basePath)
        % Choisit un chemin de framebank "sain" :
        % - teste basePath, puis basePath_001, basePath_002, ...
        % - si un chemin existe et est supprimable -> on le réutilise
        % - si un chemin existe et n'est PAS supprimable -> on le considère vérolé et on passe au suivant
        [folder, baseName, ext] = fileparts(basePath);

        maxTries = 999;
        for kk = 0:maxTries
            if kk == 0
                candidateName = baseName;
            else
                candidateName = sprintf('%s_%03d', baseName, kk);
            end
            candidatePath = fullfile(folder, [candidateName ext]);

            if exist(candidatePath, 'file')
                fprintf('WARNING: candidate framebank exists, trying delete: %s\n', candidatePath);
                if tryDeleteSafe(candidatePath)
                    fprintf('  -> old framebank deleted, reusing path: %s\n', candidatePath);
                    fbPath = candidatePath;
                    return;
                else
                    fprintf('  -> cannot delete (locked/corrupted?), skipping this path.\n');
                    continue;
                end
            else
                fprintf('Using new framebank path: %s\n', candidatePath);
                fbPath = candidatePath;
                return;
            end
        end

        error('formatPixelTrainingSetCPSAM:NoFramebankPath', ...
            'Could not find usable framebank path after %d attempts starting from %s', ...
            maxTries+1, basePath);
    end

end

function label = localChannelLabel(value)
% Convert channel selectors to printable text for formatter diagnostics.
if iscell(value)
    parts = cellfun(@localChannelLabel, value(:).', 'UniformOutput', false);
    parts = parts(~cellfun(@isempty, parts));
    label = strjoin(parts, ', ');
elseif isstring(value)
    label = char(strjoin(value(:).', ', '));
elseif ischar(value)
    label = strjoin(cellstr(value), ', ');
else
    label = char(string(value));
end
end

function [pix, missingNames] = localResolveInputChannels(roiObj, names)
[pix, missingNames] = cellposesam.utils.resolveInputChannels(roiObj, names);
end

function label = localAvailableChannelNames(roiObj)
label = '';
if ~isstruct(roiObj.display) || ~isfield(roiObj.display, 'channel') || ...
        isempty(roiObj.display.channel)
    return;
end

names = cellstr(string(roiObj.display.channel(:)));
aliases = {};
if isfield(roiObj.display, 'channelAlias') && ...
        ~isempty(roiObj.display.channelAlias)
    aliases = cellstr(string(roiObj.display.channelAlias(:)));
end

parts = names;
for iName = 1:numel(names)
    if numel(aliases) >= iName && ~isempty(aliases{iName}) && ...
            ~strcmpi(names{iName}, aliases{iName})
        parts{iName} = sprintf('%s (alias: %s)', names{iName}, aliases{iName});
    end
end
label = strjoin(parts, ', ');
end

