classdef AssistantIntent
    % The provider selects one operation. The viewer owns all targets and arguments.
    methods (Static)
        function budget = defaultBudget()
            budget = struct('inputTokens',1024,'outputTokens',128);
        end
        function valid = validBudget(budget)
            valid = isstruct(budget) && isscalar(budget) && all(isfield(budget,{'inputTokens','outputTokens'})) && ...
                detecdivui.AssistantIntent.positiveInteger(budget.inputTokens) && ...
                detecdivui.AssistantIntent.positiveInteger(budget.outputTokens);
        end
        function action = resolve(prompt, provider, budget, state)
            if nargin < 3, budget = detecdivui.AssistantIntent.defaultBudget(); end
            assert(detecdivui.AssistantIntent.validBudget(budget), ...
                'detecdivui:AssistantBudget','Provide positive integer input and output token budgets.');
            prompt = strtrim(string(prompt));
            assert(isscalar(prompt) && ~ismissing(prompt) && strlength(prompt)>0, ...
                'detecdivui:AssistantPrompt','Enter a request.');
            definitions = detecdivui.AgentActions.assistant();
            actions = [{definitions.id} {'unsupported'}];
            property = struct('type','string','enum',{actions});
            schema = struct('type','object','properties',struct('action',property), ...
                'required',{{'action'}},'additionalProperties',false);
            instructions = ['Choose one action for the active ROI. ' strjoin({definitions.description},' / ') ...
                '. Choose unsupported for other targets, settings, launching or modifying results. Return JSON only.'];
            if nargin >= 4 && (state.roi == 0 || ~isempty(state.activeClassifier))
                instructions = [instructions ' No project ROI is selected.'];
            end
            request = struct('instructions',instructions,'prompt',char(prompt),'schema',schema, ...
                'inputTokenBudget',budget.inputTokens,'maxOutputTokens',budget.outputTokens);
            % One unit per UTF-8 byte bounds the serialized local payload conservatively.
            assert(detecdivui.AssistantIntent.byteCount(jsonencode(request))<=budget.inputTokens, ...
                'detecdivui:AssistantInputLimit','Request is too long. Shorten it and try again.');
            response = provider(request);
            assert(isstruct(response) && isscalar(response) && all(isfield(response,{'complete','json'})) && ...
                isequal(response.complete,true) && ischar(response.json) && isrow(response.json), ...
                'detecdivui:AssistantIncomplete','The assistant response was incomplete.');
            assert(detecdivui.AssistantIntent.byteCount(response.json)<=budget.outputTokens, ...
                'detecdivui:AssistantOutputLimit','The assistant response exceeded its budget.');
            decision = jsondecode(response.json);
            assert(isstruct(decision) && isscalar(decision) && isequal(fieldnames(decision),{'action'}) && ...
                ischar(decision.action) && isrow(decision.action) && any(strcmp(decision.action,actions)), ...
                'detecdivui:AssistantDecision','The assistant returned an invalid action.');
            action = decision.action;
        end
        function response = mock(request)
            prompt = lower(request.prompt);
            show = ~isempty(regexp(prompt,'\<(bf|bright[ -]?field|phase|contours?)\>','once'));
            prepare = ~isempty(regexp(prompt,'\<segment\w*\>','once'));
            unsupported = ~isempty(regexp(prompt, ...
                '\<(launch\w*|start|lanc\w*|exécut\w*|execut\w*|all|toutes?|autres?|another|overwrite|diam[èe]tr\w*|threshold|seuil|train\w*|entrain\w*|entraîn\w*)\>', 'once'));
            action = 'unsupported';
            if ~unsupported
                if show && prepare, action = 'show_and_prepare';
                elseif show, action = 'show_bf_contours';
                elseif prepare, action = 'prepare_segmentation';
                end
            end
            response = struct('complete',true,'json',jsonencode(struct('action',action)));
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
