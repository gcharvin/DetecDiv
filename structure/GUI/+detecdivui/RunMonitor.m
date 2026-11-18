classdef RunMonitor < handle
    % Live console and progress for submissions made by this viewer.
    properties (SetAccess = private)
        Tab
    end
    properties (Access = private)
        Runs
        Status
        Console
        Entries = struct('label',{},'state',{},'message',{},'progress',{},'lines',{}, ...
            'hubDetail',{},'hubError',{},'subscription',{},'future',{},'queue',{},'listener',{},'drainTimer',{})
    end
    methods
        function obj = RunMonitor(parent)
            if isa(parent,'matlab.ui.container.TabGroup')
                obj.Tab = uitab(parent,'Title','Monitor','Tag','pipeline-monitor-tab');
                parent = obj.Tab;
            end
            grid = uigridlayout(parent,[3 1],'Padding',[4 4 4 4],'RowHeight',{26,24,'1x'});
            obj.Runs = uidropdown(grid,'Items',{'No runs launched'},'ItemsData',0, ...
                'Enable','off','Tag','pipeline-monitor-runs','ValueChangedFcn',@(~,~)obj.render());
            obj.Status = uilabel(grid,'Text','','Interpreter','none','Tag','pipeline-monitor-status');
            obj.Console = uitextarea(grid,'Editable','off','FontName','Consolas','Tag','pipeline-monitor-console');
        end
        function index = begin(obj,project,run,target)
            label = sprintf('%s / %s (%s)',project,run.runId,target);
            obj.Entries(end+1) = struct('label',label,'state','Submitting','message','', ...
                'progress',[],'lines',{{}},'hubDetail','','hubError','','subscription','', ...
                'future',[],'queue',[],'listener',[],'drainTimer',[]);
            index = numel(obj.Entries);
            order = index:-1:1;
            obj.Runs.ItemsData = [];
            obj.Runs.Items = matlab.lang.makeUniqueStrings({obj.Entries(order).label});
            obj.Runs.ItemsData = order;
            obj.Runs.Value = index;
            obj.Runs.Enable = 'on';
            if isgraphics(obj.Tab), obj.Tab.Parent.SelectedTab = obj.Tab; end
            obj.append(index,['Submitting ' label]);
        end
        function stage(obj,index,state,message)
            obj.Entries(index).state = state;
            obj.Entries(index).progress = [];
            obj.Entries(index).message = '';
            obj.append(index,message);
        end
        function queued(obj,index)
            if strcmp(obj.Entries(index).state,'Submitting')
                obj.Entries(index).state = 'Queued';
                obj.append(index,'Waiting for the local MATLAB process.');
            end
        end
        function localEvent(obj,index,event)
            if ~isvalid(obj), return; end
            if any(strcmp(obj.Entries(index).state,{'Submitting','Queued','submitted','queued'}))
                obj.Entries(index).state = 'Running';
            end
            switch event.kind
                case 'console'
                    obj.append(index,event.text);
                case 'progress'
                    obj.progress(index,event.data);
            end
        end
        function startHub(obj,index,job,runPath,hub,onStatus)
            obj.hubEvent(struct('ok',true,'data',job),index,onStatus);
            if obj.isTerminal(job.status), return; end
            try
                if ~isempty(runPath)
                    consolePath = fullfile(runPath,'worker_console.log');
                    progressPath = fullfile(runPath,'progress.json');
                    queue = parallel.pool.DataQueue;
                    listener = afterEach(queue,@(event)obj.localEvent(index,event));
                    obj.Entries(index).queue = queue;
                    obj.Entries(index).listener = listener;
                    obj.Entries(index).future = parfeval(backgroundPool,@detecdiv_local_watch_pipeline_result, ...
                        0,fullfile(runPath,'.hub_monitor_result_never.json'),parallel.pool.DataQueue, ...
                        7*24*60*60,consolePath,progressPath,queue);
                end
            catch err
                obj.releaseStream(index);
                obj.append(index,['Shared run files unavailable: ' err.message]);
            end
            try
                hub.timeout = min(5,double(hub.timeout));
                config = struct('hub',hub,'jobId',char(string(job.id)), ...
                    'periodSeconds',3,'maxIterations',Inf);
                obj.Entries(index).subscription = detecdiv_hub_broker('register','run_status',config, ...
                    struct('owner',obj,'method','hubEvent','args',{{index,onStatus}}));
            catch err
                obj.append(index,['Hub status connection unavailable: ' err.message]);
            end
        end
        function hubEvent(obj,payload,index,onStatus)
            if ~payload.ok
                message = payload.errorMessage;
                if ~strcmp(obj.Entries(index).hubError,message)
                    obj.Entries(index).hubError = message;
                    obj.append(index,['Hub status unavailable: ' message]);
                end
                return;
            end
            job = payload.data;
            state = char(string(job.status));
            entry = obj.Entries(index);
            obj.Entries(index).hubError = '';
            obj.Entries(index).state = state;
            if ~strcmp(entry.state,state)
                obj.append(index,['Hub: ' state]);
                onStatus(state);
            end
            result = obj.field(job,'result_json',struct());
            detail = obj.hubConsole(job,result);
            if ~strcmp(entry.hubDetail,detail)
                obj.Entries(index).hubDetail = detail;
                if ~isempty(entry.hubDetail) && startsWith(detail,entry.hubDetail)
                    detail = detail(numel(entry.hubDetail)+1:end);
                end
                obj.append(index,detail);
            end
            progress = obj.field(job,'progress',obj.field(job,'progress_value', ...
                obj.field(job,'progressValue',obj.field(result,'progress',[]))));
            if ~isempty(progress), obj.progress(index,progress); end
            if obj.isTerminal(state)
                obj.finish(index,state,'');
                obj.stopSubscription(index);
                if ~isempty(obj.Entries(index).future)
                    drain = timer('StartDelay',2,'ExecutionMode','singleShot', ...
                        'TimerFcn',@(~,~)obj.releaseStream(index));
                    obj.Entries(index).drainTimer = drain;
                    start(drain);
                end
            end
        end
        function finish(obj,index,state,message)
            if ~isvalid(obj), return; end
            obj.Entries(index).state = char(string(state));
            obj.Entries(index).message = '';
            if strcmpi(state,'done'), obj.Entries(index).progress = 1; end
            obj.append(index,['Run finished: ' char(string(state))]);
            obj.append(index,message);
        end
        function delete(obj)
            for index = 1:numel(obj.Entries)
                obj.stopSubscription(index);
                obj.releaseStream(index);
            end
        end
    end
    methods (Access = private)
        function progress(obj,index,data)
            if obj.isTerminal(obj.Entries(index).state), return; end
            value = data;
            if isstruct(data)
                value = obj.field(data,'value',obj.field(data,'nodeProgress',[]));
                message = obj.field(data,'message',obj.field(data,'last_train_line',''));
                if ~isempty(message)
                    obj.Entries(index).message = char(string(message));
                end
            end
            if isnumeric(value) && isscalar(value) && isfinite(value)
                if value > 1, value = value/100; end
                obj.Entries(index).progress = max(0,min(1,value));
            end
            obj.render();
        end
        function append(obj,index,text)
            if isempty(text), return; end
            lines = regexp(char(string(text)),'\r\n|\r|\n','split');
            if isempty(lines{end}), lines(end) = []; end
            saved = [obj.Entries(index).lines(:); lines(:)];
            obj.Entries(index).lines = saved(max(1,end-1999):end);
            obj.render();
        end
        function render(obj)
            if ~isgraphics(obj.Runs) || obj.Runs.Value == 0, return; end
            entry = obj.Entries(obj.Runs.Value);
            status = entry.state;
            if ~isempty(entry.progress), status = sprintf('%s · %.0f%%',status,100*entry.progress); end
            if ~isempty(entry.message), status = [status ' · ' entry.message]; end
            obj.Status.Text = status;
            obj.Status.Tooltip = status;
            if ~isequal(obj.Console.Value,entry.lines)
                obj.Console.Value = entry.lines;
                scroll(obj.Console,'bottom');
            end
        end
        function stopSubscription(obj,index)
            token = obj.Entries(index).subscription;
            if isempty(token), return; end
            obj.Entries(index).subscription = '';
            detecdiv_hub_broker('unregister',token);
        end
        function releaseStream(obj,index)
            entry = obj.Entries(index);
            if ~isempty(entry.drainTimer) && isvalid(entry.drainTimer), delete(entry.drainTimer); end
            if ~isempty(entry.future) && isvalid(entry.future), cancel(entry.future); end
            if ~isempty(entry.listener) && isvalid(entry.listener), delete(entry.listener); end
            obj.Entries(index).drainTimer = [];
            obj.Entries(index).future = [];
            obj.Entries(index).listener = [];
            obj.Entries(index).queue = [];
        end
    end
    methods (Static, Access = private)
        function value = field(s,key,fallback)
            value = fallback;
            if isstruct(s) && isscalar(s) && isfield(s,key) && ~isempty(s.(key)), value = s.(key); end
        end
        function yes = isTerminal(state)
            yes = any(strcmpi(state,{'done','failed','cancelled','canceled'}));
        end
        function detail = hubConsole(job,result)
            lines = {};
            for record = {job,result}
                for key = {'message','error','error_message','detail','stdout','stderr','log','worker_log','console'}
                    value = detecdivui.RunMonitor.field(record{1},key{1},'');
                    if (ischar(value) || isstring(value) && isscalar(value)) && ~isempty(value)
                        lines{end+1} = char(value); %#ok<AGROW>
                    end
                end
            end
            detail = strjoin(unique(lines,'stable'),newline);
        end
    end
end
