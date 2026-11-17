classdef AssistantCohere
    % Adapt Cohere Chat V2 to the shared Detective tool conversation.
    methods (Static)
        function [message,prepared] = chat(prompt,model,key,budget,dispatch,request)
            if nargin<6, request = @(payload)detecdivui.AssistantCohere.send(payload,key); end
            send = @(payload)detecdivui.AssistantCohere.exchange(payload,request,budget.inputTokens);
            [message,prepared] = detecdivui.AssistantOpenAI.chat(prompt,model,'',budget,dispatch,send);
        end
    end
    methods (Static,Access=private)
        function response = exchange(payload,request,inputBudget)
            instructions = payload.instructions;
            if isfield(payload,'tools')
                instructions = [instructions ' Call at most one tool per reply. Use an empty argument when no argument is needed.'];
            end
            messages = {struct('role','system','content',instructions),payload.input{1}};
            for index = 2:numel(payload.input)
                entry = payload.input{index};
                switch entry.type
                    case 'function_call'
                        call = struct('id',entry.call_id,'type','function', ...
                            'function',struct('name',entry.name,'arguments',entry.arguments));
                        assistant = struct('role','assistant','tool_calls',{{call}});
                        if isfield(entry,'tool_plan'), assistant.tool_plan = entry.tool_plan; end
                        messages{end+1} = assistant; %#ok<AGROW>
                    case 'function_call_output'
                        document = struct('type','document','document', ...
                            struct('data',jsonencode(struct('result',entry.output))));
                        messages{end+1} = struct('role','tool','tool_call_id',entry.call_id, ...
                            'content',{{document}}); %#ok<AGROW>
                end
            end
            body = struct('model',payload.model,'messages',{messages},'max_tokens',payload.max_output_tokens,'stream',false);
            if isfield(payload,'tools')
                tool = rmfield(payload.tools{1},{'type','strict'});
                tool.parameters.properties.argument.type = 'string';
                body.tools = {struct('type','function','function',tool)};
                if isfield(payload,'tool_choice'), body.tool_choice = 'NONE'; end
            end
            assert(numel(unicode2native(jsonencode(body),'UTF-8'))<=inputBudget, ...
                'detecdivui:AssistantInputLimit','The request reached the input budget. Shorten it or increase the budget in Settings.');
            reply = request(body);
            response = struct('status','incomplete','output',{{}});
            if ~any(strcmpi(reply.finish_reason,{'complete','tool_call'})), return; end
            response.status = 'completed';
            message = reply.message;
            if isfield(message,'tool_calls')
                calls = message.tool_calls;
                if ~iscell(calls), calls = num2cell(calls); end
                for index = 1:numel(calls)
                    call = calls{index};
                    item = struct('type','function_call','name',call.function.name, ...
                        'call_id',call.id,'arguments',call.function.arguments);
                    if isfield(message,'tool_plan') && ischar(message.tool_plan)
                        item.tool_plan = message.tool_plan;
                    end
                    response.output{end+1} = item;
                end
            end
            if isfield(message,'content')
                parts = message.content;
                if ~iscell(parts), parts = num2cell(parts); end
                content = {};
                for index = 1:numel(parts)
                    part = parts{index};
                    if strcmp(part.type,'text')
                        content{end+1} = struct('type','output_text','text',part.text); %#ok<AGROW>
                    end
                end
                if ~isempty(content)
                    response.output{end+1} = struct('type','message','content',{content});
                end
            end
        end
        function reply = send(payload,key)
            options = weboptions('MediaType','application/json','RequestMethod','post', ...
                'HeaderFields',{'Authorization',['Bearer ' key]},'Timeout',60);
            try
                reply = webwrite('https://api.cohere.com/v2/chat',payload,options);
            catch
                error('detecdivui:AssistantCohere','Cohere request failed. Check the key, model, network and API account.');
            end
        end
    end
end
