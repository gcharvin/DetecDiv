classdef ProjectRuns
    % Project run metadata and frozen templates; no images or model runtimes.
    methods (Static)
        function runs = cached(project)
            runs = pipelineRun.empty;
            if isempty(project) || ~isfield(project.processing,'pipelineRun'), return; end
            values = project.processing.pipelineRun;
            if isa(values,'pipelineRun'), runs = values(isvalid(values)); end
        end
        function [added,issues] = discover(project)
            added = 0; issues = {};
            if isempty(project) || isempty(project.io.path) || isempty(project.io.file), return; end
            root = fullfile(project.io.path,project.io.file,'pipeline');
            if ~isfolder(root), return; end
            folders = dir(root); folders = folders([folders.isdir] & ~ismember({folders.name},{'.','..'}));
            runs = detecdivui.ProjectRuns.cached(project);
            for k = 1:numel(folders)
                path = fullfile(root,folders(k).name);
                if ~isfile(fullfile(path,'run.json')), continue; end
                if ~isempty(runs) && any(strcmpi(strrep({runs.path},'\','/'),strrep(path,'\','/'))), continue; end
                try
                    [run,message] = pipelineRunLoad(path);
                    assert(~isempty(run),'detecdivui:RunLoad','%s',message);
                    if ~isempty(runs) && any(strcmp({runs.runId},run.runId)), continue; end
                    runs(end+1) = run; added = added+1; %#ok<AGROW>
                catch err
                    issues{end+1} = [folders(k).name ': ' err.message]; %#ok<AGROW>
                end
            end
            project.processing.pipelineRun = runs;
        end
        function name = pipelineName(run)
            name = run.templateId;
            if isstruct(run.pipelineRef) && isfield(run.pipelineRef,'id') && ~isempty(run.pipelineRef.id), name = run.pipelineRef.id; end
            if isempty(name) && isfield(run.ctx,'pipelineSpec') && isfield(run.ctx.pipelineSpec,'name'), name = run.ctx.pipelineSpec.name; end
            if isempty(name), name = 'Unknown pipeline'; end
            name = char(string(name));
        end
        function yes = coversSelection(run,session)
            yes = false;
            if isempty(session) || isempty(session.Project) || session.Position < 1, return; end
            fov = session.Project.fov(session.Position);
            selection = struct();
            if isfield(run.ctx,'sel') && isstruct(run.ctx.sel), selection = run.ctx.sel; end
            fovs = detecdivui.ProjectRuns.selectionValue(selection,'fovs',run.targetRef,'fovIds');
            if ~detecdivui.ProjectRuns.includes(fovs,session.Position,{session.Project.fov.id}), return; end
            yes = true;
            if session.Zone > 0
                pairs = detecdivui.ProjectRuns.selectionValue(selection,'roiTargets',run.targetRef,'roiTargets');
                if ~isempty(pairs)
                    yes = ismember([session.Position session.Zone],pairs,'rows');
                    return;
                end
                rois = detecdivui.ProjectRuns.selectionValue(selection,'rois',run.targetRef,'roiIds');
                yes = detecdivui.ProjectRuns.includes(rois,session.Zone,{fov.roi.id});
            end
        end
        function [path,id] = configuredPipeline(project)
            path = ''; id = '';
            if isempty(project) || ~isstruct(project.runProfiles) || ...
                    ~isfield(project.runProfiles,'pipeline') || ~isstruct(project.runProfiles.pipeline)
                return;
            end
            ref = project.runProfiles.pipeline;
            if isfield(ref,'defaultTemplatePath'), path = char(string(ref.defaultTemplatePath)); end
            if isfield(ref,'defaultTemplateId'), id = char(string(ref.defaultTemplateId)); end
            if isempty(id) && ~isempty(path)
                [folder,id] = fileparts(path);
                if strcmpi(id,'pipeline'), [~,id] = fileparts(folder); end
            end
        end
        function links = linkedPipelines(project,runs)
            % IDs survive execution on a worker, where the template path can change.
            links = struct('name',{},'paths',{},'runs',{},'configured',{});
            for run = reshape(runs,1,[])
                name = detecdivui.ProjectRuns.pipelineName(run);
                index = find(strcmp({links.name},name),1);
                if isempty(index)
                    index = numel(links)+1;
                    links(index) = struct('name',name,'paths',{{}},'runs',pipelineRun.empty,'configured',false);
                end
                links(index).runs(end+1) = run;
                paths = {char(string(run.templatePath))};
                if isstruct(run.pipelineRef) && isfield(run.pipelineRef,'path')
                    paths = [{char(string(run.pipelineRef.path))} paths];
                end
                links(index).paths = unique([links(index).paths paths(~cellfun(@isempty,paths))],'stable');
            end
            [path,id] = detecdivui.ProjectRuns.configuredPipeline(project);
            if isempty(path), return; end
            index = find(strcmp({links.name},id),1);
            if isempty(index)
                links(end+1) = struct('name',id,'paths',{{path}},'runs',pipelineRun.empty,'configured',true);
            else
                links(index).configured = true;
                links(index).paths = unique([{path} links(index).paths],'stable');
            end
        end
        function yes = isSnapshotPath(path)
            parts = split(replace(string(path),"\","/"),"/");
            yes = any(ismember(parts,["pipeline_snapshot","pipeline_template_snapshot"]));
        end
        function runs = newestFirst(runs)
            if numel(runs) < 2, return; end
            dates = NaT(size(runs));
            for k = 1:numel(runs)
                stamp = detecdivui.ProjectRuns.historyDate(runs(k));
                if isempty(stamp), continue; end
                try
                    dates(k) = datetime(stamp,'Locale','en_US');
                catch
                    % Keep undated or unreadable legacy records after dated runs.
                end
            end
            [~,order] = sort(dates,'descend','MissingPlacement','last');
            runs = runs(order);
        end
        function stamp = historyDate(run)
            stamp = run.createdAt;
            if isempty(stamp), stamp = run.updatedAt; end
        end
        function run = latestSnapshot(runs)
            run = []; latest = NaT;
            for k = numel(runs):-1:1
                item = runs(k);
                if ~isfield(item.ctx,'pipelineSpec') || ~isstruct(item.ctx.pipelineSpec) || ...
                        ~isfield(item.ctx.pipelineSpec,'nodes'), continue; end
                stamp = item.createdAt;
                if isempty(stamp), stamp = item.updatedAt; end
                try, date = datetime(stamp,'Locale','en_US'); catch, date = NaT; end
                if isempty(run) || (~isnat(date) && (isnat(latest) || date > latest))
                    run = item; latest = date;
                end
            end
        end
        function template = snapshot(run)
            assert(isfield(run.ctx,'pipelineSpec') && isstruct(run.ctx.pipelineSpec) && ...
                isfield(run.ctx.pipelineSpec,'nodes'),'detecdivui:RunSnapshot', ...
                'This run has no saved pipeline definition. Open its source pipeline explicitly.');
            spec = run.ctx.pipelineSpec; template = pipeline();
            template.strid = detecdivui.ProjectRuns.pipelineName(run);
            template.nodes = pipelineNormalizeNodes(spec.nodes,'persist');
            for key = {'edges','branches','version','runProfiles','description'}
                if isfield(spec,key{1}), template.(key{1}) = spec.(key{1}); end
            end
            if ~isfield(spec,'version') && isfield(run.pipelineRef,'version') && ~isempty(run.pipelineRef.version)
                template.version = run.pipelineRef.version;
            end
            % Remote job/template paths are provenance, never a save destination.
            template.path = '';
        end
    end
    methods (Static, Access = private)
        function value = selectionValue(selection,key,reference,refKey)
            value = [];
            if isfield(selection,key) && ~isempty(selection.(key))
                value = selection.(key);
            elseif isstruct(reference) && isfield(reference,refKey)
                value = reference.(refKey);
            end
        end
        function yes = includes(value,index,ids)
            if isnumeric(value)
                yes = isempty(value) || ismember(index,value);
                return;
            end
            try
                indices = detecdivui.RunSetup.selection(strjoin(string(value),','),ids);
                yes = isempty(indices) || ismember(index,indices);
            catch
                yes = false;
            end
        end
    end
end
