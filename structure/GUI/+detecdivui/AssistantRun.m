classdef AssistantRun
    % Resolve a structured Assistant request into the editable Run form.
    methods (Static)
        function [name,channel,settings] = parse(argument,session)
            try
                data = jsondecode(argument);
            catch
                error('detecdivui:AssistantRun','Provide a pipeline and explicit FOV/ROI targets.');
            end
            required = {'pipeline','targets'};
            allowed = [required {'channel','frames','execution','device'}];
            assert(isstruct(data) && isscalar(data) && all(isfield(data,required)) && ...
                all(ismember(fieldnames(data),allowed)), ...
                'detecdivui:AssistantRun','Provide a pipeline and explicit FOV/ROI targets.');
            name = detecdivui.AssistantRun.text(data,'pipeline','');
            assert(~isempty(name),'detecdivui:AssistantRun','Choose a loaded pipeline or CellposeSAM.');
            channel = detecdivui.AssistantRun.text(data,'channel','');
            settings = detecdivui.RunSetup.defaults();
            settings.frames = detecdivui.AssistantRun.text(data,'frames','all');
            detecdivui.RunSetup.selection(settings.frames);
            settings.executionTarget = detecdivui.AssistantRun.choice(data,'execution','local',{'local','local_wsl','hub'});
            settings.gpuPolicy = detecdivui.AssistantRun.choice(data,'device','module_default',{'module_default','cpu','gpu'});
            targets = data.targets;
            assert(isstruct(targets) && ~isempty(targets) && all(isfield(targets,{'fov','rois'})), ...
                'detecdivui:AssistantRun','Specify the FOV and ROI selection for each target. Use "all" for a full FOV.');
            project = session.Project;
            fovIds = cellstr(string({project.fov.id}));
            [~,validFovs] = session.positionItems();
            positions = zeros(1,numel(targets)); groups = cell(size(positions));
            builtin = strcmpi(name,'cellposesam');
            intensity = {};
            firstRoi = true;
            for k = 1:numel(targets)
                target = targets(k);
                assert(numel(fieldnames(target))==2,'detecdivui:AssistantRun','Each target accepts only fov and rois.');
                fovText = detecdivui.AssistantRun.text(target,'fov','');
                roiText = detecdivui.AssistantRun.text(target,'rois','');
                position = detecdivui.RunSetup.selection(fovText,fovIds);
                assert(isscalar(position) && ismember(position,validFovs) && ~ismember(position,positions), ...
                    'detecdivui:AssistantRun','Specify each available FOV once by name or index.');
                assert(~isempty(roiText),'detecdivui:AssistantRun','Specify ROIs by name or index, or use "all".');
                positions(k) = position;
                roiIds = cellstr(string({project.fov(position).roi.id}));
                selected = detecdivui.RunSetup.selection(roiText,roiIds);
                [~,validRois] = session.zoneItems(position);
                assert(all(ismember(selected,validRois)),'detecdivui:AssistantRun','A requested ROI is unavailable in FOV %d.',position);
                if isempty(selected)
                    groups{k} = 'all';
                    selected = validRois;
                else
                    groups{k} = char(strjoin(string(sort(selected)),','));
                end
                if builtin
                    assert(~isempty(selected),'detecdivui:AssistantRun','CellposeSAM needs existing ROIs in FOV %d.',position);
                    for index = selected
                        display = project.fov(position).roi(index).display;
                        names = cellstr(string(display.channel));
                        if isfield(display,'indexed') && numel(display.indexed)==numel(names)
                            names = names(~logical(display.indexed));
                        end
                        if firstRoi
                            intensity = names;
                            firstRoi = false;
                        else
                            intensity = intersect(intensity,names,'stable');
                        end
                    end
                end
            end
            settings.fovs = char(strjoin(string(positions),','));
            if all(strcmp(groups,groups{1}))
                settings.rois = groups{1};
            else
                settings.rois = char(strjoin(string(positions)+" / "+string(groups),'; '));
            end
            if builtin
                if isempty(channel)
                    matches = ismember(lower(string(intensity)),["bf","brightfield","bright field","bright-field", ...
                        "phase","phase contrast","phase-contrast"]);
                else
                    matches = strcmp(intensity,channel);
                    if ~any(matches), matches = strcmpi(intensity,channel); end
                end
                assert(nnz(matches)==1,'detecdivui:AssistantRun', ...
                    'Choose one intensity channel common to the selected ROIs. Common channels: %s.',strjoin(intensity,', '));
                channel = intensity{matches};
            end
        end
    end
    methods (Static,Access=private)
        function value = text(data,field,default)
            value = default;
            if ~isfield(data,field), return; end
            value = data.(field);
            if isnumeric(value) && isscalar(value) && any(strcmp(field,{'fov','rois','frames'}))
                value = num2str(value);
            end
            validateattributes(value,{'char','string'},{'scalartext'});
            value = strtrim(char(value));
        end
        function value = choice(data,field,default,allowed)
            value = lower(detecdivui.AssistantRun.text(data,field,default));
            assert(any(strcmp(value,allowed)),'detecdivui:AssistantRun','Choose a valid %s value.',field);
        end
    end
end
