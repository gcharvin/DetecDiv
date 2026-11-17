classdef AssistantWidget < handle
    properties (SetAccess=private)
        LastResult = []
    end
    properties (Access=private)
        Grid
        Transcript
        Messages = struct('role',{},'text',{})
        ExampleRevision = 0
        Pipeline
        ProviderLabel
        Viewer
        Provider
        Budget
        Busy = false
        SettingsWindow = []
        Settings = struct('provider','Simulated','model','gpt-6.1-terra')
    end
    properties (Constant,Access=private)
        PreferenceGroup = 'DetecDivUI'
        PreferenceName = 'AssistantSettings'
        OpenAISecret = 'DetecDivUI/OpenAIAPIKey'
        HubProvider = 'Qwen (Detective Hub)'
    end
    methods
        function obj = AssistantWidget(parent,viewer,provider,budget)
            obj.Viewer = viewer;
            obj.Provider = provider;
            obj.Budget = budget;
            if isequal(provider,@detecdivui.AssistantIntent.mock)
                obj.restoreSettings();
            end
            obj.Grid = uigridlayout(parent,[3 2],'RowHeight',{'1x',26,26}, ...
                'ColumnWidth',{'1x','fit'},'Padding',[8 8 8 8]);
            html = fullfile(fileparts(mfilename('fullpath')),'assistantChat.html');
            obj.Transcript = uihtml(obj.Grid,'HTMLSource',html,'Tag','assistant-transcript', ...
                'DataChangedFcn',@(~,event)obj.receive(event.Data));
            obj.Transcript.Layout.Row = 1; obj.Transcript.Layout.Column = [1 2];
            obj.renderChat();
            example = uibutton(obj.Grid,'Text','Use Example','ButtonPushedFcn',@(~,~)obj.useExample());
            example.Layout.Row = 2; example.Layout.Column = 1;
            obj.Pipeline = uibutton(obj.Grid,'Text','Open Pipeline','Enable','off', ...
                'ButtonPushedFcn',@(~,~)obj.openPipeline());
            obj.Pipeline.Layout.Row = 2; obj.Pipeline.Layout.Column = 2;
            settingsButton = uibutton(obj.Grid,'Text','Settings...','Tag','assistant-settings', ...
                'ButtonPushedFcn',@(~,~)obj.showSettings());
            settingsButton.Layout.Row = 3; settingsButton.Layout.Column = 2;
            obj.ProviderLabel = uilabel(obj.Grid,'Text',obj.providerText(),'Tag','assistant-provider-label');
            obj.ProviderLabel.Layout.Row = 3; obj.ProviderLabel.Layout.Column = 1;
        end
        function delete(obj)
            if isgraphics(obj.SettingsWindow), delete(obj.SettingsWindow); end
            if isgraphics(obj.Grid), delete(obj.Grid); end
        end
    end
    methods (Access=private)
        function restoreSettings(obj)
            saved = getpref(obj.PreferenceGroup,obj.PreferenceName,struct());
            if ~isstruct(saved) || ~isscalar(saved) || ~all(isfield(saved,{'provider','model','budget'}))
                return;
            end
            if ischar(saved.provider) && any(strcmp(saved.provider,{'Simulated','OpenAI',obj.HubProvider})) && ...
                    ischar(saved.model) && isrow(saved.model) && ~isempty(strtrim(saved.model)) && ...
                    detecdivui.AssistantIntent.validBudget(saved.budget)
                obj.Settings = struct('provider',saved.provider,'model',saved.model);
                obj.Budget = saved.budget;
            end
        end
        function label = providerText(obj)
            if strcmp(obj.Settings.provider,'OpenAI')
                label = ['OpenAI · ' obj.Settings.model];
            elseif strcmp(obj.Settings.provider,obj.HubProvider)
                label = obj.HubProvider;
            elseif isequal(obj.Provider,@detecdivui.AssistantIntent.mock)
                label = 'Simulated provider';
            else
                label = 'Custom provider';
            end
        end
        function label = keyButtonText(obj)
            label = 'Set API Key...';
            if isSecret(obj.OpenAISecret), label = 'Replace Saved Key...'; end
        end
        function setKey(obj,button,window)
            try
                setSecret(obj.OpenAISecret,Overwrite=true);
                if isgraphics(button), button.Text = obj.keyButtonText(); end
            catch
                if isgraphics(window)
                    uialert(window,'The MATLAB vault could not save the key.','OpenAI API Key');
                end
            end
        end
        function showSettings(obj)
            if isgraphics(obj.SettingsWindow), figure(obj.SettingsWindow); return; end
            window = uifigure('Name','Assistant Settings','Position',[200 200 520 330], ...
                'Tag','assistant-settings-window');
            obj.SettingsWindow = window;
            grid = uigridlayout(window,[8 2],'RowHeight',{28,28,28,28,28,34,32,32}, ...
                'ColumnWidth',{135,'1x'},'Padding',[12 12 12 12]);
            uilabel(grid,'Text','Provider');
            provider = uidropdown(grid,'Items',{'Simulated','OpenAI',obj.HubProvider},'Value',obj.Settings.provider, ...
                'Tag','assistant-settings-provider');
            uilabel(grid,'Text','OpenAI model');
            model = uieditfield(grid,'text','Value',obj.Settings.model,'Tag','assistant-settings-model');
            uilabel(grid,'Text','OpenAI API key');
            keyButton = uibutton(grid,'Text',obj.keyButtonText(),'Tag','assistant-settings-key', ...
                'Tooltip','Open the MATLAB vault prompt. Saving there takes effect immediately.', ...
                'ButtonPushedFcn',@(button,~)obj.setKey(button,window));
            uilabel(grid,'Text','Input budget');
            input = uieditfield(grid,'numeric','Value',obj.Budget.inputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on','Tag','assistant-settings-input-budget');
            uilabel(grid,'Text','Output budget');
            output = uieditfield(grid,'numeric','Value',obj.Budget.outputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on','Tag','assistant-settings-output-budget');
            hubStatus = uilabel(grid,'Text','','WordWrap','on','Tag','assistant-hub-status');
            hubStatus.Layout.Row = 6; hubStatus.Layout.Column = [1 2];
            hubButton = uibutton(grid,'Text','Connect to Detective Hub…','Tag','assistant-hub-connect', ...
                'ButtonPushedFcn',@(~,~)connectOrCheck());
            hubButton.Layout.Row = 7; hubButton.Layout.Column = [1 2];
            button = uibutton(grid,'Text','Apply','Tag','assistant-settings-apply', ...
                'ButtonPushedFcn',@(~,~)apply());
            button.Layout.Row = 8; button.Layout.Column = 2;
            status = struct('connected',false,'ready',false);
            provider.ValueChangedFcn = @(~,~)providerChanged();
            providerChanged();

            function providerChanged()
                usingHub = strcmp(provider.Value,obj.HubProvider);
                model.Enable = ~usingHub;
                keyButton.Enable = ~usingHub;
                hubStatus.Visible = usingHub;
                hubButton.Visible = usingHub;
                button.Enable = true;
                if usingHub, checkHub(); end
            end
            function checkHub()
                hubStatus.Text = 'Checking Detective Hub…';
                hubButton.Enable = false;
                button.Enable = false;
                provider.Enable = false;
                drawnow;
                if ~isgraphics(window), return; end
                status = detecdivui.AssistantHub.status(obj.Viewer.Hub.settings());
                if ~isgraphics(window), return; end
                hubStatus.Text = status.message;
                if status.connected
                    hubButton.Text = 'Check Qwen Again';
                else
                    hubButton.Text = 'Connect to Detective Hub…';
                end
                hubButton.Enable = true;
                provider.Enable = true;
                button.Enable = status.ready;
            end
            function connectOrCheck()
                if ~status.connected
                    obj.Viewer.Hub.connect(window);
                end
                if isgraphics(window), checkHub(); end
            end
            function apply()
                if strcmp(provider.Value,obj.HubProvider) && ~status.ready, return; end
                chosenModel = strtrim(model.Value);
                if isempty(chosenModel)
                    uialert(window,'Enter an OpenAI model.','Assistant Settings'); return;
                end
                if strcmp(provider.Value,'OpenAI') && ~isSecret(obj.OpenAISecret)
                    uialert(window,'Use Set API Key to save your OpenAI key.','Assistant Settings'); return;
                end
                budget = struct('inputTokens',input.Value,'outputTokens',output.Value);
                settings = struct('provider',provider.Value,'model',chosenModel);
                saved = settings;
                saved.budget = budget;
                try
                    setpref(obj.PreferenceGroup,obj.PreferenceName,saved);
                catch
                    uialert(window,'Detective could not save the assistant preferences.','Assistant Settings'); return;
                end
                obj.Settings = settings;
                obj.Budget = budget;
                if strcmp(settings.provider,'Simulated'), obj.Provider = @detecdivui.AssistantIntent.mock; end
                obj.ProviderLabel.Text = obj.providerText();
                delete(window); obj.SettingsWindow = [];
            end
        end
        function useExample(obj)
            if obj.Busy, return; end
            obj.ExampleRevision = obj.ExampleRevision + 1;
            obj.renderChat();
        end
        function openPipeline(obj)
            obj.Viewer.Host.focusWidget('Pipeline');
        end
        function receive(obj,event)
            if obj.Busy || ~isstruct(event) || ~isscalar(event) || ...
                    ~all(isfield(event,{'event','prompt'})) || ~strcmp(event.event,'submit') || ...
                    ~ischar(event.prompt) || ~isrow(event.prompt)
                return;
            end
            prompt = strtrim(event.prompt);
            if ~isempty(prompt), obj.submit(prompt); end
        end
        function renderChat(obj)
            obj.Transcript.Data = struct('messages',{num2cell(obj.Messages)},'busy',obj.Busy, ...
                'exampleRevision',obj.ExampleRevision,'example',detecdivui.AssistantIntent.example());
        end
        function appendMessage(obj,role,message)
            obj.Messages(end+1) = struct('role',role,'text',message);
            obj.Messages = obj.Messages(max(1,end-19):end);
        end
        function submit(obj,prompt)
            obj.Busy = true;
            finish = onCleanup(@()obj.endSubmit());
            obj.LastResult = []; obj.Pipeline.Enable = 'off';
            obj.appendMessage('user',prompt);
            obj.renderChat();
            drawnow;
            if ~isvalid(obj), return; end
            try
                target = obj.Viewer.assistantTarget();
                dispatch = @(action,argument)obj.Viewer.runAssistantAction(action,target,argument);
                if strcmp(obj.Settings.provider,obj.HubProvider)
                    [message,result] = detecdivui.AssistantHub.chat(prompt,obj.Viewer.Hub.settings(),obj.Budget,dispatch);
                elseif strcmp(obj.Settings.provider,'OpenAI')
                    assert(isSecret(obj.OpenAISecret),'detecdivui:AssistantKey', ...
                        'Save an OpenAI API key in Assistant Settings.');
                    key = char(getSecret(obj.OpenAISecret));
                    [message,result] = detecdivui.AssistantOpenAI.chat(prompt,obj.Settings.model, ...
                        key,obj.Budget,dispatch);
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
            obj.appendMessage('assistant',message);
        end
        function endSubmit(obj)
            if ~isvalid(obj), return; end
            obj.Busy = false;
            obj.renderChat();
        end
    end
end
