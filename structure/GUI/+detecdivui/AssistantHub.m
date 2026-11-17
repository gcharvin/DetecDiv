classdef AssistantHub
    % Adapt the Hub's text API to the local Detective tool conversation.
    methods (Static)
        function status = status(hub,request)
            if nargin<2, request = @detecdiv_hub_request; end
            hub.timeout = min(8,hub.timeout);
            status = struct('connected',false,'ready',false,'model','','message','');
            try
                reply = request('GET','/assistant/status',[],hub);
            catch err
                switch err.identifier
                    case {'detecdiv_hub_request:HTTP401','detecdiv_hub_request:HTTP403'}
                        status.message = 'Sign in to Detective Hub to use Qwen.';
                    case 'detecdiv_hub_request:HTTP404'
                        status.connected = true;
                        status.message = 'This Hub does not expose the Qwen Assistant API.';
                    otherwise
                        status.message = 'Could not check Qwen on Detective Hub.';
                end
                return;
            end
            status.connected = true;
            status.ready = reply.enabled && reply.configured && reply.running && ...
                strcmp(reply.desired_state,'running') && ~reply.control_pending;
            status.model = char(string(reply.model));
            status.message = char(string(reply.message));
            if status.ready
                status.message = 'Service available';
            end
        end
        function [message,prepared] = chat(prompt,hub,budget,dispatch,request)
            if nargin<5, request = @detecdiv_hub_request; end
            % Hub's inference timeout is independent of its interactive connection timeout.
            hub.timeout = max(120,hub.timeout);
            send = @(payload)detecdivui.AssistantHub.exchange(payload,hub,budget,request);
            [message,prepared] = detecdivui.AssistantOpenAI.chat(prompt,'Hub Qwen','',budget,dispatch,send);
        end
    end
    methods (Static,Access=private)
        function response = exchange(payload,hub,budget,request)
            allowAction = isfield(payload,'tools') && ~isfield(payload,'tool_choice');
            prompt = {payload.instructions};
            if allowAction
                tool = payload.tools{1};
                prompt{end+1} = char(tool.description);
                prompt{end+1} = ['To propose one local Detective action, return only JSON in this form: ' ...
                    '{"detective_action":{"action":"ACTION_ID","argument":null}}. ' ...
                    'Use a string for an argument. Detective will execute it locally and return the result. ' ...
                    'When no action is needed, answer in plain text.'];
            elseif isfield(payload,'tools')
                prompt{end+1} = 'Answer the user in plain text using the tool results so far.';
            end
            prompt{end+1} = ['User request: ' jsonencode(payload.input{1}.content)];
            for index = 2:numel(payload.input)
                entry = payload.input{index};
                if strcmp(entry.type,'function_call')
                    prompt{end+1} = ['Previous local action: ' entry.arguments]; %#ok<AGROW>
                elseif strcmp(entry.type,'function_call_output')
                    prompt{end+1} = ['Local action result: ' jsonencode(entry.output)]; %#ok<AGROW>
                end
            end
            message = strjoin(prompt,newline);
            assert(strlength(message)<=12000 && numel(unicode2native(message,'UTF-8'))<=budget.inputTokens, ...
                'detecdivui:AssistantInputLimit','The request reached the input budget. Shorten it or increase the budget in Settings.');
            try
                reply = request('POST','/assistant/chat',struct('message',message,'mode','chat'),hub);
            catch err
                switch err.identifier
                    case {'detecdiv_hub_request:HTTP401','detecdiv_hub_request:HTTP403'}
                        error('detecdivui:AssistantHubAuth','Reconnect to Detective Hub in Assistant Settings.');
                    case 'detecdiv_hub_request:HTTP503'
                        error('detecdivui:AssistantHubUnavailable','Qwen is unavailable on Detective Hub. Check its status in Assistant Settings.');
                    otherwise
                        rethrow(err);
                end
            end
            answer = strtrim(char(string(reply.answer)));
            % Some Qwen chat templates return a reasoning block in the answer field.
            answer = regexprep(answer,'(?s)^<think>.*?</think>\s*','');
            assert(~startsWith(answer,'<think>'), ...
                'detecdivui:AssistantHubIncomplete','Qwen returned no final answer.');
            output = struct('type','message','content',struct('type','output_text','text',answer));
            if allowAction && startsWith(answer,'{')
                proposal = [];
                try
                    proposal = jsondecode(answer);
                catch
                    % A plain-text reply can begin with a brace.
                end
                if isstruct(proposal) && isscalar(proposal) && isequal(fieldnames(proposal),{'detective_action'})
                    output = struct('type','function_call','name','detective', ...
                        'call_id',sprintf('hub_%d',numel(payload.input)), ...
                        'arguments',jsonencode(proposal.detective_action));
                end
            end
            response = struct('status','completed','output',output);
        end
    end
end
