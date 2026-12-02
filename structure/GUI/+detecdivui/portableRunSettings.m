function [settings, overrides, nodes] = portableRunSettings(project, template, draft, source)
% Resolve a portable JSON draft against the current project without running it.
assert(isstruct(draft) && isscalar(draft) && strcmp(draft.schema,'detecdiv.run-draft.v1'), ...
    'detecdivui:PortableVersion','Unsupported portable run draft version.');
assert(~isempty(project.projectId) && strcmp(project.projectId,draft.projectId), ...
    'detecdivui:PortableProject','Open the project this portable draft belongs to.');
settings = detecdivui.RunSetup.defaults();
settings.description = char(string(draft.name));
assert(~isempty(strtrim(settings.description)),'detecdivui:PortableName','The draft needs a name.');
assert(any(strcmp(draft.execution,{'local','local_wsl','hub'})) && ...
    any(strcmp(draft.device,{'module_default','cpu','gpu'})), ...
    'detecdivui:PortableRuntime','Unsupported execution target or device.');
settings.executionTarget = draft.execution;
settings.gpuPolicy = draft.device;
assert(isnumeric(draft.frames) && all(isfinite(draft.frames(:))) && ...
    all(draft.frames(:) >= 1 & draft.frames(:) == fix(draft.frames(:))) && ...
    numel(unique(draft.frames)) == numel(draft.frames), ...
    'detecdivui:PortableFrames','Frames must be distinct positive acquisition indices.');
if ~isempty(draft.frames), settings.frames = mat2str(draft.frames(:)'); end

targets = draft.targets;
assert(isstruct(targets) && ~isempty(targets),'detecdivui:PortableScope','Select at least one FOV.');
fovs = zeros(1,numel(targets)); roiIndices = cell(size(fovs));
for k = 1:numel(targets)
    position = find(strcmp({project.fov.id},targets(k).fovId));
    assert(isscalar(position),'detecdivui:PortableScope','FOV missing or ambiguous: %s.',targets(k).fovId);
    fovs(k) = position;
    names = cellstr(string(targets(k).roiIds));
    for j = 1:numel(names)
        index = find(strcmp({project.fov(position).roi.id},names{j}));
        assert(isscalar(index),'detecdivui:PortableScope','ROI missing or ambiguous in %s: %s.',targets(k).fovId,names{j});
        roiIndices{k}(j) = index;
    end
    assert(numel(unique(roiIndices{k}))==numel(roiIndices{k}), ...
        'detecdivui:PortableScope','An ROI is selected more than once.');
end
assert(numel(unique(fovs))==numel(fovs),'detecdivui:PortableScope','An FOV is selected more than once.');
settings.fovs = mat2str(fovs);
if all(cellfun(@(ids)isequal(sort(ids),sort(roiIndices{1})),roiIndices))
    if ~isempty(roiIndices{1}), settings.rois = mat2str(roiIndices{1}); end
else
    assert(~strcmp(settings.executionTarget,'hub'),'detecdivui:PortableScope', ...
        'This Hub request requires the same ROI indices in each FOV. Use Local execution.');
    groups = cell(size(fovs));
    for k = 1:numel(fovs)
        subset = 'all';
        if ~isempty(roiIndices{k}), subset = strjoin(cellstr(string(roiIndices{k})),','); end
        groups{k} = sprintf('%d / %s',fovs(k),subset);
    end
    settings.rois = strjoin(groups,'; ');
end

overrides = draft.overrides;
if isempty(overrides), overrides = struct('id',{},'params',{}); end
nodes = template.nodes;
nodeIds = string({nodes.id});
assert(all(ismember(string({overrides.id}),nodeIds)) && numel(unique(string({overrides.id})))==numel(overrides) ...
    && all(arrayfun(@(row)isstruct(row.params)&&isscalar(row.params),overrides)), ...
    'detecdivui:PortableOverride','Overrides must use unique pipeline node IDs and JSON objects.');
for row = reshape(overrides,1,[])
    node = nodes(nodeIds==string(row.id));
    keys = fieldnames(row.params);
    assert(all(cellfun(@(key)strcmp(pipelineParamScope(node,key),'run'),keys)), ...
        'detecdivui:PortableOverride','An override in %s changes a template-only parameter.',row.id);
end
refs = draft.classifiers;
if isempty(refs), return; end
assert(numel(unique(string({refs.nodeId})))==numel(refs), ...
    'detecdivui:PortableClassifier','A node cannot reference several classifiers.');
for ref = reshape(refs,1,[])
    index = find(nodeIds==string(ref.nodeId));
    node = nodes(index);
    assert(isscalar(node) && strcmpi(node.type,'classifier') && ...
        (isempty(ref.package) || isempty(node.pkg) || strcmpi(node.pkg,ref.package)), ...
        'detecdivui:PortableClassifier','Classifier reference does not match %s.',ref.nodeId);
    file = java.io.File(char(string(ref.path)));
    if ~file.isAbsolute(), file = java.io.File(fileparts(source),char(string(ref.path))); end
    path = char(file.getCanonicalPath());
    assert(isfile(path) || isfolder(path),'detecdivui:PortableClassifier','Classifier path is missing: %s.',path);
    path = classifierModule.resolveSource(path);
    [folder,name,extension] = fileparts(path);
    if strcmpi(extension,'.json')
        definition = jsondecode(fileread(path));
        assert(strcmp(definition.id,ref.id) && (isempty(ref.package) || strcmpi(definition.package,ref.package)), ...
            'detecdivui:PortableClassifier','Classifier definition does not match %s.',ref.id);
        if strcmpi(name,'classifier'), path = folder; end
    else
        assert(strcmpi([name extension],[ref.id '_classification.mat']), ...
            'detecdivui:PortableClassifier','Classifier snapshot does not match %s.',ref.id);
    end
    nodes(index).params.moduleId = ref.id;
    nodes(index).params.modulePath = path;
end
end
