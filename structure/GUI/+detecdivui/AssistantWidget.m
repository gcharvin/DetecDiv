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
        Settings = struct('provider','Simulated','models', ...
            struct('OpenAI','gpt-6.1-terra','Cohere','command-r7b-12-2024','ChatGPT',''))
    end
    properties (Constant,Access=private)
        PreferenceGroup = 'DetecDivUI'
        PreferenceName = 'AssistantSettings'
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
            if ~isstruct(saved) || ~isscalar(saved) || ~all(isfield(saved,{'provider','budget'}))
                return;
            end
            if ~ischar(saved.provider) || ~any(strcmp(saved.provider,obj.providers())) || ...
                    ~detecdivui.AssistantIntent.validBudget(saved.budget)
                return;
            end
            models = obj.Settings.models;
            if isfield(saved,'models') && isstruct(saved.models) && isscalar(saved.models)
                for name = fieldnames(models)'
                    field = name{1};
                    if isfield(saved.models,field) && obj.validModel(saved.models.(field))
                        models.(field) = strtrim(saved.models.(field));
                    end
                end
            elseif isfield(saved,'model') && obj.validModel(saved.model)
                models.OpenAI = strtrim(saved.model);
            end
            obj.Settings = struct('provider',saved.provider,'models',models);
            obj.Budget = saved.budget;
        end
        function names = providers(obj)
            names = [{'Simulated'},fieldnames(obj.Settings.models)',{obj.HubProvider}];
        end
        function valid = validModel(~,model)
            valid = ischar(model) && isrow(model) && ~isempty(strtrim(model));
        end
        function name = secretName(~,provider)
            name = ['DetecDivUI/' provider 'APIKey'];
        end
        function label = providerText(obj)
            provider = obj.Settings.provider;
            if isfield(obj.Settings.models,provider)
                label = [provider ' · ' obj.Settings.models.(provider)];
            elseif strcmp(provider,obj.HubProvider)
                label = obj.HubProvider;
            elseif isequal(obj.Provider,@detecdivui.AssistantIntent.mock)
                label = 'Simulated provider';
            else
                label = 'Custom provider';
            end
        end
        function label = keyButtonText(obj,provider)
            label = 'Set API Key...';
            if isSecret(obj.secretName(provider)), label = 'Replace Saved Key...'; end
        end
        function setKey(obj,provider,button,window)
            try
                setSecret(obj.secretName(provider),Overwrite=true);
                if isgraphics(button), button.Text = obj.keyButtonText(provider); end
            catch
                if isgraphics(window)
                    uialert(window,'The MATLAB vault could not save the key.','API Key');
                end
            end
        end
        function [message,result] = remoteChat(obj,prompt,provider,model,budget,dispatch)
            if strcmp(provider,'ChatGPT')
                [message,result] = detecdivui.AssistantChatGPT.chat(prompt,model,budget,dispatch);
                return;
            end
            if strcmp(provider,obj.HubProvider)
                [message,result] = detecdivui.AssistantHub.chat(prompt,obj.Viewer.Hub.settings(),budget,dispatch);
                return;
            end
            secret = obj.secretName(provider);
            assert(isSecret(secret),'detecdivui:AssistantKey','Save your %s API key in Assistant Settings.',provider);
            key = char(getSecret(secret));
            if strcmp(provider,'OpenAI')
                [message,result] = detecdivui.AssistantOpenAI.chat(prompt,model,key,budget,dispatch);
            else
                [message,result] = detecdivui.AssistantCohere.chat(prompt,model,key,budget,dispatch);
            end
        end
        function showSettings(obj)
            if isgraphics(obj.SettingsWindow), figure(obj.SettingsWindow); return; end
            window = uifigure('Name','Assistant Settings','Position',[200 200 510 300], ...
                'Tag','assistant-settings-window');
            obj.SettingsWindow = window;
            grid = uigridlayout(window,[7 2],'ColumnWidth',{135,'1x'}, ...
                'Padding',[12 12 12 12],'RowSpacing',6);
            uilabel(grid,'Text','Provider');
            provider = uidropdown(grid,'Items',obj.providers(),'Value',obj.Settings.provider, ...
                'Tag','assistant-settings-provider');
            modelLabel = uilabel(grid,'Text','Model');
            model = uieditfield(grid,'text','Tag','assistant-settings-model');
            keyLabel = uilabel(grid,'Text','API key');
            key = uibutton(grid,'Tag','assistant-settings-key', ...
                'ButtonPushedFcn',@(~,~)accountAction());
            uilabel(grid,'Text','Input budget');
            input = uieditfield(grid,'numeric','Value',obj.Budget.inputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on','Tag','assistant-settings-input-budget');
            outputLabel = uilabel(grid,'Text','Output budget');
            output = uieditfield(grid,'numeric','Value',obj.Budget.outputTokens,'Limits',[1 Inf], ...
                'RoundFractionalValues','on','Tag','assistant-settings-output-budget');
            statusLabel = uilabel(grid,'Text','','WordWrap','on','Tag','assistant-settings-status');
            statusLabel.Layout.Row = 6; statusLabel.Layout.Column = [1 2];
            actions = uigridlayout(grid,[1 3],'RowHeight',{'1x'}, ...
                'ColumnWidth',{'fit','1x',95},'Padding',[0 0 0 0]);
            actions.Layout.Row = 7; actions.Layout.Column = [1 2];
            testButton = uibutton(actions,'Text','Test Model','Tag','assistant-settings-test', ...
                'ButtonPushedFcn',@(~,~)testModel());
            connect = uibutton(actions,'Text','Connect to Detective Hub…','Tag','assistant-hub-connect', ...
                'ButtonPushedFcn',@(~,~)secondaryAction());
            connect.Layout.Column = 2;
            applyButton = uibutton(actions,'Text','Apply','Tag','assistant-settings-apply', ...
                'ButtonPushedFcn',@(~,~)apply());
            applyButton.Layout.Column = 3;
            picker = uidropdown(grid,'Items',{'—'},'Tag','assistant-settings-chatgpt-model', ...
                'Visible','off','Tooltip','Models available to the connected ChatGPT account.');
            picker.Layout.Row = 2; picker.Layout.Column = 2;
            models = obj.Settings.models;
            selected = '';
            hubStatus = [];
            chatGPTStatus = '';
            chatGPTSlugs = {};
            provider.ValueChangedFcn = @(~,~)providerChanged();
            model.ValueChangedFcn = @(~,~)showStatus();
            picker.ValueChangedFcn = @(~,~)showStatus();
            input.ValueChangedFcn = @(~,~)showStatus();
            output.ValueChangedFcn = @(~,~)showStatus();
            providerChanged();

            function providerChanged()
                rememberModel();
                selected = provider.Value;
                usingChatGPT = strcmp(selected,'ChatGPT');
                hasKey = isfield(models,selected) && ~usingChatGPT;
                usingHub = strcmp(selected,obj.HubProvider);
                hasModel = hasKey || usingHub || usingChatGPT;
                hasAccount = hasKey || usingChatGPT;
                hasOutputBudget = ~usingHub && ~usingChatGPT;
                modelLabel.Visible = hasModel;
                model.Visible = hasKey || usingHub;
                model.Editable = hasKey;
                picker.Visible = usingChatGPT;
                keyLabel.Visible = hasAccount;
                key.Visible = hasAccount;
                outputLabel.Visible = hasOutputBudget;
                output.Visible = hasOutputBudget;
                grid.RowHeight = {28,28*hasModel,28*hasAccount,28,28*hasOutputBudget,'1x',32};
                connect.Visible = false;
                if usingChatGPT
                    connect.Text = 'Sign out of ChatGPT';
                    connect.Tag = 'assistant-settings-chatgpt-signout';
                else
                    connect.Text = 'Connect to Detective Hub…';
                    connect.Tag = 'assistant-hub-connect';
                end
                keyLabel.Text = 'API key';
                key.Tooltip = 'Open the MATLAB vault prompt. Saving there takes effect immediately.';
                model.Value = '';
                if hasKey
                    model.Value = models.(selected);
                    key.Text = obj.keyButtonText(selected);
                end
                if usingHub
                    checkHub();
                elseif usingChatGPT
                    keyLabel.Text = 'Account';
                    key.Tooltip = 'Open the ChatGPT authorization page in your browser.';
                    checkChatGPT();
                else
                    showStatus();
                end
            end
            function rememberModel()
                if strcmp(selected,'ChatGPT')
                    if any(strcmp(picker.Value,chatGPTSlugs)), models.ChatGPT = picker.Value; end
                elseif ~isempty(selected) && isfield(models,selected) && obj.validModel(model.Value)
                    models.(selected) = strtrim(model.Value);
                end
            end
            function budget = currentBudget()
                budget = struct('inputTokens',input.Value,'outputTokens',output.Value);
            end
            function showStatus()
                if strcmp(selected,obj.HubProvider)
                    statusLabel.Text = hubStatus.message;
                elseif strcmp(selected,'ChatGPT')
                    statusLabel.Text = chatGPTStatus;
                elseif isfield(models,selected) && ~isSecret(obj.secretName(selected))
                    statusLabel.Text = 'Set an API key to test this model.';
                elseif strcmp(selected,'Simulated')
                    statusLabel.Text = 'Local simulation';
                else
                    statusLabel.Text = 'Ready to test';
                end
            end
            function accountAction()
                if ~strcmp(selected,'ChatGPT')
                    obj.setKey(selected,key,window);
                    if isgraphics(window), showStatus(); end
                    return;
                end
                busy = startCheck('Complete sign-in and authorization in your browser…');
                if ~isgraphics(window), return; end
                try
                    detecdivui.AssistantChatGPT.signIn(@()isgraphics(window));
                    if isgraphics(window), refreshChatGPT(); end
                catch err
                    if isgraphics(window), statusLabel.Text = err.message; end
                end
            end
            function secondaryAction()
                if strcmp(selected,'ChatGPT'), disconnectChatGPT(); else, connectHub(); end
            end
            function disconnectChatGPT()
                busy = startCheck('Signing out of ChatGPT…');
                if ~isgraphics(window), return; end
                try
                    message = detecdivui.AssistantChatGPT.signOut();
                    refreshChatGPT();
                    chatGPTStatus = message;
                    showStatus();
                catch err
                    statusLabel.Text = err.message;
                end
            end
            function checkChatGPT()
                busy = startCheck('Checking ChatGPT account…');
                if isgraphics(window), refreshChatGPT(); end
            end
            function refreshChatGPT()
                rememberModel();
                chatGPTSlugs = {};
                picker.ItemsData = [];
                picker.Items = {'—'};
                key.Text = 'Continue with ChatGPT';
                connect.Visible = false;
                try
                    account = detecdivui.AssistantChatGPT.account();
                    connect.Visible = account.signedIn;
                    if account.enabled
                        key.Text = 'Reconnect ChatGPT…';
                        [labels,chatGPTSlugs] = detecdivui.AssistantChatGPT.models();
                        chatGPTStatus = ['Connected as ' account.label '.'];
                        if isempty(chatGPTSlugs)
                            chatGPTStatus = [chatGPTStatus ' No selectable models are available.'];
                        else
                            picker.Items = labels;
                            picker.ItemsData = chatGPTSlugs;
                            if any(strcmp(models.ChatGPT,chatGPTSlugs)), picker.Value = models.ChatGPT; end
                        end
                    elseif account.signedIn
                        key.Text = 'Authorize ChatGPT plan…';
                        chatGPTStatus = ['Signed in as ' account.label '. Authorize plan usage to select a model.'];
                    else
                        chatGPTStatus = 'Sign in and authorize Detective to use your ChatGPT plan.';
                    end
                catch err
                    chatGPTStatus = err.message;
                end
                showStatus();
            end
            function checkHub()
                busy = startCheck('Checking Detective Hub…');
                if ~isgraphics(window), return; end
                try
                    refreshHub();
                    showStatus();
                catch err
                    statusLabel.Text = ['Check failed. ' err.message];
                end
            end
            function refreshHub()
                hubStatus = detecdivui.AssistantHub.status(obj.Viewer.Hub.settings());
                model.Value = hubStatus.model;
                connect.Visible = ~hubStatus.connected;
            end
            function connectHub()
                obj.Viewer.Hub.connect(window);
                if isgraphics(window), checkHub(); end
            end
            function testModel()
                busy = startCheck('Testing model…');
                if ~isgraphics(window), return; end
                budget = currentBudget();
                try
                    if strcmp(selected,'Simulated')
                        action = detecdivui.AssistantIntent.resolve('List channels',@detecdivui.AssistantIntent.mock,budget);
                        assert(strcmp(action,'list_channels'),'detecdivui:AssistantTest','Unexpected response.');
                        statusLabel.Text = 'Test passed. Local simulation answered.';
                        return;
                    end
                    chosenModel = strtrim(model.Value);
                    if strcmp(selected,'ChatGPT')
                        if ~any(strcmp(picker.Value,chatGPTSlugs)), refreshChatGPT(); end
                        if ~any(strcmp(picker.Value,chatGPTSlugs)), return; end
                        chosenModel = picker.Value;
                    elseif strcmp(selected,obj.HubProvider)
                        refreshHub();
                        if ~hubStatus.ready, showStatus(); return; end
                    else
                        assert(obj.validModel(model.Value),'detecdivui:AssistantModel','Enter a model name.');
                    end
                    answer = obj.remoteChat('Reply with the single word DETECTIVE_OK.', ...
                        selected,chosenModel,budget,[]);
                    if contains(answer,'DETECTIVE_OK','IgnoreCase',true)
                        statusLabel.Text = 'Test passed. Model answered.';
                        if strcmp(selected,'ChatGPT'), statusLabel.Text = [chatGPTStatus ' ' statusLabel.Text]; end
                    else
                        statusLabel.Text = ['Test failed. ' answer];
                    end
                catch err
                    statusLabel.Text = ['Test failed. ' err.message];
                end
            end
            function finish = startCheck(message)
                statusLabel.Text = message;
                controls = {provider,model,picker,key,input,output,testButton,connect,applyButton};
                for control = controls, control{1}.Enable = 'off'; end
                finish = onCleanup(@()endCheck(controls));
                drawnow;
            end
            function endCheck(controls)
                if ~isgraphics(window), return; end
                for control = controls, control{1}.Enable = 'on'; end
            end
            function apply()
                if strcmp(selected,'ChatGPT')
                    if ~any(strcmp(picker.Value,chatGPTSlugs))
                        uialert(window,'Connect a ChatGPT account and select one of its models.','Assistant Settings'); return;
                    end
                elseif isfield(models,selected)
                    if ~obj.validModel(model.Value)
                        uialert(window,'Enter a model name.','Assistant Settings'); return;
                    end
                    if ~isSecret(obj.secretName(selected))
                        uialert(window,'Use Set API Key to save your key.','Assistant Settings'); return;
                    end
                end
                rememberModel();
                settings = struct('provider',selected,'models',models);
                budget = currentBudget();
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
                provider = obj.Settings.provider;
                if ~strcmp(provider,'Simulated')
                    model = '';
                    if isfield(obj.Settings.models,provider), model = obj.Settings.models.(provider); end
                    [message,result] = obj.remoteChat(prompt,provider,model,obj.Budget,@dispatch);
                else
                    state = obj.Viewer.agentState();
                    [action,argument] = detecdivui.AssistantIntent.resolve(prompt,obj.Provider,obj.Budget,state);
                    result = dispatch(action,argument);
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

            function reply = dispatch(action,argument)
                [reply,target] = obj.Viewer.runAssistantAction(action,target,argument);
            end
        end
        function endSubmit(obj)
            if ~isvalid(obj), return; end
            obj.Busy = false;
            obj.renderChat();
        end
    end
end
