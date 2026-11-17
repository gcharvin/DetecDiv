classdef AssistantIntent
    % The provider proposes one operation. Detective validates its target and argument.
    methods (Static)
        function budget = defaultBudget()
            budget = struct('inputTokens',8192,'outputTokens',256);
        end
        function valid = validBudget(budget)
            valid = isstruct(budget) && isscalar(budget) && all(isfield(budget,{'inputTokens','outputTokens'})) && ...
                detecdivui.AssistantIntent.positiveInteger(budget.inputTokens) && ...
                detecdivui.AssistantIntent.positiveInteger(budget.outputTokens);
        end
        function [action, argument] = resolve(prompt, provider, budget, state)
            if nargin < 3, budget = detecdivui.AssistantIntent.defaultBudget(); end
            assert(detecdivui.AssistantIntent.validBudget(budget), ...
                'detecdivui:AssistantBudget','Provide positive integer input and output token budgets.');
            prompt = strtrim(string(prompt));
            assert(isscalar(prompt) && ~ismissing(prompt) && strlength(prompt)>0, ...
                'detecdivui:AssistantPrompt','Enter a request.');
            definitions = detecdivui.AgentActions.assistant();
            actions = [{definitions.id} {'unsupported'}];
            property = struct('type','string','enum',{actions});
            argumentProperty = struct('type',{{'string','null'}});
            schema = struct('type','object','properties',struct('action',property,'argument',argumentProperty), ...
                'required',{{'action','argument'}},'additionalProperties',false);
            instructions = ['Use the active view. Channel arguments are exact names or 1-based display rows as strings. ' ...
                'Preserve explicit channels. For describe_process use the workflow/module name or ID. ' ...
                'Otherwise use null. Use unsupported for other targets, launch, or edits.'];
            if nargin >= 4 && (state.roi == 0 || ~isempty(state.activeClassifier))
                instructions = [instructions ' No project ROI is selected.'];
            end
            request = struct('instructions',instructions,'prompt',char(prompt),'schema',schema, ...
                'inputTokenBudget',budget.inputTokens,'maxOutputTokens',budget.outputTokens);
            % One unit per UTF-8 byte bounds the serialized local payload conservatively.
            assert(detecdivui.AssistantIntent.byteCount(jsonencode(request))<=budget.inputTokens, ...
                'detecdivui:AssistantInputLimit','Request is too long. Shorten it and try again.');
            if nargin >= 4 && isfield(state,'layers') && ~isempty(state.layers)
                names = cellfun(@(layer)layer.name,state.layers,'UniformOutput',false);
                context = request;
                context.instructions = [instructions ' Display rows: ' strjoin(names,' | ') '.'];
                if detecdivui.AssistantIntent.byteCount(jsonencode(context))<=budget.inputTokens
                    request = context;
                end
            end
            response = provider(request);
            assert(isstruct(response) && isscalar(response) && all(isfield(response,{'complete','json'})) && ...
                isequal(response.complete,true) && ischar(response.json) && isrow(response.json), ...
                'detecdivui:AssistantIncomplete','The assistant response was incomplete.');
            assert(detecdivui.AssistantIntent.byteCount(response.json)<=budget.outputTokens, ...
                'detecdivui:AssistantOutputLimit','The assistant response exceeded its budget.');
            decision = jsondecode(response.json);
            assert(isstruct(decision) && isscalar(decision) && isfield(decision,'action') && ...
                all(ismember(fieldnames(decision),{'action','argument'})) && ...
                ischar(decision.action) && isrow(decision.action) && any(strcmp(decision.action,actions)), ...
                'detecdivui:AssistantDecision','The assistant returned an invalid action.');
            action = decision.action;
            argument = '';
            if isfield(decision,'argument') && ~isequal(decision.argument,[])
                assert(ischar(decision.argument) && (isrow(decision.argument) || isempty(decision.argument)), ...
                    'detecdivui:AssistantDecision','The assistant returned an invalid argument.');
                argument = strtrim(decision.argument);
            end
        end
        function response = mock(request)
            prompt = lower(request.prompt);
            show = ~isempty(regexp(prompt,'\<(bf|bright[ -]?field|phase|contours?)\>','once'));
            prepare = ~isempty(regexp(prompt,'\<segment\w*\>','once'));
            unsupported = ~isempty(regexp(prompt, ...
                '\<(launch\w*|start|lanc\w*|exécut\w*|execut\w*|all|toutes?|autres?|another|overwrite|diam[èe]tr\w*|threshold|seuil|train\w*|entrain\w*|entraîn\w*)\>', 'once'));
            action = 'unsupported';
            argument = '';
            if ~unsupported
                channel = regexp(strtrim(request.prompt), ...
                    '^(?:show|display|affiche)\s+(?:(?:only|uniquement)\s+)?(?:(?:the|le)\s+)?(?:channel|canal|layer|calque)\s+([\w.-]+)\s*[.!?]?$', ...
                    'tokens','once','ignorecase');
                process = regexp(strtrim(request.prompt), ...
                    '^(?:describe|décris|decris|explique)\s+(?:(?:the|le|la|module|workflow|processus)\s+)*(.+?)\s*[.!?]?$', ...
                    'tokens','once','ignorecase');
                if ~isempty(channel)
                    action = 'show_channel'; argument = channel{1};
                elseif ~isempty(regexp(prompt,'^(list|liste|quels sont).*(channels|canaux|calques|layers)','once'))
                    action = 'list_channels';
                elseif ~isempty(regexp(prompt,'^(list|liste|quels sont).*(process|modules|workflows)','once'))
                    action = 'list_processes';
                elseif ~isempty(process)
                    action = 'describe_process'; argument = process{1};
                elseif show && prepare, action = 'show_and_prepare';
                elseif show, action = 'show_bf_contours';
                elseif prepare, action = 'prepare_segmentation';
                end
            end
            response = struct('complete',true,'json',jsonencode(struct('action',action,'argument',argument)));
        end
        function prompt = example()
            prompt = 'Show BF and contours, then prepare and validate segmentation for the active ROI.';
        end
    end
    methods (Static,Access=private)
        function valid = positiveInteger(value)
            valid = isnumeric(value) && isscalar(value) && isreal(value) && isfinite(value) && ...
                value>0 && value==fix(value);
        end
        function count = byteCount(value)
            count = numel(unicode2native(value,'UTF-8'));
        end
    end
end
