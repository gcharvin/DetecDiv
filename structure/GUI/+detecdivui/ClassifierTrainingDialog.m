classdef ClassifierTrainingDialog < handle
    % Configure and monitor a classifier-scoped training or test run.
    properties (SetAccess = private)
        Figure
    end
    properties (Access = private)
        Owner
        Selection
        Heading
        Target
        Parameters
        Bindings
        Start
        Summary
        Monitor
        Entry = []
        Phase = ''
        Submission = []
        Lock = []
    end
    methods
        function obj = ClassifierTrainingDialog(owner,selection)
            obj.Owner = owner;
            obj.Selection = selection;
            testing = strcmp(selection.intent,'validate');
            title = 'Training'; if testing, title = 'Test'; end
            obj.Figure = uifigure('Name',['Classifier ' title],'Position',[180 160 650 470], ...
                'Tag','classifier-training-dialog','CloseRequestFcn',@(~,~)obj.close());
            root = uigridlayout(obj.Figure,[5 1],'RowHeight',{24,28,28,24,'1x'});
            obj.Heading = uilabel(root,'Interpreter','none','FontWeight','bold');
            row = uigridlayout(root,[1 4],'Padding',[0 0 0 0], ...
                'ColumnWidth',{108,'1x',145,135});
            uilabel(row,'Text',[title ' on']);
            scope = 'Training'; if testing, scope = 'Inference'; end
            obj.Target = uidropdown(row,'Items',{'Local','Hub'},'ItemsData',{'local','hub'}, ...
                'Value',classifierDefaultExecutionTarget(selection.source.path),'Tag','classifier-training-target');
            obj.Parameters = uibutton(row,'Text',[scope ' Parameters...'], ...
                'ButtonPushedFcn',@(~,~)obj.edit([scope ' Parameters']));
            obj.Bindings = uibutton(row,'Text',[scope ' Bindings...'], ...
                'ButtonPushedFcn',@(~,~)obj.edit([scope ' Bindings']));
            obj.Start = uibutton(root,'Text','Format & Train','Tag','classifier-training-start', ...
                'Tooltip','Rebuild the training dataset locally, then launch training on the selected target.', ...
                'ButtonPushedFcn',@(~,~)obj.start());
            if testing
                obj.Start.Text = 'Run Test';
                obj.Start.Tooltip = 'Run inference on the test set and save predictions in the run folder.';
            end
            obj.Summary = uilabel(root,'Text','','Interpreter','none','Tag','classifier-training-summary');
            panel = uipanel(root,'Title','Monitor');
            obj.Monitor = detecdivui.RunMonitor(panel);
            obj.show(selection);
        end
        function yes = matches(obj,source,intent)
            yes = isequal(obj.Selection.source,source) && strcmp(obj.Selection.intent,intent);
        end
        function show(obj,selection)
            if isempty(obj.Phase), obj.Selection = selection; end
            subset = 'training'; if strcmp(obj.Selection.intent,'validate'), subset = 'test'; end
            obj.Heading.Text = sprintf('%s / %d %s ROI(s)', ...
                char(string(obj.Selection.source.strid)),numel(obj.Selection.indices),subset);
            obj.Figure.Visible = 'on';
            figure(obj.Figure);
        end
        function detach(obj)
            obj.Owner = [];
            if isempty(obj.Phase)
                delete(obj);
            else
                obj.Figure.Visible = 'on';
            end
        end
        function delete(obj)
            if ~isempty(obj.Lock), detecdiv_local_run_lock('release',obj.Lock.token); end
            if ~isempty(obj.Monitor) && isvalid(obj.Monitor), delete(obj.Monitor); end
            if isgraphics(obj.Figure), delete(obj.Figure); end
        end
    end
    methods (Access = private)
        function close(obj)
            if isempty(obj.Phase)
                delete(obj);
            elseif ~isempty(obj.Owner) && isvalid(obj.Owner)
                obj.Figure.Visible = 'off';
            end
        end
        function edit(obj,scope)
            try
                obj.Owner.editTrainingSettings(obj.Selection,scope);
            catch err
                obj.showStatus(err.message);
            end
        end
        function start(obj)
            if ~isempty(obj.Phase), return; end
            obj.Phase = 'format';
            obj.controls(false);
            obj.Entry = [];
            try
                classifier = obj.Selection.source;
                target = obj.Target.Value;
                hub = [];
                if strcmp(target,'hub')
                    hub = detecdiv_hub_settings_get();
                    assert(strcmp(classifierDefaultExecutionTarget(classifier.path,hub),'hub'), ...
                        'detecdiv:ClassifierTrainingHubPath', ...
                        'Hub requires a shared classifier folder mapped to the worker. Choose Local or update the Hub path mapping.');
                end
                intent = obj.Selection.intent;
                runId = [intent '_' char(string(classifier.strid)) '_' char(datetime('now','Format','yyyyMMdd_HHmmssSSS'))];
                obj.Lock = detecdiv_local_run_lock('acquire',classifier.path,runId);
                [run,snapshot] = obj.Owner.prepareTraining(obj.Selection,target,runId);
                obj.Entry = obj.Monitor.begin(char(string(classifier.strid)),run,target);
                if strcmp(intent,'validate')
                    obj.submit(run,snapshot,target,hub,'');
                    return;
                end
                obj.Monitor.stage(obj.Entry,'Formatting','Formatting the training dataset locally.');
                obj.showStatus('Formatting reviewed training frames...');
                formatRun = pipelineRun('',runId,1);
                formatRun.path = fullfile(run.path,'format');
                formatRun.templateId = run.templateId;
                formatRun.templatePath = run.templatePath;
                formatRun.pipelineRef = run.pipelineRef;
                formatRun.targetRef = run.targetRef;
                formatRun.ctx = run.ctx;
                formatRun.ctx.run.paths.run_path = formatRun.path;
                obj.Submission = detecdiv_local_submit_pipeline_run(formatRun,[],snapshot, ...
                    'FormatClassifierTraining',true,'PoolSize',0,'TemplateSnapshotPath',snapshot, ...
                    'EventCallback',@(event)obj.event('format',event), ...
                    'CompletionCallback',@(result,~,~)obj.formatted(run,snapshot,target,hub,result));
            catch err
                obj.finish('failed',err.message);
            end
        end
        function formatted(obj,run,snapshot,target,hub,result)
            if ~isvalid(obj), return; end
            if ~strcmpi(result.status,'done')
                obj.showStatus('Formatting did not complete.');
                obj.finish(result.status,result.error);
                return;
            end
            if isfield(result.summary,'dataSeriesNames')
                run.ctx.dataSeriesNames = result.summary.dataSeriesNames;
            end
            message = obj.summaryText(result.summary);
            obj.showStatus(message);
            obj.submit(run,snapshot,target,hub,message);
        end
        function submit(obj,run,snapshot,target,hub,message)
            obj.Phase = 'execution';
            obj.Monitor.stage(obj.Entry,'Submitting',strtrim([message newline 'Submitting to ' target '.']));
            try
                if strcmp(target,'hub')
                    [job,run] = detecdiv_hub_submit_pipeline_run(run,[],'Hub',hub);
                    obj.Monitor.startHub(obj.Entry,job,run.path,hub,@(state)obj.hubStatus(state));
                else
                    obj.Submission = detecdiv_local_submit_pipeline_run(run,[],snapshot, ...
                        'TemplateSnapshotPath',snapshot, ...
                        'EventCallback',@(event)obj.event('execution',event), ...
                        'CompletionCallback',@(result,~,~)obj.finish(result.status,result.error));
                    obj.Monitor.queued(obj.Entry);
                end
            catch err
                obj.finish('failed',err.message);
            end
        end
        function event(obj,phase,event)
            if isvalid(obj) && strcmp(obj.Phase,phase)
                obj.Monitor.localEvent(obj.Entry,event);
            end
        end
        function hubStatus(obj,state)
            if ~isvalid(obj), return; end
            if any(strcmpi(state,{'done','failed','cancelled','canceled','completed','error'}))
                obj.release();
            end
        end
        function finish(obj,state,message)
            if ~isvalid(obj), return; end
            if isempty(obj.Entry)
                obj.showStatus(message);
            else
                obj.Monitor.finish(obj.Entry,state,message);
            end
            obj.release();
        end
        function release(obj)
            if ~isempty(obj.Lock), detecdiv_local_run_lock('release',obj.Lock.token); end
            obj.Lock = [];
            obj.Submission = [];
            obj.Phase = '';
            obj.controls(~isempty(obj.Owner) && isvalid(obj.Owner));
        end
        function controls(obj,enabled)
            set([obj.Target; obj.Parameters; obj.Bindings; obj.Start], ...
                'Enable',matlab.lang.OnOffSwitchState(enabled));
        end
        function showStatus(obj,message)
            obj.Summary.Text = message;
            obj.Summary.Tooltip = message;
        end
    end
    methods (Static, Access = private)
        function text = summaryText(summary)
            parts = {};
            if isfield(summary,'outputCount')
                parts{end+1} = sprintf('%d %s',summary.outputCount,summary.outputUnit);
            end
            counts = {'framebankFrames','image-bank frames'; 'objectCount','objects'; ...
                'rows','rows'; 'skippedEmptyMaskFrames','empty-mask frames skipped'};
            for k = 1:size(counts,1)
                if isfield(summary,counts{k,1})
                    parts{end+1} = sprintf('%d %s',summary.(counts{k,1}),counts{k,2}); %#ok<AGROW>
                end
            end
            text = 'Training data formatted.';
            if ~isempty(parts), text = ['Formatted ' strjoin(parts,', ') '.']; end
        end
    end
end
