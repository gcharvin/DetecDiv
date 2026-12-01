function hLine = score_displayDataPanel(ax, groupIdx, layoutOptions, roiobj)
% Fonction d'affichage d'un panel de données.
% Les données X (frames) sont converties en minutes,
% le titre est affiché en ylabel et un xlabel "Time(min)" est ajouté.
%
% Robustesse:
% - supporte des variables table hétérogènes (numeric + categorical + string)
% - évite les concaténations de table variables incompatibles
% - force des YTick/YTickLabel stables quand la donnée est categorical
% - corrige l'indexation des marqueurs en mode timeoffset

ax.XTickMode = 'manual';
ax.XTickLabelMode = 'manual';

% IMPORTANT: éviter d'hériter des ticks/labels d'un panel précédent
set(ax, 'YTickMode', 'auto', 'YTickLabelMode', 'auto');

timeoffset    = layoutOptions.timeOffset;
framerate     = layoutOptions.framerate;
scalingFactor = layoutOptions.scalingFactor;

dataIndices = layoutOptions.plotidx{groupIdx};
data = roiobj.data(layoutOptions.dataidx{groupIdx});

% --- Extraction robuste de ydata.
% Une variable cellulaire numerique/vectorielle est etendue en une courbe par element.
[ydata, varname, yTickInfo, sourceIndex] = score_extractYData(data.data, dataIndices);
if isempty(sourceIndex) || size(ydata, 2) == 0
    cla(ax);
    hLine = gobjects(0);
    ax.UserData.xlim = 'auto';
    ax.UserData.ylim = 'auto';
    return;
end

groupname = layoutOptions.plotidxgroup{groupIdx};
pix = [];
if isprop(data, 'groupProperties') && ~isempty(data.groupProperties) && size(data.groupProperties, 2) >= 2
    try
        pix = find(matches(string(data.groupProperties(:,1)), string(groupname)), 1, 'first');
    catch
        pix = [];
    end
end
plottype = "Plot";
ybounds = []; xbounds = [];
if ~isempty(pix)
    plottype = string(data.groupProperties{pix,2});
    ybounds = data.groupProperties{pix,4};
    xbounds = data.groupProperties{pix,3};
end
[xBounds, xBoundsAuto] = localParseAxisBounds(xbounds);
[yBounds, yBoundsAuto] = localParseAxisBounds(ybounds);

% --- Axe X (minutes) ---
if timeoffset
    xdata = ((1:size(ydata,1)) - layoutOptions.frames(1)) * framerate;
    keep = xdata >= 0;
    xdata = xdata(keep);
    ydata = ydata(keep, :);
else
    xdata = (1:size(ydata,1)) * framerate;
end

[movieXLim, clipToMovie] = localMovieXLimits(layoutOptions);
if clipToMovie
    keepMovie = xdata >= movieXLim(1) & xdata <= movieXLim(2);
    if any(keepMovie)
        xdata = xdata(keepMovie);
        ydata = ydata(keepMovie, :);
    end
end

% --- Légendes (noms de colonnes) ---
str = cell(1, size(ydata,2));
for i = 1:size(ydata,2)
    labelText = localPlotDisplayName(data, sourceIndex(i), varname{i});
    str{i} = score_wrapDisplayLabel(labelText, 32);
end

if plottype=="Plot"

    % --- Plot lignes ---
    cmap = eval([layoutOptions.dataColormap '(' num2str(size(ydata,2)) ')']);
    ax.ColorOrder = cmap;
    ax.NextPlot = 'add';

    cc = 1;
    hold(ax, 'on');
    hLine = gobjects(1, size(ydata,2));

    for i = 1:size(ydata,2)
        wid = data.plotProperties{sourceIndex(i),5};
        col = data.plotProperties{sourceIndex(i),4};
        rgb = parseRGBstring(col);

        if col=="k" || col=="auto"
            color = cmap(cc,:);
            cc = cc + 1;
        elseif numel(rgb)
            color = rgb;
        else
            color = [0.5 0.5 0.5];
        end

        hLine(i) = plot(ax, xdata, ydata(:,i), 'LineWidth', wid, 'Color', color, 'DisplayName', str{i});
    end

    % --- Marqueurs sur frames (corrige timeoffset) ---
    hLine2 = gobjects(0);
    cc = 1;
    markerSize = max(4, floor(0.6 * layoutOptions.fontSize));

    markerFrames = layoutOptions.frames;
    if isfield(layoutOptions, 'mode') && ~strcmpi(string(layoutOptions.mode), "sequence") && ~isempty(markerFrames)
        markerFrames = markerFrames(1);
    end

    for k = 1:length(markerFrames)
        fIdx = markerFrames(k);

        if timeoffset
            xMarker = (fIdx - layoutOptions.frames(1)) * framerate;
            fRel = fIdx - layoutOptions.frames(1) + 1; % <-- index relatif dans ydata tronqué
        else
            xMarker = fIdx * framerate;
            fRel = fIdx;
        end

        markerIdxInData = [];
        if clipToMovie
            [~, markerIdxInData] = min(abs(xdata - xMarker));
            if isempty(markerIdxInData) || abs(xdata(markerIdxInData) - xMarker) > max(eps, 0.5 * framerate)
                markerIdxInData = [];
            end
        elseif fRel >= 1 && fRel <= size(ydata,1)
            markerIdxInData = fRel;
        end

        if ~isempty(markerIdxInData)
            for j = 1:length(hLine)
                yMarker = ydata(markerIdxInData, j);
                hLine2(cc) = plot(ax, xMarker, yMarker, 'o', ...
                    'MarkerSize', markerSize, ...
                    'MarkerFaceColor', hLine(j).Color, ...
                    'MarkerEdgeColor', hLine(j).Color);
                hLine2(cc).UserData = struct('LinkedLine', hLine(j));
                cc = cc + 1;
            end
        end
    end

    hLine = [hLine(:); hLine2(:)];
    hold(ax, 'off');

    % --- Labels axes ---
    yLabelText = layoutOptions.plotidxgroup{groupIdx};
    ylabel(ax, score_wrapDisplayLabel(yLabelText), ...
        'FontSize', floor(layoutOptions.fontSize), ...
        'FontName', 'Arial', 'Color', layoutOptions.textColor, ...
        'Interpreter', 'none');

    xlabel(ax, 'Time(min)', 'FontName', 'Arial', ...
        'FontSize', floor(layoutOptions.fontSize), ...
        'Color', layoutOptions.textColor);

    % --- Légende ---
    if layoutOptions.legend
        lgd = legend(ax, str);
        set(lgd, 'Color', layoutOptions.background, ...
            'Interpreter', 'none', ...
            'TextColor', layoutOptions.textColor);
    else
        legend(ax, 'off');
    end

    % --- Style axes ---
    set(ax, 'XColor', layoutOptions.textColor, ...
            'YColor', layoutOptions.textColor, ...
            'Box', 'off');
    set(ax, 'Color', layoutOptions.background, ...
            'FontSize', floor(sqrt(scalingFactor)*layoutOptions.fontSize));

    % --- XLim (tracking/auto/bornes) ---
    track = false;
    if layoutOptions.track
        if layoutOptions.mode ~= "Sequence"
            track = true;
        end
    end

    if clipToMovie
        amin = movieXLim(1);
        amax = movieXLim(2);
        ax.UserData.xlim = [amin amax];
    elseif track
        amin = xMarker - layoutOptions.trackWindow * framerate;
        amax = xMarker + layoutOptions.trackWindow * framerate;
        ax.UserData.xlim = [amin amax];
    else
        if xBoundsAuto
            amin = min(xdata);
            if amin>0, amin = 0.95*amin-0.01; else, amin = 1.05*amin-0.01; end

            amax = max(xdata);
            if amax>0, amax = 1.05*amax+0.01; else, amax = 0.95*amax+0.01; end

            ax.UserData.xlim = 'auto';
        else
            amin = xBounds(1); amax = xBounds(2);
            ax.UserData.xlim = [amin amax];
        end
    end
    if amax <= amin, amin = xdata(1)-0.5*framerate; amax = xdata(1)+0.5*framerate; end
    xlim(ax, [amin amax]);

    % --- Y: si on a une référence categorical => ticks/labels stables ---
    if ~isempty(yTickInfo) && ~isempty(yTickInfo.isLabel) && any(yTickInfo.isLabel) && ~isempty(yTickInfo.ticks)
        yticks(ax, yTickInfo.ticks);
        yticklabels(ax, yTickInfo.labels);
        ylim(ax, [min(yTickInfo.ticks)-0.5, max(yTickInfo.ticks)+0.5]);

        set(ax, 'YTickMode', 'manual', 'YTickLabelMode', 'manual');
        ax.UserData.ylim = 'labels';
    else
        % --- YLim normal (numérique) ---
        if yBoundsAuto
            ax.UserData.ylim = 'auto';
        else
            amin = yBounds(1); amax = yBounds(2);
            ylim(ax, [amin amax]);
            ax.UserData.ylim = [amin amax];
        end
    end

    % --- XTicks (joli) ---
    amin = min(xdata);
    if amin>0, amin = 0.95*amin-0.01; else, amin = 1.05*amin-0.01; end

    amax = max(xdata);
    if amax>0, amax = 1.05*amax+0.01; else, amax = 0.95*amax+0.01; end

    xlims = [amin amax];
    ticks = niceTicks(xlims(1), xlims(2), 10);
    set(ax, 'XTick', ticks);

    if groupIdx < layoutOptions.ngroup
        set(ax, 'XTickLabel', []);
    else
        xticklabels = arrayfun(@(x) sprintf('%.0f', x), ticks, 'UniformOutput', false);
        set(ax, 'XTickLabel', xticklabels);
    end

    set(ax, 'box', 'off');
    score_drawMovieEventLines(ax, layoutOptions);

else
    % ===========================
    % ======= TRAJ MODE =========
    % ===========================

    % Y bounds
    if yBoundsAuto
        ax.UserData.ylim = 'auto';
        amin = min(ydata(:));
        amax = max(ydata(:));
    else
        amin = yBounds(1); amax = yBounds(2);
        ax.UserData.ylim = [amin amax];
    end

    hold(ax, 'on');

    [rgbImage, alphaImage, color] = render_ydata_as_image(ydata, amin, amax, layoutOptions, data, sourceIndex);

    hLine = imagesc(ax, xdata, 1:size(rgbImage, 1), rgbImage, 'AlphaData', alphaImage);
    axis(ax, 'normal');

    set(ax, 'XColor', layoutOptions.textColor, 'YColor', layoutOptions.background, 'Box', 'off');
    set(ax, 'Color', layoutOptions.background, 'FontSize', floor(sqrt(scalingFactor)*layoutOptions.fontSize));

    yLabelText = layoutOptions.plotidxgroup{groupIdx};
    ylabel(ax, score_wrapDisplayLabel(yLabelText), ...
        'FontName', 'Arial', 'Color', layoutOptions.textColor, ...
        'Interpreter', 'none', 'FontSize', floor(sqrt(scalingFactor)*layoutOptions.fontSize));

    xlabel(ax, 'Time(min)', 'FontName', 'Arial', ...
        'FontSize', floor(sqrt(scalingFactor)*layoutOptions.fontSize), ...
        'Color', layoutOptions.textColor);

    ylim(ax, [-1, size(rgbImage,1) + 1]);

    if clipToMovie
        amin = movieXLim(1);
        amax = movieXLim(2);
        ax.UserData.xlim = [amin amax];
    elseif xBoundsAuto
        amin = min(xdata);
        if amin>0, amin = 0.95*amin-0.01; else, amin = 1.05*amin-0.01; end

        amax = max(xdata);
        if amax>0, amax = 1.05*amax+0.01; else, amax = 0.95*amax+0.01; end

        ax.UserData.xlim = 'auto';
    else
        amin = xBounds(1); amax = xBounds(2);
        ax.UserData.xlim = [amin amax];
    end

    if amax <= amin, amin = xdata(1)-0.5*framerate; amax = xdata(1)+0.5*framerate; end
    xlim(ax, [amin amax]);

    xlims = get(ax, 'XLim');
    ticks = niceTicks(xlims(1), xlims(2), 5);
    set(ax, 'XTick', ticks);

    if groupIdx < layoutOptions.ngroup
        set(ax, 'XTickLabel', []);
    else
        xticklabels = arrayfun(@(x) sprintf('%.0f', x), ticks, 'UniformOutput', false);
        set(ax, 'XTickLabel', xticklabels);
    end

    axPos = get(ax, 'Position');
    W = 0.28;
    H = min(axPos(4) * 0.85, max(0.08, 0.055 * size(ydata,2)));

    panelLeft   = axPos(1) + axPos(3) - W - 0.01;
    panelBottom = axPos(2) + axPos(4) - H;

    if layoutOptions.legend
        addHorizontalColorbarLegend(ax.Parent.Parent, ydata, color, [panelLeft, panelBottom, W, H], layoutOptions, str);
    end
    score_drawMovieEventLines(ax, layoutOptions);

    hold(ax, 'off');
end

end


% =======================
% ===== Subfunctions =====
% =======================

function label = localPlotDisplayName(data, sourceIdx, fallback)
label = fallback;
try
    if isprop(data, 'plotProperties') && ~isempty(data.plotProperties) && ...
            size(data.plotProperties, 2) >= 2 && sourceIdx <= size(data.plotProperties, 1)
        candidate = data.plotProperties{sourceIdx, 2};
        if strlength(string(candidate)) > 0
            label = char(string(candidate));
            name = data.data.Properties.VariableNames{sourceIdx};
            if startsWith(fallback,[name '_'])
                label = [label fallback(numel(name)+1:end)];
            end
        end
    end
catch
    label = fallback;
end
end

function [bounds, isAuto] = localParseAxisBounds(rawBounds)
bounds = [];
isAuto = true;
try
    if isempty(rawBounds)
        return;
    end

    if isnumeric(rawBounds)
        vals = double(rawBounds(:)');
    else
        txt = strtrim(char(string(rawBounds)));
        if isempty(txt) || strcmpi(txt, 'auto')
            return;
        end
        vals = str2num(strrep(txt, ',', ' ')); %#ok<ST2NM>
    end

    if isnumeric(vals) && numel(vals) >= 2 && all(isfinite(vals(1:2))) && vals(2) > vals(1)
        bounds = vals(1:2);
        isAuto = false;
    end
catch
    bounds = [];
    isAuto = true;
end
end

function [xlims, doClip] = localMovieXLimits(layoutOptions)
xlims = [];
doClip = false;
try
    if ~isfield(layoutOptions, 'mode') || ~strcmpi(string(layoutOptions.mode), "movie") || ...
            ~isfield(layoutOptions, 'frames') || isempty(layoutOptions.frames) || ...
            ~isfield(layoutOptions, 'framerate') || isempty(layoutOptions.framerate)
        return;
    end
    frames = double(layoutOptions.frames(:)');
    framerate = double(layoutOptions.framerate);
    if ~isfinite(framerate) || framerate <= 0 || isempty(frames)
        return;
    end
    if isfield(layoutOptions, 'timeOffset') && layoutOptions.timeOffset
        xlims = [0, (max(frames) - min(frames)) * framerate];
    else
        xlims = [min(frames), max(frames)] * framerate;
    end
    if xlims(2) <= xlims(1)
        xlims(2) = xlims(1) + framerate;
    end
    doClip = all(isfinite(xlims));
catch
    xlims = [];
    doClip = false;
end
end

function rgb = parseRGBstring(str)
rgb = [];
try
    val = str2num(str); %#ok<ST2NM>
    if isnumeric(val) && numel(val) == 3 && all(val >= 0) && all(val <= 1)
        rgb = val;
    end
catch
    rgb = [];
end
end


function [rgbImage_rescaled, alphaImage_rescaled, colorsOrColormap] = render_ydata_as_image(ydata, minVal, maxVal, layoutOptions, data, dataIndices)

num_series = size(ydata, 2);
baseCmap = eval([layoutOptions.dataColormap '(' num2str(num_series) ')']);
cc = 1;

refColor = zeros(num_series, 3);
useCustomColormap = false(num_series,1);

for i = 1:num_series
    if i <= numel(dataIndices)
        colSpec = data.plotProperties{dataIndices(i), 4};
    else
        colSpec = "auto";
    end

    if strcmp(colSpec, "colormap")
        useCustomColormap(i) = true;
        refColor(i,:) = [0 0 0];
    else
        rgbVal = parseRGBstring(colSpec);
        if strcmp(colSpec, "k") || strcmp(colSpec, "auto")
            refColor(i,:) = baseCmap(cc,:);
            cc = cc + 1;
        elseif numel(rgbVal)==3
            refColor(i,:) = rgbVal;
        else
            refColor(i,:) = [0.5 0.5 0.5];
        end
    end
end

if num_series == 1 && (strcmp(data.plotProperties{dataIndices(1), 4}, "k") || strcmp(data.plotProperties{dataIndices(1), 4}, "auto"))
    refColor = eval([layoutOptions.dataColormap '(256)']);
end

bgColor = parseRGBstring(layoutOptions.background);
if isempty(bgColor) || numel(bgColor) ~= 3
    bgColor = [0 0 0];
end

if strcmp(layoutOptions.dataColormap, 'lines')
    uniqueVals = unique(ydata(:));
    if numel(uniqueVals) < 256
        nSteps = numel(uniqueVals);
    else
        nSteps = 256;
    end
else
    nSteps = 256;
end

gradMap = cell(num_series,1);
for i = 1:num_series
    if useCustomColormap(i)
        gradMap{i} = eval([layoutOptions.colormap '(' num2str(nSteps) ')']);
    else
        gradMap{i} = [linspace(bgColor(1), refColor(i,1), nSteps)', ...
                      linspace(bgColor(2), refColor(i,2), nSteps)', ...
                      linspace(bgColor(3), refColor(i,3), nSteps)'];
    end
end

colorsOrColormap = gradMap;

if strcmp(layoutOptions.mode, "Sequence")
    fadeFrame = -1;
else
    fadeFrame = layoutOptions.frames;
end

N = 60;
[Nframes, nb_col] = size(ydata);
rgbImage = zeros(N, Nframes, 3);

ydataNorm = (ydata - minVal) / (maxVal - minVal);
ydataNorm = min(max(ydataNorm, 0), 1);

if nb_col == 1
    grad = gradMap{1};
    idx = round(ydataNorm * (nSteps - 1)) + 1;
    idx = min(max(idx, 1), nSteps);
    for j = 1:Nframes
        rgbImage(:, j, :) = repmat(reshape(grad(idx(j), :), 1, 1, 3), N, 1);
    end
else
    for s = 1:nb_col
        grad = gradMap{s};
        for j = 1:Nframes
            idx = round(ydataNorm(j, s) * (nSteps - 1)) + 1;
            idx = min(max(idx, 1), nSteps);
            colorPixel = grad(idx, :);
            rgbImage(:, j, :) = rgbImage(:, j, :) + repmat(reshape(colorPixel, 1, 1, 3), N, 1);
        end
    end
    rgbImage = min(rgbImage, 1);
end

RGBtop    = [0.1, 0.1, 0.1];
RGBbottom = [0.8, 0.8, 0.8];
RGBtop = reshape(RGBtop, [1, 3]);
RGBbottom = reshape(RGBbottom, [1, 3]);

numCols = size(rgbImage, 2);
nTop    = round(0.25 * N);
nBottom = round(0.25 * N);
nMiddle = N - nTop - nBottom;

newImg = zeros(size(rgbImage));
for r = 1:N
    rowColors = reshape(rgbImage(r, :, :), [numCols, 3]);
    if r <= nTop
        if nTop > 1
            factor = (r - 1) / (nTop - 1);
        else
            factor = 1;
        end
        targetTop = repmat(RGBtop, [numCols, 1]);
        newLine = (1 - factor) * targetTop + factor * rowColors;
    elseif r <= nTop + nMiddle
        newLine = rowColors;
    else
        r_blend = r - (nTop + nMiddle);
        if nBottom > 1
            t = (r_blend - 1) / (nBottom - 1);
        else
            t = 1;
        end
        targetBottom = repmat(RGBbottom, [numCols, 1]);
        newLine = (1 - t) * rowColors + t * targetBottom;
    end
    newImg(r, :, :) = reshape(newLine, [1, numCols, 3]);
end
rgbImage = newImg;

if isempty(fadeFrame) || ~isscalar(fadeFrame) || ~isnumeric(fadeFrame) || fadeFrame < 0
    fadeFrame = Nframes;
end
fadeFrame = max(1, min(round(fadeFrame), Nframes));
alphaVec = ones(1, Nframes);
if fadeFrame <= Nframes
    alphaVec(fadeFrame:end) = 0.2;
end
alphaImage = repmat(alphaVec, N, 1);

Nfinal = size(ydata, 1);
rgbImage_rescaled = imresize(rgbImage, [N, Nfinal], 'nearest');
alphaImage_rescaled = imresize(alphaImage, [N, Nfinal], 'nearest');
end


function axLegend = addHorizontalColorbarLegend(parentFigOrPanel, ydata, cmap, panelPosition, layoutOptions, varName)

minVal = min(ydata(:), [], 'omitnan');
maxVal = max(ydata(:), [], 'omitnan');

numSeries = numel(cmap);
axLegend = cell(1, numSeries);
subH = 1 / numSeries;

for i = 1:numSeries
    subY = 1 - i * subH;
    pos = [ panelPosition(1), ...
            panelPosition(2) + subY * panelPosition(4), ...
            panelPosition(3), ...
            subH * panelPosition(4) ];

    ax = axes('Parent', parentFigOrPanel, ...
              'Units', 'normalized', ...
              'Position', pos, ...
              'Color', layoutOptions.background);

    currentCmap = cmap{i};
    if ~isa(currentCmap, 'double')
        currentCmap = double(currentCmap);
    end

    nColor = size(currentCmap, 1);
    gradientVal = linspace(0, 1, nColor);
    indices = round(gradientVal * (nColor - 1)) + 1;
    legendRGB = ind2rgb(indices, currentCmap);
    legendRGB = reshape(legendRGB, [1, nColor, 3]);

    imagesc(ax, [minVal, maxVal], [0, 1], legendRGB);
    axis(ax, 'normal');
    ylim(ax, [-0.7, 1.65]);

    posInset = pos;
    marginX = 0.1 * pos(3);
    marginY = 0.2 * pos(4);
    posInset(1) = pos(1) + marginX;
    posInset(2) = pos(2) + marginY;
    posInset(3) = pos(3) - 2*marginX;
    posInset(4) = pos(4) - marginY;
    set(ax, 'Position', posInset);

    ax.XColor = layoutOptions.textColor;
    ax.YColor = layoutOptions.textColor;

    set(ax, 'XTick', []);
    set(ax, 'YTick', []);

    labelText = score_wrapDisplayLabel(varName{i}, 26);

    text(ax, 0.5, 0.98, labelText, ...
        'Units', 'normalized', ...
        'Color', layoutOptions.textColor, ...
        'FontWeight', 'bold', ...
        'FontSize', max(6, floor(0.85 * layoutOptions.fontSize)), ...
        'HorizontalAlignment', 'center', ...
        'VerticalAlignment', 'top', ...
        'Interpreter', 'none', ...
        'BackgroundColor', layoutOptions.background, ...
        'Margin', 1);

    text(ax, 0, 0.05, num2str(minVal, '%.1f'), ...
        'Units', 'normalized', ...
        'Color', layoutOptions.textColor, ...
        'FontSize', max(6, floor(0.8 * layoutOptions.fontSize)), ...
        'HorizontalAlignment', 'left', ...
        'VerticalAlignment', 'bottom');

    text(ax, 1, 0.05, num2str(maxVal, '%.1f'), ...
        'Units', 'normalized', ...
        'Color', layoutOptions.textColor, ...
        'FontSize', max(6, floor(0.8 * layoutOptions.fontSize)), ...
        'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'bottom');

    axLegend{i} = ax;
end
end


function ticks = niceTicks(xmin, xmax, nticks)
if xmax <= xmin, ticks = xmin; return; end
range = xmax - xmin;
rawStep = range / (nticks - 1);

mag = 10^floor(log10(rawStep));
niceSteps = [0,1, 2, 5, 10];
step = mag * niceSteps(find(rawStep <= mag * niceSteps, 1));

tmin = floor(xmin / step) * step;
tmax = ceil(xmax / step) * step;

ticks = tmin:step:tmax;
end
