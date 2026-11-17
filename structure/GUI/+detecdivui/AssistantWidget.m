classdef AssistantWidget < handle
    properties (SetAccess=private)
        LastResult = []
    end
    properties (Access=private)
        Grid
        Transcript
        Input
        Send
        Pipeline
        ProviderLabel
        Viewer
        Provider
        Budget
        Busy = false
        SettingsWindow = []
        Settings = struct('provider','Simulated','model','gpt-6.1-terra','key','')
    end
    methods
        function obj = AssistantWidget(parent,viewer,provider,budget)
            obj.Viewer = viewer;
            obj.Provider = provider;
            obj.Budget = budget;
            obj.Grid = uigridlayout(parent,[4 3],'RowHeight',{'1x',26,26,26}, ...
                'ColumnWidth',{'1x','fit','fit'},'Padding',[8 8 8 8]);
            intro = {'Try “List channels”, “Show only channel 1” or “List processes”.'};
            obj.Transcript = uitextarea(obj.Grid,'Editable','off','Tag','assistant-transcript','Value',intro);
            obj.Transcript.Layout.Row = 1; obj.Transcript.Layout.Column = [1 3];
            obj.Input = uieditfield(obj.Grid,'text','Tag','assistant-prompt');
            obj.Input.Layout.Row = 2; obj.Input.Layout.Column = [1 2];
            obj.Send = uibutton(obj.Grid,'Text','Send','Tag','assistant-send', ...
                'ButtonPushedFcn',@(~,~)obj.submit());
            obj.Send.Layout.Row = 2; obj.Send.Layout.Column = 3;
            example = uibutton(obj.Grid,'Text','Use Example','ButtonPushedFcn',@(~,~)obj.useExample());
            example.Layout.Row = 3; example.Layout.Column = 1;
            obj.Pipeline = uibutton(obj.Grid,'Text','Open Pipeline','Enable','off', ...
                'ButtonPushedFcn',@(~,~)obj.openPipeline());
            obj.Pipeline.Layout.Row = 3; obj.Pipeline.Layout.Column = [2 3];
            settingsButton = uibutton(obj.Grid,'Text','Settings...','Tag','assistant-settings', ...
                'ButtonPushedFcn',@(~,~)obj.showSettings());
            settingsButton.Layout.Row = 4; settingsButton.Layout.Column = [2 3];
            providerText = 'Simulated provider';
            if ~isequal(provider,@detecdivui.AssistantIntent.mock), providerText = 'Custom provider'; end
            obj.ProviderLabel = uilabel(obj.Grid,'Text',providerText,'Tag','assistant-provider-label');
            obj.ProviderLabel.Layout.Row = 4; obj.ProviderLabel.Layout.Column = 1;
        end
        function delete(obj)
            if isgraphics(obj.SettingsWindow), delete(obj.SettingsWindow); end
            if isgraphics(obj.Grid), delete(obj.Grid); end
        end
    end
    methods (Access=private)
        function showSettings(obj)
            if isgraphics(obj.SettingsWindow), figure(obj.SettingsWindow); return; end
            window = uifigure('Name','Assistant Settings','Position',[200 200 460 300], ...
                'Tag','assistant-settings-window');
            obj.SettingsWindow = window;
            grid = uigridlayout(window,[6 2],'RowHeight',{28,28,28,28,28,32}, ...
                'ColumnWidth',{135,'1x'},'Padding',[12 12 12 12]);
            uilabel(grid,'Text','Provider');
            provider = uidropdown(grid,'Items',{'Simulated','OpenAI'},'Value',obj.Settings.provider, ...
                'Tag','assistant-settings-provider');
            uilabel(grid,'Text','Model');
            model = uieditfield(grid,'text','Value',obj.Settings.model,'Tag','assistant-settings-model');
            uilabel(grid,'Text','OpenAI API key');
            key = uieditfield(grid,'text','Value',obj.Settings.key,'Tag','assistant-settings-key');
            uilabel(grid,'Text','Input budget');
            input = uieditfield(grid,'numeric','Value',obj.Budget.inputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on');
            uilabel(grid,'Text','Output budget');
            output = uieditfield(grid,'numeric','Value',obj.Budget.outputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on');
            note = uilabel(grid,'Text','Key visible while editing', ...
                'Tooltip','The key is stored in memory for this MATLAB session.');
            note.Layout.Row = 6; note.Layout.Column = 1;
            button = uibutton(grid,'Text','Apply','Tag','assistant-settings-apply', ...
                'ButtonPushedFcn',@(~,~)apply());
            button.Layout.Row = 6; button.Layout.Column = 2;
            function apply()
                chosenModel = strtrim(model.Value); chosenKey = strtrim(key.Value);
                if strcmp(provider.Value,'OpenAI') && (isempty(chosenModel) || isempty(chosenKey))
                    uialert(window,'Enter an OpenAI model and API key.','Assistant Settings'); return;
                end
                obj.Settings = struct('provider',provider.Value,'model',chosenModel,'key',chosenKey);
                obj.Budget = struct('inputTokens',input.Value,'outputTokens',output.Value);
                if strcmp(provider.Value,'OpenAI')
                    obj.ProviderLabel.Text = ['OpenAI · ' chosenModel];
                else
                    obj.Provider = @detecdivui.AssistantIntent.mock;
                    obj.ProviderLabel.Text = 'Simulated provider';
                end
                delete(window); obj.SettingsWindow = [];
            end
        end
        function useExample(obj)
            obj.Input.Value = detecdivui.AssistantIntent.example();
        end
        function openPipeline(obj)
            obj.Viewer.Host.focusWidget('Pipeline');
        end
        function submit(obj)
            if obj.Busy, return; end
            obj.Busy = true; obj.Send.Enable = 'off';
            finish = onCleanup(@()obj.endSubmit());
            obj.LastResult = []; obj.Pipeline.Enable = 'off';
            prompt = obj.Input.Value;
            try
                target = obj.Viewer.assistantTarget();
                if strcmp(obj.Settings.provider,'OpenAI')
                    dispatch = @(action,argument)obj.Viewer.runAssistantAction(action,target,argument);
                    [message,result] = detecdivui.AssistantOpenAI.chat(prompt,obj.Settings.model, ...
                        obj.Settings.key,obj.Budget,dispatch);
                else
                    state = obj.Viewer.agentState();
                    [action,argument] = detecdivui.AssistantIntent.resolve(prompt,obj.Provider,obj.Budget,state);
                    result = obj.Viewer.runAssistantAction(action,target,argument);
                    message = result.message;
                end
                if ~isvalid(obj), return; end
                obj.LastResult = result;
                if ~isempty(result) && result.prepared, obj.Pipeline.Enable = 'on'; end
            catch err
                message = err.message;
            end
            if ~isvalid(obj), return; end
            prompt = prompt(1:min(end,240));
            lines = [reshape(cellstr(obj.Transcript.Value),[],1); {['You: ' prompt]; ['Assistant: ' message]}];
            obj.Transcript.Value = lines(max(1,end-19):end);
            obj.Input.Value = '';
        end
        function endSubmit(obj)
            if ~isvalid(obj), return; end
            obj.Busy = false;
            if isgraphics(obj.Send), obj.Send.Enable = 'on'; end
        end
    end
end
