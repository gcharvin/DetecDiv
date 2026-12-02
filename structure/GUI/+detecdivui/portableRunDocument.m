function draft = portableRunDocument(project, template, ctx, base, settings)
% Serialize common draft settings and keep run overrides outside the template.
targets = struct('fovId',{},'roiIds',{});
for position = reshape(ctx.sel.fovs,1,[])
    fov = project.fov(position);
    indices = ctx.sel.rois;
    if isfield(ctx.sel,'roiTargets')
        indices = ctx.sel.roiTargets(ctx.sel.roiTargets(:,1)==position,2);
    end
    names = NaN; % JSON null selects the whole FOV.
    if ~isempty(indices), names = {fov.roi(indices).id}; end
    targets(end+1) = struct('fovId',fov.id,'roiIds',{names}); %#ok<AGROW>
end
refs = struct('nodeId',{},'id',{},'package',{},'path',{});
for node = reshape(template.nodes,1,[])
    if ~strcmpi(node.type,'classifier') || ~any(strcmp(ctx.run.selectedNodes,node.id)), continue; end
    params = node.params;
    if isfield(params,'moduleVar') && ~isempty(params.moduleVar)
        error('detecdivui:PortableClassifier','Save the classifier referenced by %s to disk before exporting.',node.id);
    end
    if ~isfield(params,'modulePath') || isempty(params.modulePath), continue; end
    file = java.io.File(char(string(params.modulePath)));
    if ~file.isAbsolute(), file = java.io.File(base,char(string(params.modulePath))); end
    path = classifierModule.resolveSource(char(file.getCanonicalPath()));
    [~,name,extension] = fileparts(path);
    if strcmpi(extension,'.json')
        definition = jsondecode(fileread(path));
        id = definition.id;
        package = definition.package;
    else
        assert(endsWith(name,'_classification','IgnoreCase',true),'detecdivui:PortableClassifier', ...
            'Choose an explicit classifier snapshot or JSON definition.');
        id = extractBefore(name,strlength(name)-strlength('_classification')+1);
        package = node.pkg;
    end
    refs(end+1) = struct('nodeId',node.id,'id',id,'package',package,'path',path); %#ok<AGROW>
end
name = strtrim(settings.description);
if isempty(name), name = template.strid; end
draft = struct('schema','detecdiv.run-draft.v1','name',name,'projectId',project.projectId, ...
    'templateDirectory',char(java.io.File(base).getCanonicalPath()),'targets',targets, ...
    'frames',ctx.sel.frames,'execution',settings.executionTarget,'device',settings.gpuPolicy, ...
    'overrides',ctx.run.nodeParams,'classifiers',refs);
end
