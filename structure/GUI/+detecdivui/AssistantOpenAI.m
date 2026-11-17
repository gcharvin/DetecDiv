classdef AssistantOpenAI
    methods (Static)
        function [message,prepared] = chat(prompt,model,key,budget,dispatch,send)
            if nargin<6, send = @(payload)detecdivui.AssistantOpenAI.send(payload,key); end
            assert(~isempty(strtrim(prompt)),'detecdivui:AssistantPrompt','Enter a request.');
            actions = detecdivui.AgentActions.assistant();
            parameters = struct('type','object','additionalProperties',false, ...
                'required',{{'action','argument'}},'properties',struct( ...
                'action',struct('type','string','enum',{{actions.id}}), ...
                'argument',struct('type',{{'string','null'}})));
            tool = struct('type','function','name','detective', ...
                'description',strjoin(strcat({actions.id},": ",{actions.description},". ",{actions.argument}),newline), ...
                'strict',true,'parameters',parameters);
            instructions = ['You assist with Detective microscopy workflows. Reply in the user''s language. ' ...
                'Use Detective tools to inspect the view, navigate the active project and inspect the process catalogue. ' ...
                'For an ROI in another FOV, use show_roi with "FOV / ROI". To then display a channel, call show_channel next. ' ...
                'Use the listing tools to discover names or indices. An explicit channel is a name or 1-based display row. ' ...
                'Use prepare_run for requested run targets. Ask when the target or pipeline is ambiguous. ' ...
                'The user launches from the Pipeline Run tab after review. Report tool results and never claim a run was launched.'];
            input = {struct('role','user','content',strtrim(prompt))};
            prepared = [];
            updated = {};
            testing = isempty(dispatch);
            if testing
                instructions = 'Reply to the connection test in plain text.';
            end
            for step = 1:6
                payload = struct('model',model,'instructions',instructions,'input',{input}, ...
                    'tools',{{tool}},'parallel_tool_calls',false,'store',false, ...
                    'include',{{'reasoning.encrypted_content'}},'max_output_tokens',budget.outputTokens);
                if step==6, payload.tool_choice = 'none'; end
                if testing
                    payload = rmfield(payload,{'tools','parallel_tool_calls','include'});
                end
                if numel(unicode2native(jsonencode(payload),'UTF-8'))>budget.inputTokens
                    message = 'The request reached the input budget. Shorten the prompt or increase the budget in Settings.';
                    break;
                end
                try
                    result = send(payload);
                catch err
                    if isempty(updated), rethrow(err); end
                    message = err.message;
                    break;
                end
                if ~isfield(result,'status') || ~strcmp(result.status,'completed') || ~isfield(result,'output')
                    message = 'The model returned an incomplete response.';
                    break;
                end
                output = reshape(detecdivui.AssistantOpenAI.items(result.output),1,[]);
                calls = output(cellfun(@(item)strcmp(item.type,'function_call'),output));
                if isempty(calls)
                    response = detecdivui.AssistantOpenAI.parseResponse(result);
                    message = response.json;
                    if isempty(message), message = 'The model returned no answer.'; end
                    return;
                end
                assert(~testing && isscalar(calls) && step<6, ...
                    'detecdivui:AssistantDecision','The model returned an unexpected tool call.');
                call = calls{1};
                try
                    args = jsondecode(call.arguments);
                    assert(strcmp(call.name,'detective') && isstruct(args) && isscalar(args) && ...
                        isequal(sort(fieldnames(args)),{'action';'argument'}) && ...
                        ischar(args.action) && any(strcmp(args.action,{actions.id})), ...
                        'detecdivui:AssistantDecision','The model returned an invalid tool call.');
                    if isequal(args.argument,[]), args.argument = ''; end
                    reply = dispatch(args.action,args.argument);
                    detail = reply.message;
                    if reply.prepared, prepared = reply; end
                catch err
                    detail = ['Detective could not complete the action. ' err.message];
                end
                updated{end+1} = detail; %#ok<AGROW>
                input = [input output {struct('type','function_call_output','call_id',call.call_id,'output',detail)}]; %#ok<AGROW>
            end
            message = strjoin([updated {message}],newline);
        end
        function result = send(payload,key)
            options = weboptions('MediaType','application/json','RequestMethod','post', ...
                'HeaderFields',{'Authorization',['Bearer ' key]},'Timeout',60);
            try
                result = webwrite('https://api.openai.com/v1/responses',payload,options);
            catch
                error('detecdivui:AssistantOpenAI','OpenAI request failed. Check the key, model, network and API account.');
            end
        end
        function response = parseResponse(result)
            response = struct('complete',false,'json','');
            if ~isfield(result,'status') || ~strcmp(result.status,'completed') || ~isfield(result,'output'), return; end
            output = detecdivui.AssistantOpenAI.items(result.output);
            for index = 1:numel(output)
                item = output{index};
                if ~isfield(item,'type') || ~strcmp(item.type,'message') || ~isfield(item,'content'), continue; end
                content = detecdivui.AssistantOpenAI.items(item.content);
                chunks = {};
                for partIndex = 1:numel(content)
                    part = content{partIndex};
                    if isfield(part,'type') && strcmp(part.type,'refusal')
                        error('detecdivui:AssistantRefusal','The OpenAI model declined this request.');
                    end
                    if isfield(part,'type') && strcmp(part.type,'output_text') && isfield(part,'text')
                        chunks{end+1} = part.text; %#ok<AGROW>
                    end
                end
                json = strjoin(chunks,'');
                if ~isempty(strtrim(json))
                    response = struct('complete',true,'json',json);
                    return;
                end
            end
        end
    end
    methods (Static,Access=private)
        function values = items(values)
            % jsondecode uses cells when objects in the same array have different fields.
            if ~iscell(values), values = num2cell(values); end
        end
    end
end
