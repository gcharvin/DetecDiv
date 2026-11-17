classdef AgentActions
    % Shared description of Detective commands and workflow intents.
    methods (Static)
        function actions = assistant()
            actions = struct( ...
                'id',{'show_bf_contours','prepare_segmentation','show_and_prepare'}, ...
                'description',{'Show BF and existing contours','Prepare and validate segmentation', ...
                    'Show BF and contours, then prepare and validate segmentation'}, ...
                'requires',{'Active project ROI with BF', ...
                    'Active project ROI with BF','Active project ROI with BF'}, ...
                'effect',{'Display settings','Pipeline draft and validation report','Display settings, pipeline draft and validation report'}, ...
                'argument',{'Optional channel','Optional channel','Optional channel'});
            actions(end+1) = struct('id','show_channel','description','Show only one channel', ...
                'requires','Active FOV or ROI','effect','Display settings','argument','Channel name or display row (1-based)');
            actions(end+1) = struct('id','list_channels','description','List channels in the current view', ...
                'requires','Active view or project','effect','Read-only','argument','Optional FOV name or index for raw channels');
            actions(end+1) = struct('id','list_fovs','description','List FOVs in the active project', ...
                'requires','Active project','effect','Read-only','argument','');
            actions(end+1) = struct('id','list_rois','description','List ROIs in a FOV', ...
                'requires','Active project','effect','Read-only','argument','Optional FOV name or index, defaults to current FOV');
            actions(end+1) = struct('id','show_fov','description','Open the full FOV image', ...
                'requires','Active project','effect','Active image','argument','FOV name or index (1-based)');
            actions(end+1) = struct('id','show_roi','description','Open an ROI image directly', ...
                'requires','Active project','effect','Active image','argument','ROI name or index, or "FOV / ROI" (name or index for each)');
            actions(end+1) = struct('id','describe_view','description','Read current FOV, ROI, frame and active channel', ...
                'requires','','effect','Read-only','argument','');
            actions(end+1) = struct('id','list_processes','description','List workflows and installed modules', ...
                'requires','','effect','Read-only','argument','');
            actions(end+1) = struct('id','describe_process','description','Describe a workflow or module', ...
                'requires','','effect','Read-only','argument','Workflow or module name or ID');
        end
        function catalog = catalog()
            profiles = detecdivui.IntentProfile.all();
            for k = 1:numel(profiles)
                profiles(k).packages = cellfun(@detecdivui.IntentProfile.packages, ...
                    profiles(k).roles,'UniformOutput',false);
            end
            catalog = struct('version',1,'guide','docs/DETECTIVE_CODEX_BRIDGE.md', ...
                'assistantActions',detecdivui.AgentActions.assistant(), ...
                'workflowIntents',profiles,'bridgeCommands',{{'status','catalog','select','assist'}});
        end
        function message = processes(query)
            profiles = detecdivui.IntentProfile.all();
            modules = detecdiv_modules_list();
            modules = modules(strcmp({modules.status},'ok') & [modules.onPath]);
            if isempty(query)
                message = strjoin([{['Workflows: ' strjoin({profiles.label},', ')]}, ...
                    {['Installed modules: ' strjoin({modules.pkg},', ')]}],newline);
                return;
            end
            workflow = find(strcmpi(query,{profiles.id}) | strcmpi(query,{profiles.label}));
            if isscalar(workflow)
                profile = profiles(workflow);
                steps = cellfun(@detecdivui.IntentProfile.label,profile.roles,'UniformOutput',false);
                packages = cellfun(@detecdivui.IntentProfile.packages,profile.roles,'UniformOutput',false);
                methods = intersect([packages{:}],{modules.pkg},'stable');
                message = sprintf('%s (%s)\nSteps: %s\nAvailable methods: %s', ...
                    profile.label,profile.id,strjoin(steps,' → '),strjoin(methods,', '));
                return;
            end
            index = find(strcmpi(query,{modules.id}) | strcmpi(query,{modules.name}) | strcmpi(query,{modules.pkg}));
            assert(isscalar(index),'detecdivui:AssistantProcess', ...
                'Choose one workflow or module by name or ID. Ask the assistant to list the processes.');
            module = modules(index);
            node = struct('type',module.type,'pkg',module.pkg,'func',module.entrypoint);
            contract = pipelineNodeContract(node);
            summary = contract.summary;
            if isempty(summary), summary = module.summary; end
            lines = {sprintf('%s (%s)',module.name,module.id), summary};
            if ~isempty(contract.resources.in)
                lines{end+1} = ['Inputs: ' strjoin(unique({contract.resources.in.role},'stable'),', ')];
            end
            if ~isempty(contract.resources.out)
                lines{end+1} = ['Outputs: ' strjoin(unique({contract.resources.out.role},'stable'),', ')];
            end
            message = strjoin(lines,newline);
        end
    end
end
