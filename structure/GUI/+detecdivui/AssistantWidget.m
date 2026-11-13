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
        Viewer
        Provider
        Budget
        Busy = false
    end
    methods
        function obj = AssistantWidget(parent,viewer,provider,budget)
            obj.Viewer = viewer;
            obj.Provider = provider;
            obj.Budget = budget;
            obj.Grid = uigridlayout(parent,[3 3],'RowHeight',{'1x',26,26}, ...
                'ColumnWidth',{'1x','fit','fit'},'Padding',[8 8 8 8]);
            intro = {'Ask about BF, contours or segmentation for the active ROI.'};
            if isequal(provider,@detecdivui.AssistantIntent.mock), intro = [{'Simulated provider'} intro]; end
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
        end
        function delete(obj)
            if isgraphics(obj.Grid), delete(obj.Grid); end
        end
    end
    methods (Access=private)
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
                state = obj.Viewer.agentState();
                action = detecdivui.AssistantIntent.resolve(prompt,obj.Provider,obj.Budget,state);
                result = obj.Viewer.runAssistantAction(action,target);
                if ~isvalid(obj), return; end
                obj.LastResult = result;
                if result.prepared, obj.Pipeline.Enable = 'on'; end
                message = result.message;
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
