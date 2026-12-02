classdef PipelineWidget < handle
    % Dockable pipeline frontend using shared contracts, validation and execution.
    properties (SetAccess = private)
        Templates = {}
        Template = []
        LastReport = struct()
        LastOK = false
        Draft
        LastRunReview = struct()
        Graph
        RunGraph
        Setup
        Progress
        Monitor
        SettingsFigure
        CompactGraph
        Proposal = []
        Planner = []
        PlanHistory = struct('project',{},'event',{})
        RecentPipelines
    end
    properties
        OnStatus = []
        OnChanged = []
        OnDefineROIs = []
        OnTemplateOpened = []
    end
    properties (Access = private)
        Session
        Selector
        Target
        Scope
        Steps
        SelectedStep = 0
        ModuleLabel
        ClassifierLinkBar = []
        ClassifierLinkLabel
        LinkClassifierButton
        UnlinkClassifierButton
        Checks
        Runs
        RunObjects = []
        RunReviews = {}
        Inspect
        MoreRun
        RunSummary
        RunNodes
        RunIssues
        Save
        Validate
        DryRun
        Tabs
        StepsTab
        ChecksTab
        Status
        Busy = false
        RunTab
        SaveRun
        NewRun
        RunPicker
        RunState
        SettingsButton
        DefinitionContext = 0
        FollowTimer = []
        ProposalProject = []
        ApplyingProposal = false
        ProposalTemplate = []
        PlanHistoryFigure = []
        CompactTabs
        PipelineTab
        WorkflowTab % Compatibility alias for viewers created before the tab rename.
        CompactRunsTab
        CompactRuns
        UseRunPipeline
        RunsProject = []
        LibraryProject = []
        ProjectLibraries = struct('project',{},'templates',{},'active',{})
        OpenDialog = []
        RunTemplates = struct('project',{},'run',{},'template',{},'signature',{},'editor',{})
        LibraryTab
        LibraryTable
        LibraryRows = {}
        HistoryTable
        HistoryRows = []
        HistoryPanel
        BrowserGrid
        RunOptions
        RunDetails
        RunEditorTemplate = []
        EditingDraft = false
        HiddenDetailTabs = []
        LaunchButton
        LibraryName
        LibraryPath
        LibraryCopy
        LibraryOpen
        UpdatingLibrary = false
        LibraryPanel
        GraphPanel
        ViewName
        BackToDraft
        MainActions
        BindingTable
        BindingRows = struct([])
        BindingChoice
        BindingScope
        BindingApply
        BindingReset
        SelectedBinding = 0
        ParameterViews
        BindingsTab
        StaticParams
        ModulePicker = []
    end
    methods
        function obj = PipelineWidget(parent,recentFile)
            if nargin < 2, recentFile = fullfile(prefdir,'recentPipelines.mat'); end
            obj.RecentPipelines = detecdivui.RecentPipelines(recentFile);
            obj.Draft = detecdivui.RunDraft();
            obj.SettingsFigure = ancestor(parent,'figure');
            compact = uigridlayout(parent,[4 1],'Tag','pipeline-workspace');
            compact.Padding = [8 6 8 6]; compact.RowHeight = {'1x','1x',28,24};
            top = uigridlayout(compact,[1 2],'Padding',[0 0 0 0], ...
                'ColumnWidth',{'1x','1x'},'Tag','pipeline-overview');
            left = uigridlayout(top,[3 1],'Padding',[0 0 0 0]);
            left.Layout.Column = 1;
            left.RowHeight = {'1x',0,28}; obj.BrowserGrid = left;
            right = uigridlayout(top,[2 1],'Padding',[0 0 0 0],'RowHeight',{24,'1x'});
            right.Layout.Column = 2;
            obj.LibraryPanel = uipanel(left,'BorderType','none','Tag','pipeline-library-panel');
            obj.HistoryPanel = uipanel(left,'Title','Runs','Tag','pipeline-history-panel','Visible','off');
            history = uigridlayout(obj.HistoryPanel,[1 1],'Padding',[0 0 0 0]);
            obj.HistoryTable = uitable(history,'Data',cell(0,3),'RowName',{}, ...
                'SelectionType','row','Multiselect','off', ...
                'Tag','pipeline-history');
            header = uigridlayout(right,[1 2],'Padding',[0 0 0 0],'ColumnSpacing',4);
            header.ColumnWidth = {'1x',78};
            obj.ViewName = uilabel(header,'Text','Pipeline','Interpreter','none', ...
                'FontWeight','bold','Tag','pipeline-view-name');
            obj.BackToDraft = uibutton(header,'Text','View Draft','Tag','pipeline-view-draft','Visible','off', ...
                'Tooltip','Return to this pipeline’s definition and run draft', ...
                'ButtonPushedFcn',@(~,~)obj.returnToDraft());
            runMenu = uicontextmenu(obj.SettingsFigure);
            uimenu(runMenu,'Text','Use Pipeline','Tag','pipeline-use-run-menu', ...
                'Enable','off','MenuSelectedFcn',@(~,~)obj.useRunPipeline());
            obj.ViewName.ContextMenu = runMenu;
            obj.GraphPanel = uipanel(right,'BorderType','none','Tag','pipeline-graph-panel');
            obj.CompactGraph = detecdivui.PipelineGraph(obj.GraphPanel,'pipeline-compact-graph');
            obj.CompactGraph.OnSelect = detecdivui.Callback(obj,'widgetEvent','openStep');
            obj.CompactGraph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.CompactGraph.OnReplace = detecdivui.Callback(obj,'widgetEvent','replaceModule');
            obj.CompactGraph.OnAdd = detecdivui.Callback(obj,'widgetEvent','addModule');
            obj.createLibrary();
            leftActions = uigridlayout(left,[1 3],'Padding',[0 0 0 0],'ColumnSpacing',4);
            hidden = uipanel(obj.SettingsFigure,'Visible','off');
            legacy = uigridlayout(hidden,[3 1]);
            obj.Selector = uidropdown(legacy,'Items',{'—'},'ItemsData',0,'Enable','off', ...
                'Tag','pipeline-template','Tooltip','Select an independent pipeline template', ...
                'ValueChangedFcn',@(~,~)obj.selectTemplate());
            actions = uigridlayout(legacy,[2 2]); actions.Padding = [0 0 0 0];
            actions.ColumnWidth = {'1x','1x'}; actions.RowHeight = {26,26};
            uibutton(actions,'Text','Open...','Tag','pipeline-open','Tooltip','Open pipeline JSON', ...
                'ButtonPushedFcn',@(~,~)obj.openTemplate());
            obj.Save = uibutton(actions,'Text','Save','Enable','off','Tag','pipeline-save', ...
                'Tooltip','Save the template; run overrides remain local to this session', ...
                'ButtonPushedFcn',@(~,~)obj.saveTemplate());
            obj.NewRun = uibutton(actions,'Text','New Run','Tag','pipeline-new-run','Enable','off', ...
                'Tooltip','Start a new run configuration for this project and template', ...
                'ButtonPushedFcn',@(~,~)obj.newRun());
            obj.Target = uilabel(legacy,'Text','—','Interpreter','none','Tag','pipeline-target');
            obj.Scope = uidropdown(legacy,'Items',{'Current FOV','Current ROI','Whole project','Run selection'}, ...
                'Enable','off','Tag','pipeline-scope','Tooltip','Target used for validation and dry run', ...
                'ValueChangedFcn',@(~,~)obj.invalidate());
            obj.Tabs = uitabgroup(compact,'Tag','pipeline-detail-tabs');
            obj.Tabs.Layout.Row = 2;
            obj.RunTab = uitab(obj.Tabs,'Title','Run');
            runBody = uigridlayout(obj.RunTab,[1 1],'Padding',[4 4 4 4]);
            obj.RunOptions = uigridlayout(runBody,[4 1],'Padding',[0 0 0 0]);
            obj.RunOptions.Layout.Row = 1; obj.RunOptions.Layout.Column = 1;
            runGrid = obj.RunOptions; runGrid.RowHeight = {22,28,'1x',28};
            obj.Target.Parent = runGrid; obj.Target.Layout.Row = 1; obj.Target.Layout.Column = 1;
            obj.Scope.Parent = runGrid; obj.Scope.Layout.Row = 2; obj.Scope.Layout.Column = 1;
            obj.RunPicker = uidropdown(legacy,'Items',{'Draft'},'ItemsData',{'draft'}, ...
                'Tag','pipeline-run-picker','ValueChangedFcn',@(~,~)obj.selectCompactRun());
            obj.Setup = detecdivui.RunSetup(runGrid);
            obj.Setup.OnChanged = detecdivui.Callback(obj,'widgetEvent','settings');
            runActions = uigridlayout(runGrid,[1 2],'Padding',[0 0 0 0]);
            obj.SaveRun = uibutton(runActions,'Text','Save Run','Enable','off','Tag','pipeline-save-run', ...
                'Tooltip','Save a new run configuration without starting processing', ...
                'ButtonPushedFcn',@(~,~)obj.saveRun());
            obj.LaunchButton = uibutton(runActions,'Text','Run','Enable','off','Tag','pipeline-launch', ...
                'ButtonPushedFcn',@(~,~)obj.launchRun());
            obj.StepsTab = uitab(obj.Tabs,'Title','Module');
            stepsGrid = uigridlayout(obj.StepsTab,[2 1],'Padding',[4 4 4 4]);
            stepsGrid.RowHeight = {28,'1x'};
            obj.Graph = detecdivui.PipelineGraph(hidden,'pipeline-graph');
            obj.Graph.OnSelect = detecdivui.Callback(obj,'widgetEvent','select');
            obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.Steps = uitable(legacy,'Data',cell(0,3),'Tag','pipeline-steps', ...
                'CellSelectionCallback',@(~,event)obj.selectStep(event));
            obj.ModuleLabel = uilabel(stepsGrid,'Text','—','Interpreter','none','Tag','pipeline-selected-module');
            obj.ParameterViews = uitabgroup(stepsGrid,'Tag','pipeline-parameter-views');
            obj.ParameterViews.Layout.Row = 2;
            obj.BindingsTab = uitab(obj.ParameterViews,'Title','Parameter Bindings','Tag','pipeline-bindings-tab');
            staticTab = uitab(obj.ParameterViews,'Title','Static Parameters','Tag','pipeline-static-parameters-tab');
            staticGrid = uigridlayout(staticTab,[1 1],'Padding',[4 4 4 4]);
            obj.StaticParams = uitable(staticGrid,'Data',cell(0,2),'RowName',{}, ...
                'ColumnName',{'Parameter','Value'},'ColumnWidth',{'auto','auto'}, ...
                'Tag','pipeline-static-table','Tooltip','Double-click a value to edit the pipeline draft.');
            bindings = uigridlayout(obj.BindingsTab,[2 1]); bindings.Padding = [4 4 4 4];
            bindings.RowHeight = {'1x',28};
            obj.BindingTable = uitable(bindings,'Data',cell(0,4),'RowName',{}, ...
                'ColumnName',{'Direction','Resource','Binding','Value Scope'},'ColumnWidth',{62,100,'auto',85}, ...
                'Tag','pipeline-bindings','CellSelectionCallback',@(~,event)obj.selectBinding(event));
            bindingEdit = uigridlayout(bindings,[1 4]); bindingEdit.Padding = [0 0 0 0];
            bindingEdit.ColumnWidth = {'1x',100,48,48};
            obj.BindingChoice = uidropdown(bindingEdit,'Items',{'—'},'Editable','on','Enable','off','Tag','pipeline-binding-value');
            obj.BindingScope = uidropdown(bindingEdit,'Items',{'Pipeline','This Run'},'Enable','off','Tag','pipeline-binding-scope');
            obj.BindingApply = uibutton(bindingEdit,'Text','Apply','Enable','off','Tag','pipeline-binding-apply', ...
                'ButtonPushedFcn',@(~,~)obj.applyBinding());
            obj.BindingReset = uibutton(bindingEdit,'Text','Reset','Enable','off','Tag','pipeline-binding-reset', ...
                'ButtonPushedFcn',@(~,~)obj.resetBinding());
            obj.ChecksTab = uitab(obj.Tabs,'Title','Checks');
            checksGrid = uigridlayout(obj.ChecksTab,[2 1],'Padding',[4 4 4 4]);
            checksGrid.RowHeight = {'1x',28};
            obj.Checks = uitable(checksGrid,'Data',cell(0,2),'RowName',{}, ...
                'ColumnName',{'Level','Message'},'ColumnWidth',{65,'auto'},'Tag','pipeline-checks');
            checks = uigridlayout(checksGrid,[1 3],'Padding',[0 0 0 0]);
            checks.Layout.Row = 2;
            checks.ColumnWidth = {'1x','1x'};
            obj.Validate = uibutton(checks,'Text','Validate','Enable','off','Tag','pipeline-validate', ...
                'Tooltip','Validate template contracts against the selected target', ...
                'ButtonPushedFcn',@(~,~)obj.check('validate'));
            obj.DryRun = uibutton(checks,'Text','Dry Run','Enable','off','Tag','pipeline-dry-run', ...
                'Tooltip','Resolve bindings and check prerequisites without executing steps', ...
                'ButtonPushedFcn',@(~,~)obj.check('dry'));
            define = uibutton(checks,'Text','Define ROIs...','Tag','pipeline-define-rois', ...
                'Tooltip','Define ROIs on the main image','ButtonPushedFcn',@(~,~)obj.defineROIs());
            define.Layout.Row = 1; define.Layout.Column = 3;
            checks.ColumnWidth = {'1x','1x','1x'};
            obj.RunDetails = uigridlayout(runBody,[3 1],'Padding',[0 0 0 0],'Visible','off');
            obj.RunDetails.Layout.Row = 1; obj.RunDetails.Layout.Column = 1;
            obj.RunDetails.RowHeight = {'1x','1x',28};
            obj.RunSummary = uitable(obj.RunDetails,'Data',cell(0,2),'RowName',{}, ...
                'ColumnName',{'','Value'},'ColumnWidth',{85,'auto'},'Tag','pipeline-run-summary');
            obj.RunNodes = uitable(obj.RunDetails,'Data',cell(0,3),'RowName',{}, ...
                'ColumnName',{'Step','Outcome','Seconds'},'ColumnWidth',{'auto',70,65},'Tag','pipeline-run-nodes');
            obj.Runs = uitable(legacy,'Data',cell(0,2),'Tag','pipeline-runs', ...
                'CellSelectionCallback',@(~,event)obj.selectRun(event));
            obj.RunIssues = uitable(legacy,'Data',cell(0,1),'Tag','pipeline-run-issues');
            obj.RunGraph = detecdivui.PipelineGraph(hidden,'pipeline-run-graph');
            actions = uigridlayout(obj.RunDetails,[1 3],'Padding',[0 0 0 0]);
            obj.Inspect = uibutton(actions,'Text','Review','Enable','off','Tag','pipeline-inspect-run', ...
                'ButtonPushedFcn',@(~,~)obj.reviewRun());
            obj.MoreRun = uibutton(actions,'Text','Details...','Enable','off','Tag','pipeline-more-run', ...
                'ButtonPushedFcn',@(~,~)obj.inspectRun());
            obj.UseRunPipeline = uibutton(actions,'Text','Use Pipeline','Enable','off','Tag','pipeline-use-run', ...
                'ButtonPushedFcn',@(~,~)obj.useRunPipeline());
            obj.Tabs.SelectedTab = obj.RunTab;
            obj.Monitor = detecdivui.RunMonitor(obj.Tabs);
            obj.RunState = uilabel(legacy,'Text','Draft','Tag','pipeline-run-state','Interpreter','none');
            obj.NewRun.Parent = leftActions; obj.NewRun.Layout.Row = 1; obj.NewRun.Layout.Column = 1;
            uibutton(leftActions,'Text','Plan...','Tag','pipeline-plan', ...
                'ButtonPushedFcn',@(~,~)obj.openPlanner());
            uibutton(leftActions,'Text','Refresh','Tag','pipeline-refresh', ...
                'ButtonPushedFcn',@(~,~)obj.refreshSelectedRun());
            footer = uigridlayout(compact,[1 2],'Padding',[0 0 0 0],'ColumnSpacing',4);
            obj.SettingsButton = uibutton(footer,'Text','Run Settings','Enable','off', ...
                'Tag','pipeline-settings','ButtonPushedFcn',@(~,~)obj.openSettings('Run'));
            obj.Save.Parent = footer; obj.Save.Layout.Row = 1; obj.Save.Layout.Column = 2;
            footer.Layout.Row = 3;
            obj.Status = uilabel(compact,'Text','Ready','Interpreter','none','Tag','pipeline-status');
            obj.Progress = detecdivui.Progress(compact,obj.Status,'pipeline-progress');
            obj.FollowTimer = timer('ExecutionMode','fixedSpacing','Period',1.5,'BusyMode','drop', ...
                'Tag','DetecDivPipelineFollow','TimerFcn', ...
                {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','follow')});
            obj.syncDetailTabs([]);
            start(obj.FollowTimer);
            obj.refreshLibrary();
        end
        function openSettings(obj,page)
            if nargin < 2, page = 'Run'; end
            if strcmp(page,'Steps'), page = 'Module'; end
            if strcmp(page,'Runs'), page = 'Run'; end
            if strcmp(page,'Run') && isempty(obj.selectedRun()) && ~obj.EditingDraft && ...
                    ~isempty(obj.Template) && ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                obj.EditingDraft = true;
                obj.updateGraph();
            end
            tabs = obj.Tabs.Children;
            index = find(strcmp({tabs.Title},page),1);
            if ~isempty(index), obj.selectDetailTab(tabs(index)); end
        end
        function openPlanner(obj,intent)
            if nargin<2, intent = ''; end
            try
                assert(~isempty(obj.Session) && obj.Session.Position>0, ...
                    'detecdivui:PlannerTarget','Select a FOV or ROI first.');
                if isempty(obj.Planner) || ~isvalid(obj.Planner), obj.Planner = detecdivui.IntentDialog(obj); end
                obj.Planner.open(intent);
            catch err, obj.setStatus(err.message);
            end
        end
        function selection = agentSelection(obj)
            selection = struct('template','','runId','');
            if ~isempty(obj.Template), selection.template = char(string(obj.Template.strid)); end
            run = obj.selectedRun();
            if ~isempty(run)
                selection.template = detecdivui.ProjectRuns.pipelineName(run);
                selection.runId = run.runId;
            end
        end
        function [base,state,target] = planningContext(obj)
            assert(~isempty(obj.Session),'detecdivui:PlannerTarget','Select a project.');
            base = detecdivui.IntentPlanner.snapshot(obj.Template,obj.Draft.effectiveNodes());
            base.settings = obj.Setup.values();
            base.settings = obj.overlay(base.settings,obj.Draft.Settings);
            base.source = 'draft';
            if ~strcmp(obj.RunPicker.Value,'draft')
                index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
                assert(~isempty(index),'detecdivui:PlannerRun','This run is no longer available.');
                run = obj.RunObjects(index);
                assert(isfield(run.ctx,'pipelineSpec'),'detecdivui:PlannerRun','This run has no pipeline snapshot.');
                spec = run.ctx.pipelineSpec; base.nodes = spec.nodes;
                if isfield(run.ctx,'run') && isfield(run.ctx.run,'nodeParams')
                    base.nodes = pipelineApplyRunNodeParams(base.nodes,run.ctx.run.nodeParams);
                end
                base.edges = spec.edges; base.branches = obj.field(spec,'branches',struct([]));
                base.name = run.templateId; base.path = run.templatePath; base.source = ['run:' run.runId];
                base.version = obj.field(spec,'version','1.0'); base.runProfiles = obj.field(spec,'runProfiles',struct());
                base.settings = detecdivui.RunSetup.fromRun(run);
            end
            state = detecdivui.ProjectInventory.inspect(obj.Session); target = obj.Session.breadcrumb();
        end
        function proposal = proposeIntent(obj,intent,choices,catalogue)
            [base,state] = obj.planningContext();
            proposal = detecdivui.IntentPlanner.propose(base,state,intent,choices,catalogue);
            proposal.applied = false;
            obj.Proposal = proposal; obj.ProposalProject = obj.Session.Project; obj.ProposalTemplate = obj.Template;
            obj.renderProposal();
        end
        function template = applyProposal(obj)
            assert(~isempty(obj.Proposal) && ~obj.Proposal.applied && obj.Proposal.canApply, ...
                'detecdivui:PlannerIncomplete','Choose the missing methods before using the draft.');
            [base,state] = obj.planningContext(); proposal = obj.Proposal;
            assert(isequal(obj.Session.Project,obj.ProposalProject) && isequal(obj.Template,obj.ProposalTemplate) && ...
                strcmp(jsonencode(base),proposal.baseSignature) && strcmp(state.signature,proposal.inventorySignature), ...
                'detecdivui:PlannerStale','The pipeline or project selection changed. Refresh the proposal.');
            activity = obj.Progress.begin('Creating workflow draft...'); %#ok<NASGU>
            obj.ApplyingProposal = true; guard = onCleanup(@()obj.finishProposal());
            template = pipeline(); prefix = [matlab.lang.makeValidName(base.name) '_workflow'];
            names = cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false);
            template.strid = matlab.lang.makeUniqueStrings(prefix,names,namelengthmax);
            template.description = proposal.label; template.nodes = proposal.nodes;
            template.version = base.version; template.runProfiles = base.runProfiles;
            template.edges = proposal.edges; template.branches = proposal.branches;
            settings = obj.freshPlanSettings(base.settings);
            settings.runId = ''; settings.description = proposal.label;
            settings.fovs = num2str(obj.Session.Position); settings.rois = 'all';
            if obj.Session.Zone>0, settings.rois = num2str(obj.Session.Zone); end
            if isfield(settings,'selectedNodes')
                ids = proposal.changes(ismember(proposal.changes(:,3),{'Added','Reused step'}),1);
                settings.selectedNodes = union(settings.selectedNodes,reshape(ids,1,[]),'stable');
            end
            parent = ''; if isfield(base.settings,'intentProposal'), parent = base.settings.intentProposal.id; end
            event = struct('format','detecdiv.ui.intent_proposal.v1','id',proposal.id,'parentProposal',parent, ...
                'intent',proposal.intent,'label',proposal.label, ...
                'createdAt',char(datetime('now')),'scope',proposal.scope,'changes',{proposal.changes}, ...
                'checks',{proposal.questions},'base',struct('name',base.name,'path',base.path,'source',base.source));
            event.graphSignature = detecdivui.IntentPlanner.configurationSignature(struct('nodes',template.nodes, ...
                'edges',template.edges,'branches',template.branches));
            settings.intentProposal = event;
            obj.RunPicker.Value = 'draft';
            obj.addTemplate(template); obj.Draft.configure(settings); obj.Setup.load(settings);
            obj.Scope.Value = 'Run selection'; obj.RunPicker.Value = 'draft';
            proposal.applied = true; obj.Proposal = proposal; obj.ProposalTemplate = template;
            [current,~] = obj.planningContext(); obj.Proposal.appliedSignature = jsonencode(current);
            obj.PlanHistory(end+1) = struct('project',obj.Session.Project,'event',event);
            if numel(obj.PlanHistory)>100, obj.PlanHistory = obj.PlanHistory(end-99:end); end
            obj.updateGraph(); obj.setStatus('Workflow draft created · validation required');
        end
        function cancelProposal(obj)
            if isempty(obj.Proposal) || obj.ApplyingProposal, return; end
            obj.Proposal = []; obj.ProposalProject = []; obj.ProposalTemplate = [];
            obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle'); obj.updateGraph();
        end
        function showPlanHistory(obj)
            if isgraphics(obj.PlanHistoryFigure), delete(obj.PlanHistoryFigure); end
            obj.PlanHistoryFigure = uifigure('Name','Workflow History','Tag','intent-history-dialog','Position',[260 180 800 420]);
            grid = uigridlayout(obj.PlanHistoryFigure,[2 1]); grid.RowHeight = {'1x',100};
            events = {};
            for k = 1:numel(obj.PlanHistory)
                if isequal(obj.PlanHistory(k).project,obj.Session.Project), events{end+1} = obj.PlanHistory(k).event; end %#ok<AGROW>
            end
            if ~isempty(obj.Session.Project)
                runs = obj.Session.Project.processing.pipelineRun;
                for k = 1:numel(runs)
                    if isfield(runs(k).ctx,'workflowIntent')
                        event = runs(k).ctx.workflowIntent;
                        event.label = [event.label ' · run ' runs(k).runId ' · ' runs(k).status];
                        events{end+1} = event; %#ok<AGROW>
                    end
                end
            end
            rows = cell(numel(events),3);
            for k = 1:numel(events)
                e = events{k}; rows(k,:) = {e.createdAt,e.label,sprintf('FOV %d / ROI %d',e.scope.fov,e.scope.roi)};
            end
            details = uitextarea(grid,'Editable','off','Value',{''},'Tag','intent-history-details'); details.Layout.Row = 2;
            list = uitable(grid,'Data',rows,'ColumnName',{'Time','Action','Scope'},'RowName',{}, ...
                'Tag','intent-history-list','CellSelectionCallback',@(~,e)obj.historySelected(e,events,details));
            list.Layout.Row = 1;
        end
        function delete(obj)
            if ~isempty(obj.Monitor) && isvalid(obj.Monitor), delete(obj.Monitor); end
            if ~isempty(obj.Planner) && isvalid(obj.Planner), delete(obj.Planner); end
            if isgraphics(obj.PlanHistoryFigure), delete(obj.PlanHistoryFigure); end
            if ~isempty(obj.FollowTimer) && isvalid(obj.FollowTimer), stop(obj.FollowTimer); delete(obj.FollowTimer); end
            if isgraphics(obj.ModulePicker), delete(obj.ModulePicker); end
            if isgraphics(obj.OpenDialog), delete(obj.OpenDialog); end
        end
        function rebindCallbacks(obj)
            obj.repairCompactViews();
            obj.bindBrowserCallbacks();
            obj.Setup.OnChanged = detecdivui.Callback(obj,'widgetEvent','settings');
            obj.Graph.OnSelect = detecdivui.Callback(obj,'widgetEvent','select');
            obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.CompactGraph.OnSelect = detecdivui.Callback(obj,'widgetEvent','openStep');
            status = detecdivui.Callback(obj,'widgetEvent','graphStatus');
            obj.Graph.OnStatus = status; obj.CompactGraph.OnStatus = status; obj.RunGraph.OnStatus = status;
            obj.CompactGraph.OnReplace = detecdivui.Callback(obj,'widgetEvent','replaceModule');
            obj.CompactGraph.OnAdd = detecdivui.Callback(obj,'widgetEvent','addModule');
            if ~isempty(obj.FollowTimer) && isvalid(obj.FollowTimer)
                obj.FollowTimer.TimerFcn = {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','follow')};
            end
        end
        function result = widgetEvent(obj,action,varargin)
            result = [];
            switch action
                case 'settings', obj.settingsChanged();
                case 'select', obj.openPlanStep(varargin{:},false);
                case 'toggle', obj.toggleStep(varargin{:});
                case 'openStep', obj.openPlanStep(varargin{:},true);
                case 'roiDefinition', obj.acceptRoiDefinition(varargin{:});
                case 'follow', obj.followRun();
                case 'graphStatus', obj.setStatus(varargin{1});
                case 'graphView', obj.selectCompactView('pipeline');
                case 'library', obj.showLibrary();
                case 'librarySelect', obj.selectLibraryItem(varargin{end});
                case 'libraryClick', obj.clickLibraryItem(varargin{end});
                case 'historySelect', obj.selectHistory(varargin{end});
                case 'libraryOpen', obj.openLibrarySelection();
                case 'libraryCopy', obj.copyLibraryPath();
                case 'libraryClear', obj.clearRecentPipelines();
                case 'linkClassifier', obj.editClassifierLink(varargin{:});
                case 'unlinkClassifier', obj.editClassifierLink('');
                case 'replaceModule'
                    node = obj.CompactGraph.Model.nodes(varargin{1});
                    obj.chooseModule(node.id);
                case 'addModule', obj.chooseModule();
                otherwise, error('detecdivui:WidgetEvent','Unknown pipeline widget event.');
            end
        end
        function setContext(obj,session)
            changedProject = ~isequal(obj.RunsProject,session.Project);
            obj.Session = session;
            project = session.Project;
            changedLibrary = ~isequal(obj.LibraryProject,project);
            if changedLibrary, obj.switchLibrary(project); end
            if changedProject && ~isempty(project) && isempty(obj.Template)
                runs = detecdivui.ProjectRuns.cached(project);
                [~,configuredId] = detecdivui.ProjectRuns.configuredPipeline(project);
                history = arrayfun(@detecdivui.ProjectRuns.pipelineName,runs,'UniformOutput',false);
                if all(ismember(history,{configuredId,'import_raw_data','define_rois'}))
                    obj.activateProjectWorkflow(project);
                end
            end
            if changedLibrary, obj.refresh(); end
            obj.Draft.select(project,obj.configurationTemplate());
            obj.loadSettings();
            obj.NewRun.Enable = obj.onOff(~isempty(project) && ~isempty(obj.Template));
            obj.SaveRun.Enable = obj.NewRun.Enable;
            if isempty(project)
                obj.Target.Text = '—'; obj.Scope.Enable = 'off';
            else
                obj.Target.Text = char(string(project.io.file));
                obj.Target.Tooltip = session.breadcrumb(); obj.Scope.Enable = 'on';
            end
            template = obj.configurationTemplate();
            if obj.SelectedStep > 0 && ~isempty(template) && obj.SelectedStep <= numel(template.nodes)
                obj.showParams(obj.SelectedStep);
            end
            obj.invalidate(); obj.refreshRuns();
            obj.refreshLibrary();
            obj.updateGraph();
            obj.draftNotice();
        end
        function activated = activateProjectWorkflow(obj,project,template)
            activated = false;
            if isempty(obj.Session) || ~isequal(obj.Session.Project,project), return; end
            if nargin < 3 || isempty(template)
                [path,~] = detecdivui.ProjectRuns.configuredPipeline(project);
                if isempty(path), return; end
                try
                    [template,message] = pipelineLoad(path);
                    assert(~isempty(template),'detecdivui:ProjectWorkflow','%s',message);
                catch err
                    obj.setStatus(['Project workflow: ' err.message]); return;
                end
            end
            if isempty(template), return; end
            for k = 1:numel(obj.Templates)
                candidate = obj.Templates{k};
                if isvalid(candidate) && ~isempty(candidate.path) && ...
                        detecdivui.RecentPipelines.samePath(candidate.path,template.path)
                    template = candidate; break;
                end
            end
            obj.RunPicker.Value = 'draft';
            obj.addTemplate(template);
            if ~isequal(obj.Template,template), return; end
            if isempty(fieldnames(obj.Draft.Settings))
                settings = detecdivui.RunSetup.defaults();
                profiles = project.runProfiles;
                overrides = struct('id',{},'params',{});
                if isfield(profiles,'dataloading') && isfield(profiles.dataloading,'dataLoader') && ...
                        isfield(profiles.dataloading.dataLoader,'path')
                    loader = profiles.dataloading.dataLoader;
                    settings.rawDataPath = char(string(loader.path));
                    index = [];
                    if ~isempty(template.nodes) && isfield(template.nodes,'type')
                        index = find(strcmpi({template.nodes.type},'dataLoader'),1);
                    end
                    if ~isempty(index)
                        params = struct();
                        for name = {'path','positionFilter','channelFilter','stackFilter','label'}
                            if isfield(loader,name{1}), params.(name{1}) = loader.(name{1}); end
                        end
                        overrides = struct('id',template.nodes(index).id,'params',params);
                    end
                end
                obj.Draft.import(settings,overrides); obj.loadSettings();
                if obj.SelectedStep > 0, obj.showParams(obj.SelectedStep); end
            end
            obj.selectDraft();
            activated = true;
        end
        function showRuns(obj)
            obj.refreshRuns(); obj.selectCompactView('pipeline');
        end
        function selected = selectProjectRun(obj,runId,project)
            selected = false;
            if nargin > 2 && (isempty(obj.Session) || ~isequal(obj.Session.Project,project))
                obj.setStatus('Select the run’s project before opening its history'); return;
            end
            obj.refreshRuns();
            if isempty(obj.RunObjects), obj.setStatus('No runs in the selected project'); return; end
            index = find(strcmp({obj.RunObjects.runId},char(string(runId))),1);
            if isempty(index), obj.setStatus('This run is no longer available in the selected project'); return; end
            if ~isempty(obj.Proposal), obj.cancelProposal(); end
            obj.selectRun(struct('Indices',[index 1]));
            obj.selectCompactView('pipeline');
            selected = true;
        end
        function showLibrary(obj)
            if isempty(obj.RecentPipelines), obj.RecentPipelines = detecdivui.RecentPipelines(); end
            if ~isempty(obj.RecentPipelines.File), obj.RecentPipelines.reload(); end
            obj.refreshLibrary(); obj.selectCompactView('library');
        end
        function template = openRecent(obj,path)
            template = [];
            try
                path = detecdivui.RecentPipelines.normalizePath(path);
                for k = 1:numel(obj.Templates)
                    candidate = obj.Templates{k};
                    if isvalid(candidate) && ~isempty(candidate.path) && ...
                            detecdivui.RecentPipelines.samePath(candidate.path,path)
                        obj.addTemplate(candidate); obj.selectDraft();
                        obj.setStatus('Pipeline selected');
                        obj.rememberPipeline(path); template = candidate;
                        detecdivui.Callback.call(obj.OnTemplateOpened,template);
                        return;
                    end
                end
                template = obj.openTemplate(path);
            catch err, obj.setStatus(err.message);
            end
        end
        function template = openLibrarySelection(obj)
            template = [];
            selection = obj.LibraryTable.Selection;
            if isempty(selection), return; end
            data = obj.LibraryRows{selection(1)};
            if ~isstruct(data) || ~isfield(data,'kind'), return; end
            if strcmp(data.kind,'linked')
                template = obj.openLinkedPipeline(data.link);
            elseif strcmp(data.kind,'run')
                obj.selectProjectRun(data.run.runId,data.project);
            elseif strcmp(data.kind,'open') && isvalid(data.template)
                candidate = data.template;
                index = find(cellfun(@(p)isequal(p,candidate) || (~isempty(candidate.path) && ...
                    ~isempty(p.path) && detecdivui.RecentPipelines.samePath(p.path,candidate.path)),obj.Templates),1);
                if isempty(index), return; end
                obj.addTemplate(obj.Templates{index}); obj.selectDraft(); template = obj.Template;
                if ~isempty(template.path), obj.rememberPipeline(template.path); end
            end
        end
        function clearRecentPipelines(obj)
            try
                obj.RecentPipelines.clear(); obj.refreshLibrary(); obj.setStatus('Recent pipelines cleared');
            catch err, obj.setStatus(err.message);
            end
        end
        function selectDraft(obj)
            obj.EditingDraft = false;
            obj.RunPicker.Value = 'draft'; obj.selectCompactRun(); obj.selectCompactView('pipeline');
            if obj.SelectedStep == 0 && ~isempty(obj.Template) && ~isempty(obj.Template.nodes)
                obj.showParams(1);
            end
        end
        function template = newTemplate(obj,name)
            template = [];
            if nargin < 2 || isempty(name), name = 'untitled_pipeline'; end
            names = cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false);
            template = pipeline(); template.strid = matlab.lang.makeUniqueStrings(char(name),names);
            obj.addTemplate(template); obj.selectDraft();
            obj.selectCompactView('pipeline');
            detecdivui.Callback.call(obj.OnTemplateOpened,template);
        end
        function chooseModule(obj,nodeId)
            if nargin < 2, nodeId = ''; end
            if ~isempty(obj.selectedRun()) || ~isempty(obj.Proposal), return; end
            if isgraphics(obj.ModulePicker), figure(obj.ModulePicker); return; end
            try
                repo = fileparts(fileparts(fileparts(fileparts(mfilename('fullpath')))));
                custom = fullfile(repo,'engine','pipeline','+customModule');
                modules = detecdiv_modules_list('Root',repo,'PackagePaths',{custom});
                modules = modules(strcmp({modules.status},'ok') & [modules.onPath]);
                assert(~isempty(modules),'detecdivui:ModuleCatalogue','No installed pipeline modules are available.');
                labels = string({modules.name}) + "  [" + string({modules.type}) + ...
                    " · " + string({modules.pkg}) + "]";
                [labels,order] = sort(labels); modules = modules(order);
                project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
                token = struct('template',obj.Template,'project',project,'revision',obj.DefinitionContext);
                action = 'Add Module';
                if ~isempty(nodeId), action = 'Replace Module'; end
                obj.ModulePicker = uifigure('Name',action,'Tag','pipeline-module-picker', ...
                    'Position',[330 240 550 475],'WindowStyle','modal','Visible','off');
                grid = uigridlayout(obj.ModulePicker,[3 1],'RowHeight',{'1x',32,26});
                list = uilistbox(grid,'Items',cellstr(labels),'ItemsData',1:numel(modules), ...
                    'Value',1,'Tag','pipeline-module-choices');
                controls = uigridlayout(grid,[1 2],'Padding',[0 0 0 0]);
                uibutton(controls,'Text','Cancel','ButtonPushedFcn',@(~,~)delete(obj.ModulePicker));
                status = uilabel(grid,'Text','','Interpreter','none');
                uibutton(controls,'Text',action,'Tag','pipeline-module-confirm', ...
                    'ButtonPushedFcn',@(~,~)obj.applyModuleChoice(token,nodeId,modules(list.Value),status));
                obj.ModulePicker.Visible = 'on';
            catch err
                if isgraphics(obj.ModulePicker), delete(obj.ModulePicker); end
                obj.setStatus(err.message);
            end
        end
        function template = useRunPipeline(obj)
            template = [];
            run = obj.selectedRun(); if isempty(run), return; end
            try
                template = detecdivui.ProjectRuns.snapshot(run);
                overrides = obj.field(obj.field(run.ctx,'run',struct()),'nodeParams',struct('id',{},'params',{}));
                template.nodes = pipelineApplyRunNodeParams(template.nodes,overrides);
                names = cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false);
                template.strid = matlab.lang.makeUniqueStrings([template.strid '_from_' run.runId],names);
                obj.RunPicker.Value = 'draft';
                obj.addTemplate(template);
                settings = detecdivui.RunSetup.fromRun(run); settings = obj.freshPlanSettings(settings);
                settings.description = ['Based on run ' run.runId];
                obj.Draft.configure(settings); obj.loadSettings();
                obj.RunPicker.Value = 'draft'; obj.selectCompactRun();
                obj.selectCompactView('pipeline');
                obj.openSettings('Run');
                detecdivui.Callback.call(obj.OnTemplateOpened,template);
                obj.setStatus(['Pipeline draft from ' run.runId]);
            catch err, template = []; obj.setStatus(err.message);
            end
        end
        function refreshProjectRuns(obj)
            if isempty(obj.Session) || isempty(obj.Session.Project), return; end
            activity = obj.Progress.begin('Finding project run records...'); %#ok<NASGU>
            [added,issues] = detecdivui.ProjectRuns.discover(obj.Session.Project);
            obj.refresh();
            if isempty(issues), obj.setStatus(sprintf('%d runs · %d discovered',numel(obj.RunObjects),added));
            else, obj.setStatus(strjoin(issues,'; ')); end
        end
        function addTemplate(obj,template)
            assert(isa(template,'pipeline') && isscalar(template) && isvalid(template), ...
                'detecdivui:Pipeline','A live pipeline template is required.');
            if isempty(obj.Template) || obj.Template ~= template
                obj.EditingDraft = false;
                obj.DefinitionContext = obj.DefinitionContext+1;
            end
            index = [];
            for k = 1:numel(obj.Templates)
                other = obj.Templates{k};
                if isvalid(other) && (isequal(other,template) || ...
                        (~isempty(template.path) && ~isempty(other.path) && detecdivui.RecentPipelines.samePath(template.path,other.path)))
                    if other ~= template, obj.Draft.forgetTemplate(other); end
                    index = k; break;
                end
            end
            if isempty(index), index = numel(obj.Templates)+1; end
            obj.Templates{index} = template; obj.Template = template;
            obj.refresh();
        end
        function importWorkspace(obj,entries)
            if ~isempty(obj.LibraryProject), return; end
            active = obj.Template;
            for k = find(strcmp({entries.kind},'pipeline'))
                entry = entries(k).object;
                if ~isempty(active) && isvalid(active) && ~isempty(active.path) && ...
                        entry ~= active && ~isempty(entry.path) && detecdivui.RecentPipelines.samePath(entry.path,active.path), continue; end
                obj.addTemplate(entry);
            end
            if ~isempty(active) && isvalid(active), obj.addTemplate(active); end
        end
        function template = openTemplate(obj,path)
            template = [];
            try
                if nargin < 2, obj.showOpenDialog(); return; end
                path = detecdivui.RecentPipelines.normalizePath(path);
                for k = 1:numel(obj.Templates)
                    if isvalid(obj.Templates{k}) && ~isempty(obj.Templates{k}.path) && ...
                            detecdivui.RecentPipelines.samePath(obj.Templates{k}.path,path)
                        template = obj.openRecent(path); return;
                    end
                end
                activity = obj.Progress.begin('Loading pipeline...'); %#ok<NASGU>
                [template,message] = pipelineLoad(path);
                assert(~isempty(template),'detecdivui:PipelineLoad','%s',message);
                portable = isfield(template.jsonExtensions,'compatDraft');
                if portable
                    assert(~isempty(obj.Session) && ~isempty(obj.Session.Project), ...
                        'detecdivui:PortableProject','Open the project this portable draft belongs to.');
                    source = template.path;
                    if isfolder(source), source = fullfile(source,'pipeline.json'); end
                    [settings,overrides,nodes] = detecdivui.portableRunSettings( ...
                        obj.Session.Project,template,template.jsonExtensions.compatDraft,source);
                    template.nodes = nodes;
                    template.jsonExtensions = rmfield(template.jsonExtensions,'compatDraft');
                    % Saving an imported draft must not overwrite a neighbouring pipeline.json.
                    template.path = '';
                end
                obj.addTemplate(template);
                if ~isequal(obj.Template,template), template = []; return; end
                obj.selectDraft();
                detecdivui.Callback.call(obj.OnTemplateOpened,template);
                if portable
                    obj.Draft.import(settings,overrides);
                    obj.loadSettings();
                    obj.openSettings('Run');
                    obj.setStatus('Portable run draft opened. Validate before launching.');
                else
                    obj.setStatus('Pipeline opened');
                end
                obj.rememberPipeline(path);
            catch err
                template = [];
                obj.setStatus(err.message);
            end
        end
        function refresh(obj)
            activity = obj.Progress.begin('Refreshing pipeline...'); %#ok<NASGU>
            obj.Templates = obj.Templates(cellfun(@(item)isvalid(item),obj.Templates));
            names = cellfun(@(item)char(string(item.strid)),obj.Templates,'UniformOutput',false);
            for k = 1:numel(names), if isempty(names{k}), names{k} = 'Untitled Pipeline'; end, end
            obj.Selector.ItemsData = [];
            if isempty(names)
                obj.Template = []; obj.Selector.Items = {'—'}; obj.Selector.ItemsData = 0;
                obj.Selector.Value = 0; obj.Selector.Enable = 'off';
            else
                obj.Selector.Items = matlab.lang.makeUniqueStrings(names);
                obj.Selector.ItemsData = 1:numel(names); obj.Selector.Enable = 'on';
                index = find(cellfun(@(item)isequal(item,obj.Template),obj.Templates),1);
                if isempty(index), index = 1; end
                obj.Selector.Value = index; obj.Template = obj.Templates{index};
            end
            obj.Steps.Data = cell(0,3);
            obj.BindingTable.Data = cell(0,4); obj.BindingRows = struct([]); obj.SelectedBinding = 0;
            obj.clearStaticParameters(); obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off';
            obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            obj.SelectedStep = 0;
            obj.ModuleLabel.Text = '—'; obj.ModuleLabel.Tooltip = '';
            obj.showClassifierLink([]);
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            obj.Draft.select(project,obj.Template);
            obj.loadSettings();
            available = ~isempty(obj.Template);
            obj.Save.Enable = obj.onOff(available);
            obj.SettingsButton.Enable = obj.onOff(available);
            obj.NewRun.Enable = obj.onOff(available && ~isempty(project));
            obj.SaveRun.Enable = obj.NewRun.Enable;
            obj.Validate.Enable = obj.onOff(available); obj.DryRun.Enable = obj.onOff(available);
            if available
                obj.Selector.Tooltip = obj.Template.path;
                nodes = obj.Template.nodes; data = cell(numel(nodes),3);
                for k = 1:numel(nodes)
                    name = obj.field(nodes(k),'name',obj.field(nodes(k),'id',''));
                    state = 'Enabled';
                    if ~obj.field(nodes(k),'enabled',true), state = 'Disabled'; end
                    data(k,:) = {char(string(name)),char(string(obj.field(nodes(k),'type',''))),state};
                end
                obj.Steps.Data = data;
                if ~isempty(nodes) && isempty(obj.selectedRun()), obj.showParams(1); end
            end
            obj.invalidate(); obj.refreshRuns();
            obj.refreshLibrary();
            obj.updateGraph();
            obj.draftNotice();
            detecdivui.Callback.call(obj.OnChanged);
        end
        function names = assistantPipelines(obj)
            names = cellfun(@(item)item.strid,obj.Templates,'UniformOutput',false);
        end
        function [template,ok,report] = prepareAssistantRun(obj,session,name,channel,settings)
            assert(~obj.Busy && isequal(obj.Session,session),'detecdivui:PipelineBusy', ...
                'Wait for the current pipeline action or reselect the project.');
            if strcmpi(name,'cellposesam')
                assert(~isempty(channel),'detecdivui:AssistantRun','Specify the image channel for CellposeSAM.');
                template = obj.segmentationTemplate(channel,'CellposeSAM segmentation of the selected targets');
            else
                assert(isempty(channel),'detecdivui:AssistantRun', ...
                    'For a loaded pipeline, edit channel bindings in the Module tab.');
                if strcmpi(name,'current')
                    base = obj.configurationTemplate();
                else
                    matches = find(strcmpi(obj.assistantPipelines(),name));
                    assert(isscalar(matches),'detecdivui:AssistantRun','Choose one loaded pipeline by name.');
                    base = obj.Templates{matches};
                end
                assert(~isempty(base) && ~isempty(base.nodes),'detecdivui:AssistantRun','Choose a pipeline with enabled modules.');
                template = pipeline();
                for field = {'description','version','runProfiles','nodes','edges','branches'}
                    template.(field{1}) = base.(field{1});
                end
                prefix = [matlab.lang.makeValidName(base.strid) '_run'];
                template.strid = matlab.lang.makeUniqueStrings(prefix,obj.assistantPipelines(),namelengthmax);
            end
            project = session.Project;
            settings.description = ['Assistant draft · ' template.strid];
            settings.assistantPrepared = true;
            obj.RunPicker.Value = 'draft';
            obj.addTemplate(template);
            assert(isequal(obj.Session,session) && isequal(session.Project,project) && isequal(obj.Template,template), ...
                'detecdivui:AssistantTargetChanged','The project or pipeline changed. Send the request again.');
            obj.Draft.configure(settings); obj.Setup.load(settings);
            obj.Scope.Value = 'Run selection';
            obj.selectCompactView('pipeline'); obj.updateGraph();
            [ok,report] = obj.check('dry');
            obj.openSettings('Run');
        end
        function [template,ok,report] = prepareRoiSegmentation(obj,session,position,zone,channel)
            assert(~obj.Busy,'detecdivui:PipelineBusy','Wait for the current pipeline check to finish.');
            assert(isequal(obj.Session,session) && session.Position==position && session.Zone==zone, ...
                'detecdivui:AssistantTargetChanged','The active ROI changed. Send the request again.');
            template = obj.segmentationTemplate(channel,'CellposeSAM segmentation of the selected ROI');
            settings = detecdivui.RunSetup.defaults();
            settings.fovs = num2str(position); settings.rois = num2str(zone);
            settings.description = template.description;
            settings.assistantPrepared = true;
            obj.RunPicker.Value = 'draft';
            obj.addTemplate(template);
            assert(isequal(obj.Template,template) && isequal(obj.Session,session) && ...
                session.Position==position && session.Zone==zone, ...
                'detecdivui:AssistantTargetChanged','The active ROI or pipeline changed. Send the request again.');
            obj.Draft.configure(settings); obj.Setup.load(settings);
            obj.Scope.Value = 'Run selection';
            obj.selectCompactView('pipeline'); obj.updateGraph();
            [ok,report] = obj.check('dry');
        end
        function template = segmentationTemplate(obj,channel,description)
            spec = cellposesam.executionSpec();
            params = spec.defaults;
            params.pkg = 'cellposesam'; params.channels = {channel}; params.trackInstances = false;
            template = pipeline();
            template.strid = matlab.lang.makeUniqueStrings('ROI_Segmentation',obj.assistantPipelines(),namelengthmax);
            template.description = description;
            template.nodes = struct('id','segment','name','CellposeSAM','type','classifier', ...
                'pkg','cellposesam','func','cellposesam.classify','enabled',true,'params',params);
        end
        function [ok,report] = check(obj,mode)
            ok = false; report = struct();
            definition = obj.configurationTemplate();
            if obj.Busy || isempty(definition), return; end
            if isempty(obj.selectedRun()) && ~obj.EditingDraft
                obj.EditingDraft = true;
                obj.updateGraph();
            end
            obj.Busy = true; finish = onCleanup(@()obj.endCheck());
            activity = obj.Progress.begin('Checking pipeline...'); %#ok<NASGU>
            obj.Validate.Enable = 'off'; obj.DryRun.Enable = 'off';
            obj.setStatus('Checking pipeline...');
            try
                ctx = obj.context();
                % The shared binding resolver can mutate handle templates.
                % Validate a value snapshot so Dry Run preserves the live template.
                template = struct('name',definition.strid,'path',definition.path, ...
                    'nodes',definition.nodes,'edges',definition.edges,'branches',definition.branches);
                if strcmp(mode,'dry')
                    [ok,report] = runPipelineDry(template,ctx,struct('allowGui',false));
                else
                    [ok,report] = validatePipeline(template,ctx,struct('allowGui',false));
                end
                data = cell(0,2);
                for level = {'errors','warnings'}
                    messages = obj.field(report,level{1},{});
                    label = 'Error'; if strcmp(level{1},'warnings'), label = 'Warning'; end
                    for k = 1:numel(messages), data(end+1,:) = {label,char(string(messages{k}))}; end %#ok<AGROW>
                end
                if isempty(data), data = {'OK','No issues found'}; end
                obj.Checks.Data = data; obj.LastReport = report; obj.LastOK = ok;
                label = 'Validation'; if strcmp(mode,'dry'), label = 'Dry run'; end
                result = 'passed'; if ~ok, result = 'failed'; end
                obj.setStatus([label ' ' result]);
            catch err
                obj.LastOK = false; obj.LastReport = struct('errors',{{err.message}});
                report = obj.LastReport;
                obj.Checks.Data = {'Error',err.message}; obj.setStatus(err.message);
            end
            obj.selectDetailTab(obj.ChecksTab);
        end
        function ctx = context(obj)
            obj.Draft.reconcile();
            if obj.Draft.takeDiscarded() > 0
                obj.refresh();
                error('detecdivui:RunDraftChanged','Run settings reset after template changes. Review the parameters and validate again.');
            end
            ctx = struct('allowGUI',false,'interactive',false);
            ctx.run = struct('nodeParams',obj.Draft.Overrides);
            included = obj.includedSteps();
            assert(any(included),'detecdivui:RunSteps','Select at least one enabled step.');
            template = obj.configurationTemplate();
            selectedIds = {template.nodes(included).id};
            ctx.run.selectedNodes = selectedIds;
            if isempty(obj.Session) || isempty(obj.Session.Project), return; end
            session = obj.Session; project = session.Project;
            [~,indices] = session.positionItems(); roiIndex = []; roiTargets = [];
            settings = obj.Setup.values();
            rawMode = strcmp(settings.inputSourceMode,'raw_dataloader');
            if strcmp(obj.Scope.Value,'Run selection')
                if rawMode
                    indices = detecdivui.RunSetup.selection(settings.fovs);
                    roiIndex = detecdivui.RunSetup.selection(settings.rois);
                else
                    indices = detecdivui.RunSetup.selection(settings.fovs,cellstr(string({project.fov.id})));
                    if isempty(indices), [~,indices] = session.positionItems(); end
                    assert(all(indices <= numel(project.fov)),'detecdivui:FOVSelection','FOV index is out of range.');
                    if contains(settings.rois,' / ')
                        roiTargets = detecdivui.RunSetup.roiTargets(settings.rois,session,indices);
                        assert(~strcmp(settings.executionTarget,'hub'),'detecdivui:ROISelection', ...
                            'Different ROI groups per FOV require Local or Local WSL execution.');
                        sourceSteps = {'dataLoader','roiIdentify','roiPattern','roiManual','roiGrid','roiTracked','roiExtract'};
                        assert(~any(ismember(lower(string({template.nodes(included).type})),lower(string(sourceSteps)))), ...
                            'detecdivui:ROISelection','Exclude raw import and ROI generation or extraction steps for these existing ROIs.');
                    else
                        roiIndex = detecdivui.RunSetup.selection(settings.rois,obj.roiIds(indices));
                    end
                end
            elseif ~strcmp(obj.Scope.Value,'Whole project')
                assert(session.Position > 0,'detecdivui:PipelineTarget','Select a FOV first.');
                indices = session.Position;
            end
            if strcmp(obj.Scope.Value,'Current ROI')
                assert(session.Zone > 0,'detecdivui:PipelineTarget','Select a ROI first.');
                roiIndex = session.Zone;
            end
            ctx.shallow = project; ctx.shallowObj = project;
            if ~rawMode
                ctx.fovList = project.fov(indices);
                ctx.images = ctx.fovList;
            end
            rois = [];
            roiFovs = indices; if rawMode || ~isempty(roiTargets), roiFovs = []; end
            for k = roiFovs
                candidates = project.fov(k).roi;
                if ~isempty(roiIndex)
                    assert(all(roiIndex <= numel(candidates)),'detecdivui:ROISelection','ROI index is out of range for a selected FOV.');
                    candidates = candidates(roiIndex);
                end
                for j = 1:numel(candidates)
                    item = candidates(j);
                    if strlength(string(item.id)) > 0 || ~isempty(item.value) || ~isempty(item.image)
                        if isempty(rois), rois = item; else, rois(end+1) = item; end %#ok<AGROW>
                    end
                end
            end
            if ~isempty(roiTargets), rois = pipelineResolveRoiTargets(project,roiTargets); end
            if ~isempty(rois), ctx.roiList = rois; ctx.rois = rois; end
            frames = detecdivui.RunSetup.selection(settings.frames);
            ctx.sel = struct('fovs',indices,'rois',roiIndex,'frames',frames);
            if ~isempty(roiTargets), ctx.sel.roiTargets = roiTargets; end
            ctx.run = struct('fovIndex',indices,'rois',roiIndex,'frames',frames, ...
                'nodeParams',obj.Draft.Overrides);
            ctx.run.selectedNodes = selectedIds;
            if obj.field(obj.Draft.Settings,'assistantPrepared',false), ctx.run.assistantPrepared = true; end
            ctx.run.runPolicy = settings.runPolicy; ctx.run.resume = strcmp(settings.runPolicy,'resume');
            ctx.run.gpuPolicy = settings.gpuPolicy; ctx.run.executionTarget = settings.executionTarget;
            ctx.run.inputSourceMode = settings.inputSourceMode;
            ctx.run.useExistingProjectSources = strcmp(settings.inputSourceMode,'existing_rois');
            ctx.run.rawDataPath = settings.rawDataPath;
            ctx.run.projectPath = fullfile(project.io.path,project.io.file);
            ctx.io = struct('existingPolicy',settings.outputPolicy,'globalExistingPolicy',settings.outputPolicy, ...
                'rawDataPath',settings.rawDataPath,'projectPath',ctx.run.projectPath);
            ctx.rawDataPath = settings.rawDataPath;
            ctx.dataLoader = struct('path',settings.rawDataPath,'useExistingProjectSources',ctx.run.useExistingProjectSources);
            for k = 1:numel(template.nodes)
                node = template.nodes(k);
                if ~strcmpi(node.type,'dataLoader'), continue; end
                index = find(strcmp({ctx.run.nodeParams.id},node.id),1);
                if isempty(index)
                    ctx.run.nodeParams(end+1) = struct('id',node.id,'params',struct()); index = numel(ctx.run.nodeParams);
                end
                ctx.run.nodeParams(index).params.useExistingProjectSources = ~rawMode;
                if rawMode, ctx.run.nodeParams(index).params.path = settings.rawDataPath; end
            end
            if strcmp(settings.inputSourceMode,'raw_dataloader')
                assert(~isempty(strtrim(settings.rawDataPath)),'detecdivui:RawDataPath','Choose a raw data folder in Run.');
                ctx = rmfield(ctx,intersect(fieldnames(ctx),{'fovList','images','roiList','rois'}));
            end
            if isfield(obj.Draft.Settings,'extraContext')
                extra = obj.Draft.Settings.extraContext;
                if isfield(extra,'run'), ctx.run = obj.overlay(extra.run,ctx.run); end
                if isfield(extra,'io'), ctx.io = obj.overlay(extra.io,ctx.io); end
                for key = {'hub','exec','names','executionPolicy'}
                    if isfield(extra,key{1}), ctx.(key{1}) = extra.(key{1}); end
                end
            end
            if strcmp(settings.executionTarget,'local_wsl')
                if ~isfield(ctx,'exec'), ctx.exec = struct(); end
                if ~isfield(ctx.exec,'python'), ctx.exec.python = struct(); end
                ctx.exec.python.backend = 'wsl';
            end
            if isfield(obj.Draft.Settings,'intentProposal')
                ctx.workflowIntent = obj.Draft.Settings.intentProposal;
                effective = struct('nodes',obj.Draft.effectiveNodes(),'edges',template.edges,'branches',template.branches);
                ctx.workflowIntent.modifiedAfterProposal = ~isfield(ctx.workflowIntent,'graphSignature') || ...
                    ~strcmp(ctx.workflowIntent.graphSignature,detecdivui.IntentPlanner.configurationSignature(effective));
            end
        end
        function run = draftRun(obj)
            template = obj.configurationTemplate();
            assert(~isempty(template) && obj.canConfigureRun(),'detecdivui:Pipeline','Select an editable run or pipeline.');
            settings = obj.Setup.values();
            run = pipelineRun(); run.runId = strtrim(settings.runId);
            run.templateId = template.strid; run.templatePath = template.path;
            run.pipelineRef = struct('id',template.strid,'path',template.path,'version',template.version);
            ctx = obj.context();
            ctx = rmfield(ctx,intersect(fieldnames(ctx),{'shallow','shallowObj','images','fovList','roiList','rois'}));
            ctx.pipelineSpec = struct('name',template.strid,'path',template.path, ...
                'nodes',template.nodes,'edges',template.edges,'branches',template.branches, ...
                'version',template.version,'runProfiles',template.runProfiles);
            saved = obj.selectedRun();
            if ~isempty(saved)
                run.runId = saved.runId;
                run.templateId = saved.templateId; run.templatePath = saved.templatePath;
                run.pipelineRef = saved.pipelineRef;
                ctx.pipelineSpec = saved.ctx.pipelineSpec;
            elseif isempty(run.runId)
                run.runId = obj.nextRunId();
            end
            run.ctx = ctx; run.description = settings.description;
            if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                project = obj.Session.Project; run.projectName = project.io.file;
                if ~isempty(project.io.path), run.projectPath = fullfile(project.io.path,project.io.file); end
                run.targetRef.projectPath = run.projectPath; run.targetRef.projectName = run.projectName;
                run.targetRef.fovIds = ctx.sel.fovs; run.targetRef.roiIds = ctx.sel.rois;
                if isfield(ctx.sel,'roiTargets'), run.targetRef.roiTargets = ctx.sel.roiTargets; end
            end
        end
        function forgetProject(obj,project)
            obj.Draft.forgetProject(project);
            obj.ProjectLibraries(arrayfun(@(item)isequal(item.project,project),obj.ProjectLibraries)) = [];
            if isequal(obj.LibraryProject,project)
                obj.Templates = {};
                obj.Template = [];
                if isgraphics(obj.OpenDialog), delete(obj.OpenDialog); end
            end
            obj.RunTemplates = obj.RunTemplates(~arrayfun(@(item)isequal(item.project,project),obj.RunTemplates));
            if isequal(obj.ProposalProject,project), obj.cancelProposal(); end
            obj.PlanHistory = obj.PlanHistory(~arrayfun(@(item)isequal(item.project,project),obj.PlanHistory));
            if isgraphics(obj.PlanHistoryFigure), delete(obj.PlanHistoryFigure); end
        end
        function rebindProject(obj,oldProject,newProject)
            obj.Draft.rebindProject(oldProject,newProject);
            if ~isempty(obj.RunEditorTemplate) && isequal(obj.RunsProject,oldProject)
                obj.RunsProject = newProject;
            end
            if isequal(obj.LibraryProject,oldProject), obj.LibraryProject = newProject; end
            for k = 1:numel(obj.ProjectLibraries)
                if isequal(obj.ProjectLibraries(k).project,oldProject)
                    obj.ProjectLibraries(k).project = newProject;
                end
            end
            obj.RunTemplates = obj.RunTemplates(~arrayfun(@(item)isequal(item.project,oldProject),obj.RunTemplates));
            for k = 1:numel(obj.PlanHistory)
                if isequal(obj.PlanHistory(k).project,oldProject), obj.PlanHistory(k).project = newProject; end
            end
            if isequal(obj.ProposalProject,oldProject), obj.cancelProposal(); end
        end
        function newRun(obj)
            if ~obj.loadSelectedRun(), return; end
            if isempty(obj.Template) || isempty(obj.Session) || isempty(obj.Session.Project), return; end
            % Starting over is explicit; it never creates a folder or starts work.
            obj.Draft.newRun(); obj.Setup.load(struct());
            settings = obj.Setup.values(); settings.suggestedRunId = obj.nextRunId();
            if obj.Session.Position > 0, settings.fovs = num2str(obj.Session.Position); end
            if obj.Session.Zone > 0, settings.rois = num2str(obj.Session.Zone); end
            obj.Draft.configure(settings); obj.loadSettings();
            obj.Scope.Value = 'Run selection';
            obj.EditingDraft = true;
            obj.refresh(); obj.openSettings('Run');
            obj.setStatus('New run draft');
        end
        function run = saveRun(obj,review,reviewedProject)
            run = [];
            activity = obj.Progress.begin('Saving run...'); %#ok<NASGU>
            try
                if nargin>=2 && ~isempty(review), obj.requireConfirmedRun(review,reviewedProject); end
                draft = obj.draftRun(); project = obj.Session.Project;
                detecdiv_local_run_lock('assert',project);
                assert(~isempty(project.io.path) && isfolder(fullfile(project.io.path,project.io.file)), ...
                    'detecdivui:ProjectPath','Save the project before saving a run.');
                settings = obj.Setup.values(); scope = obj.Scope.Value; id = draft.runId;
                assert(isempty(id) || (~isempty(regexp(id,'^[A-Za-z0-9][A-Za-z0-9_.-]*$','once')) && ~ismember(id,{'.','..'})), ...
                    'detecdivui:RunId','Use letters, numbers, dots, underscores or hyphens for the run ID.');
                update = obj.selectedRun();
                existing = detecdivui.ProjectRuns.cached(project);
                if isempty(update)
                    assert(~any(strcmp({existing.runId},id)) && ...
                        ~isfolder(fullfile(project.io.path,project.io.file,'pipeline',id)), ...
                        'detecdivui:RunExists','Run ID already exists. Choose a new ID.');
                    run = pipelineRunNew(project,draft.templateId,draft.templatePath,'runId',id, ...
                        'ctx',draft.ctx,'description',draft.description,'pipelineRef',draft.pipelineRef, ...
                        'targetRef',draft.targetRef,'notifyWorkspace',false);
                else
                    assert(any(arrayfun(@(item)isequal(item,update),existing)) && strcmp(update.status,'new'),'detecdivui:RunExists', ...
                        'This run can no longer be edited. Choose New Run to create a new configuration.');
                    run = update; run.ctx = draft.ctx; run.description = draft.description;
                    run.targetRef = draft.targetRef;
                end
                pipelineRunSave(run,struct('sidecars',false,'verbose',false));
                shallowSave(project,'shallowObj');
                settings = obj.overlay(obj.Draft.Settings,settings);
                if isempty(update), obj.Draft.newRun(); end
                obj.refreshRuns();
                if ~strcmp(obj.RunPicker.Value,run.runId)
                    obj.RunPicker.Value = run.runId; obj.selectCompactRun();
                end
                settings.runId = run.runId;
                persisted = detecdivui.RunSetup.fromRun(run); settings.extraContext = persisted.extraContext;
                if ~strcmp(scope,'Run selection')
                    settings.fovs = persisted.fovs; settings.rois = persisted.rois;
                end
                if isfield(settings,'suggestedRunId'), settings = rmfield(settings,'suggestedRunId'); end
                obj.Draft.configure(settings); obj.loadSettings();
                obj.setStatus(['Run saved: ' run.runId]);
            catch err
                run = []; obj.setStatus(err.message);
            end
        end
        function launchRun(obj,confirm)
            if obj.Busy || ~obj.canConfigureRun(), return; end
            review = [];
            if obj.field(obj.Draft.Settings,'assistantPrepared',false)
                try
                    project = obj.Session.Project;
                    review = obj.draftRun();
                    settings = obj.Setup.values();
                    rois = 'all';
                    if isfield(review.ctx.sel,'roiTargets')
                        rois = settings.rois;
                    elseif ~isempty(review.ctx.sel.rois)
                        rois = mat2str(review.ctx.sel.rois);
                    end
                    message = sprintf(['Start %s using %s?\nFOVs: %s\nROIs: %s\nFrames: %s\nExecution: %s · Device: %s'], ...
                        review.runId,review.templateId,mat2str(review.ctx.sel.fovs),rois, ...
                        settings.frames,settings.executionTarget,settings.gpuPolicy);
                    if nargin<2
                        window = ancestor(obj.LaunchButton,'figure');
                        confirm = @(text)strcmp(uiconfirm(window,text,'Confirm Pipeline Run', ...
                            'Options',{'Launch','Cancel'},'DefaultOption',2,'CancelOption',2),'Launch');
                    end
                    if ~confirm(message), return; end
                    obj.requireConfirmedRun(review,project);
                catch err
                    obj.setStatus(err.message); return;
                end
            end
            [ok,~] = obj.check('validate');
            if ~ok, return; end
            if ~isempty(review)
                try
                    obj.requireConfirmedRun(review,project);
                catch err
                    obj.setStatus(err.message); return;
                end
            end
            settings = obj.Setup.values();
            project = obj.Session.Project;
            run = obj.saveRun(review,project);
            if isempty(run), return; end
            monitor = obj.Monitor;
            entry = monitor.begin(project.io.file,run,settings.executionTarget);
            activity = obj.Progress.begin('Submitting run...'); %#ok<NASGU>
            try
                if strcmp(settings.executionTarget,'hub')
                    hub = detecdiv_hub_settings_get();
                    [job,run] = detecdiv_hub_submit_pipeline_run(run,project,'Hub',hub);
                    monitor.startHub(entry,job,run.path,hub,@(state)obj.updateHubRunStatus(run,state));
                else
                    snapshot = detecdivui.ProjectRuns.snapshot(run);
                    snapshot.setPath(fullfile(run.path,'pipeline_snapshot'));
                    pipelineSave(snapshot,'Artifacts',false,'Audit',false);
                    snapshotFile = fullfile(snapshot.path,'pipeline.json');
                    detecdiv_local_submit_pipeline_run(run,project,snapshotFile, ...
                        'TemplateSnapshotPath',snapshotFile, ...
                        'EventCallback',@(event)monitor.localEvent(entry,event), ...
                        'CompletionCallback',@(result,~,~)obj.runFinished(project,run,result,entry));
                    if strcmp(run.status,'new'), run.status = 'queued'; end
                    monitor.queued(entry);
                end
                tab = obj.Tabs.SelectedTab;
                obj.selectCompactRun();
                obj.selectDetailTab(tab);
                obj.updateHistory();
                obj.setStatus(['Submitted ' run.runId]);
            catch err
                monitor.finish(entry,'Submission error',err.message);
                obj.setStatus(err.message);
            end
        end
        function requireConfirmedRun(obj,review,project)
            current = obj.draftRun();
            assert(isequal(project,obj.Session.Project) && strcmp(current.runId,review.runId) && ...
                strcmp(current.description,review.description) && isequaln(current.ctx,review.ctx), ...
                'detecdivui:RunConfirmation','The run changed. Review the settings and confirm again.');
        end
        function saveTemplate(obj,parent)
            if isempty(obj.Template), return; end
            activity = obj.Progress.begin('Saving pipeline...'); %#ok<NASGU>
            try
                if isempty(obj.Template.path)
                    if nargin<2, parent = uigetdir(pwd,'Choose a parent folder for this pipeline'); end
                    if isequal(parent,0), return; end
                    destination = fullfile(parent,obj.Template.strid);
                    assert(~isfolder(destination),'detecdivui:PlanDestination','Choose another folder; this pipeline directory already exists.');
                    saved = pipeline();
                    for key = properties(obj.Template)', saved.(key{1}) = obj.Template.(key{1}); end
                    saved.path = destination; pipelineSave(saved,'Artifacts',false);
                    obj.Template.path = destination; obj.setStatus('Pipeline saved'); obj.rememberPipeline(destination); return;
                end
                pipelineSave(obj.Template); obj.setStatus('Pipeline saved'); obj.rememberPipeline(obj.Template.path);
            catch err
                obj.setStatus(err.message);
            end
        end
        function file = exportPortableDraft(obj,destination)
            file = '';
            try
                assert(~isempty(obj.Template) && ~isempty(obj.Session) && ~isempty(obj.Session.Project) && ...
                    isempty(obj.selectedRun()), ...
                    'detecdivui:PortableDraft','Select a project pipeline draft.');
                ctx = obj.context();
                project = ctx.shallow;
                assert(~isempty(project.projectId),'detecdivui:PortableProject', ...
                    'The project needs the same exported project ID on both applications.');
                assert(strcmp(ctx.run.inputSourceMode,'existing_rois'),'detecdivui:PortableSource', ...
                    'A portable draft requires existing project FOVs or ROIs.');
                if nargin < 2
                    [name,folder] = uiputfile('*.json','Export Run Draft','run-draft.json');
                    if isequal(name,0), return; end
                    destination = fullfile(folder,name);
                end
                destination = char(java.io.File(destination).getCanonicalPath());
                assert(~isfile(destination),'detecdivui:PortableDestination','Choose a new draft file.');
                [folder,name,extension] = fileparts(destination);
                copy = obj.copyTemplate();
                base = copy.path;
                if isempty(base), base = folder; end
                detail = detecdivui.portableRunDocument(project,copy,ctx,base,obj.Setup.values());
                for k = 1:numel(copy.nodes)
                    copy.nodes(k).enabled = any(strcmp(ctx.run.selectedNodes,copy.nodes(k).id));
                end
                copy.jsonExtensions.compatDraft = detail;
                copy.path = folder;
                pipelineSave(copy,'Artifacts',false,'FileName',[name extension]);
                obj.setStatus('Portable run draft exported'); file = destination;
            catch err
                obj.setStatus(err.message);
            end
        end
        function defineROIs(obj)
            if ~isempty(obj.selectedRun()) || isempty(obj.OnDefineROIs) || isempty(obj.Template) || obj.SelectedStep < 1, return; end
            if isempty(obj.Session) || isempty(obj.Session.Project) || obj.Session.Position == 0
                obj.setStatus('Select a project FOV in the viewer before defining ROIs.'); return;
            end
            nodes = obj.Draft.effectiveNodes(); node = nodes(obj.SelectedStep);
            if ~any(strcmpi(node.type,{'roiManual','roiPattern','roiIdentify','roiGrid','roiTracked'}))
                obj.setStatus('Select an ROI definition step'); return;
            end
            project = obj.Session.Project; token = obj.DefinitionContext; position = obj.Session.Position;
            indices = obj.field(node.params,'fovIndex',[]);
            settings = obj.Setup.values();
            if isempty(indices) && strcmp(obj.Scope.Value,'Run selection')
                try
                    indices = detecdivui.RunSetup.selection(settings.fovs,cellstr(string({project.fov.id})));
                catch err, obj.setStatus(err.message); return;
                end
            end
            if ~isempty(indices) && ~ismember(position,indices), position = indices(1); end
            if strcmp(settings.inputSourceMode,'raw_dataloader') && ~obj.matchesRawSource(project,position,settings.rawDataPath)
                obj.setStatus('Open the selected raw acquisition in Projects before defining ROIs on it.'); return;
            end
            signature = jsonencode(obj.Template.nodes(obj.SelectedStep));
            callback = detecdivui.Callback(obj,'widgetEvent','roiDefinition',token,project,position,node,signature);
            scope = struct('pipeline',obj.Template.strid,'node',node.id,'position',position,'definitionOnly',false);
            detecdivui.Callback.call(obj.OnDefineROIs,project,node,callback,scope);
        end
        function acceptRoiDefinition(obj,token,project,position,node,signature,ctx)
            assert(token == obj.DefinitionContext && isequal(project,obj.Session.Project) && ...
                obj.Session.Position == position && ctx.fovIndex == position && isequal(ctx.shallow,project), ...
                'detecdivui:ROIContext','The project or pipeline changed. Open Define ROIs again.');
            index = find(strcmp({obj.Template.nodes.id},node.id),1);
            assert(~isempty(index) && strcmp(jsonencode(obj.Template.nodes(index)),signature), ...
                'detecdivui:ROIContext','The ROI step changed. Open Define ROIs again.');
            copy = obj.copyTemplate();
            copy.nodes(index).params = ctx.params;
            overrides = obj.Draft.Overrides;
            at = find(strcmp({overrides.id},node.id),1);
            if isempty(at)
                overrides(end+1) = struct('id',node.id,'params',struct());
                at = numel(overrides);
            end
            for key = fieldnames(ctx.params)'
                if strcmp(pipelineParamScope(copy.nodes(index),key{1}),'run')
                    overrides(at).params.(key{1}) = ctx.params.(key{1});
                end
            end
            settings = obj.overlay(obj.Draft.Settings,obj.Setup.values());
            obj.installDefinition(copy,settings,overrides,index);
            obj.setStatus('ROI definition updated');
        end
        function review = reviewRun(obj)
            review = struct(); index = obj.Inspect.UserData;
            if isempty(index) || ~isempty(obj.RunEditorTemplate), return; end
            activity = obj.Progress.begin('Reading run review...'); %#ok<NASGU>
            obj.LastRunReview = struct(); obj.RunNodes.Data = cell(0,3); obj.RunIssues.Data = cell(0,1);
            obj.RunReviews{index} = [];
            try
                obj.setStatus('Reading run review...');
                [review,~] = pipelineRunReview(obj.RunObjects(index));
                obj.RunReviews{index} = review; obj.showRunReview(review);
                obj.Runs.Data{index,2} = review.status;
                obj.updateHistory();
                obj.setStatus(['Run ' review.status]);
            catch err
                obj.RunIssues.Data = {err.message};
                obj.Checks.Data = {'Error',err.message};
                obj.setStatus(err.message);
            end
        end
    end
    methods (Access = private)
        function switchLibrary(obj,project)
            obj.EditingDraft = false;
            if isgraphics(obj.OpenDialog), delete(obj.OpenDialog); end
            previous = find(arrayfun(@(item)isequal(item.project,obj.LibraryProject),obj.ProjectLibraries),1);
            if ~isempty(obj.Templates) || ~isempty(previous)
                if isempty(previous), previous = numel(obj.ProjectLibraries)+1; end
                obj.ProjectLibraries(previous) = struct('project',obj.LibraryProject, ...
                    'templates',{obj.Templates},'active',obj.Template);
            end
            obj.LibraryProject = project;
            obj.Templates = {};
            obj.Template = [];
            active = find(arrayfun(@(item)isequal(item.project,project),obj.ProjectLibraries),1);
            if ~isempty(active)
                obj.Templates = obj.ProjectLibraries(active).templates;
                obj.Template = obj.ProjectLibraries(active).active;
            end
            obj.DefinitionContext = obj.DefinitionContext+1;
        end
        function showOpenDialog(obj)
            if isgraphics(obj.OpenDialog), figure(obj.OpenDialog); return; end
            if ~isempty(obj.RecentPipelines.File), obj.RecentPipelines.reload(); end
            obj.OpenDialog = uifigure('Name','Open Pipeline','Tag','pipeline-open-dialog', ...
                'Position',[320 230 720 400],'WindowStyle','modal','Visible','off');
            grid = uigridlayout(obj.OpenDialog,[4 1],'RowHeight',{22,'1x',24,30});
            uilabel(grid,'Text','Recent Pipelines','FontWeight','bold');
            table = uitable(grid,'Tag','pipeline-open-recent-table','RowName',{}, ...
                'ColumnName',{'Pipeline','File'},'ColumnWidth',{190,'auto'}, ...
                'SelectionType','row','Multiselect','off');
            status = uilabel(grid,'Text','','Interpreter','none','Tag','pipeline-open-status');
            actions = uigridlayout(grid,[1 4],'Padding',[0 0 0 0], ...
                'ColumnWidth',{'1x',144,72,92});
            browse = uibutton(actions,'Text','Browse Files...','Tag','pipeline-open-browse', ...
                'ButtonPushedFcn',@(~,~)obj.openFromDialog(table,status,true));
            browse.Layout.Column = 2;
            cancel = uibutton(actions,'Text','Cancel','ButtonPushedFcn',@(~,~)delete(obj.OpenDialog));
            cancel.Layout.Column = 3;
            open = uibutton(actions,'Text','Open','Tag','pipeline-open-selected', ...
                'ButtonPushedFcn',@(~,~)obj.openFromDialog(table,status,false));
            open.Layout.Column = 4;
            table.CellSelectionCallback = @(~,event)set(open,'Enable',obj.onOff(~isempty(event.Indices)));
            menu = uicontextmenu(obj.OpenDialog);
            uimenu(menu,'Text','Clear Recent Pipelines','Tag','pipeline-clear-recent', ...
                'MenuSelectedFcn',@(~,~)obj.clearOpenHistory(table,open,status));
            table.ContextMenu = menu;
            obj.fillOpenHistory(table,open,status);
            obj.OpenDialog.Visible = 'on';
        end
        function fillOpenHistory(obj,table,open,status)
            paths = obj.RecentPipelines.Paths;
            names = arrayfun(@(path)obj.pipelineFileLabel(path),paths,'UniformOutput',false);
            table.Data = [reshape(names,[],1),cellstr(paths)];
            table.Selection = [];
            open.Enable = 'off';
            status.Text = obj.RecentPipelines.LastError;
            if isempty(paths) && isempty(status.Text)
                status.Text = 'No recent pipelines. Use Browse Files to open one.';
            end
            status.Tooltip = status.Text;
        end
        function clearOpenHistory(obj,table,open,status)
            obj.clearRecentPipelines();
            obj.fillOpenHistory(table,open,status);
        end
        function openFromDialog(obj,table,status,browse)
            if browse
                [file,folder] = uigetfile('*.json','Open Pipeline');
                if isequal(file,0) || ~isgraphics(table), return; end
                template = obj.openTemplate(fullfile(folder,file));
            else
                row = table.Selection;
                if isempty(row), return; end
                template = obj.openRecent(table.Data{row(1),2});
            end
            if ~isgraphics(status), return; end
            if isempty(template)
                status.Text = obj.Status.Text;
                status.Tooltip = status.Text;
            else
                delete(obj.OpenDialog);
            end
        end
        function createLibrary(obj)
            if isgraphics(obj.LibraryTable), return; end
            grid = uigridlayout(obj.LibraryPanel,[2 1]); grid.Padding = [0 0 0 0];
            grid.RowHeight = {24,'1x'}; grid.RowSpacing = 4;
            buttons = uigridlayout(grid,[1 3]); buttons.Padding = [0 0 0 0]; buttons.ColumnWidth = {'1x',65,65};
            obj.LibraryName = uilabel(buttons,'Text','Pipelines','FontWeight','bold','Tag','pipeline-library-name');
            uibutton(buttons,'Text','New...','Tag','pipeline-library-new', ...
                'Tooltip','Create an independent pipeline','ButtonPushedFcn',@(~,~)obj.newTemplate());
            obj.LibraryOpen = uibutton(buttons,'Text','Open...','Tag','pipeline-library-file', ...
                'Tooltip','Open a recent pipeline or browse for a file','ButtonPushedFcn',@(~,~)obj.openTemplate());
            obj.LibraryTable = uitable(grid,'Tag','pipeline-library','RowName',{}, ...
                'ColumnName',{'Pipeline','Source'},'ColumnWidth',{'auto',95}, ...
                'SelectionType','row','Multiselect','off');
            menu = uicontextmenu(ancestor(grid,'figure'),'Tag','pipeline-recent-menu');
            obj.LibraryCopy = uimenu(menu,'Text','Copy Pipeline Path','Enable','off','Tag','pipeline-library-copy', ...
                'MenuSelectedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','libraryCopy')});
            obj.LibraryTable.ContextMenu = menu;
            obj.bindBrowserCallbacks();
        end
        function bindBrowserCallbacks(obj)
            % Replace anonymous callbacks retained by a viewer across a class edit.
            if isgraphics(obj.LibraryTable) && ~iscell(obj.LibraryTable.CellSelectionCallback)
                obj.LibraryTable.CellSelectionCallback = {@detecdivui.Callback.eventWithSource, ...
                    detecdivui.Callback(obj,'widgetEvent','librarySelect')};
            end
            if isgraphics(obj.LibraryTable) && ~iscell(obj.LibraryTable.ClickedFcn)
                obj.LibraryTable.ClickedFcn = {@detecdivui.Callback.eventWithSource, ...
                    detecdivui.Callback(obj,'widgetEvent','libraryClick')};
            end
            if isgraphics(obj.HistoryTable) && ~iscell(obj.HistoryTable.CellSelectionCallback)
                obj.HistoryTable.CellSelectionCallback = {@detecdivui.Callback.eventWithSource, ...
                    detecdivui.Callback(obj,'widgetEvent','historySelect')};
            end
        end
        function refreshLibrary(obj)
            if obj.UpdatingLibrary, return; end
            if isempty(obj.RecentPipelines), obj.RecentPipelines = detecdivui.RecentPipelines(); end
            obj.createLibrary();
            obj.UpdatingLibrary = true; release = onCleanup(@()obj.endLibraryUpdate());
            project = obj.RunsProject;
            links = detecdivui.ProjectRuns.linkedPipelines(project,obj.RunObjects);
            rows = {}; data = cell(0,2); chosen = [];
            run = obj.selectedRun();
            for link = reshape(links,1,[])
                path = ''; if ~isempty(link.paths), path = link.paths{1}; end
                source = 'Project';
                if any(arrayfun(@(item)detecdivui.ProjectRuns.coversSelection(item,obj.Session),link.runs))
                    source = 'Current view';
                end
                link.runs = detecdivui.ProjectRuns.newestFirst(link.runs);
                rows{end+1} = struct('kind','linked','link',link,'path',path); %#ok<AGROW>
                data(end+1,:) = {link.name,source}; %#ok<AGROW>
                if (~isempty(run) && strcmp(detecdivui.ProjectRuns.pipelineName(run),link.name)) || ...
                        (isempty(run) && ~isempty(obj.Template) && ...
                        obj.matchesLinkedTemplate(obj.Template,link))
                    chosen = numel(rows);
                end
            end
            for template = obj.Templates
                item = template{1};
                if ~isvalid(item) || any(arrayfun(@(link)obj.matchesLinkedTemplate(item,link),links)), continue; end
                if ~isempty(chosen) && isequal(item,obj.Template), continue; end
                rows{end+1} = struct('kind','open','template',item,'path',item.path); %#ok<AGROW>
                label = item.strid;
                if sum(strcmp(cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false),label)) > 1
                    label = obj.disambiguateLibraryName(label,item.path);
                end
                data(end+1,:) = {label,'Open'}; %#ok<AGROW>
                if isempty(run) && isequal(item,obj.Template), chosen = numel(rows); end
            end
            obj.LibraryRows = rows; obj.LibraryTable.UserData = rows;
            if ~isequal(obj.LibraryTable.Data,data), obj.LibraryTable.Data = data; end
            if ~isequal(obj.LibraryTable.Selection,chosen), obj.LibraryTable.Selection = chosen; end
            obj.updateHistory();
        end
        function endLibraryUpdate(obj)
            obj.UpdatingLibrary = false;
        end
        function clickLibraryItem(obj,event)
            if obj.UpdatingLibrary || (isempty(obj.selectedRun()) && ~obj.EditingDraft), return; end
            cellInfo = event.InteractionInformation;
            row = cellInfo.Row;
            % A click on the highlighted row does not change the table selection.
            if isempty(row) || isempty(cellInfo.Column) || ~isequal(row,obj.LibraryTable.Selection), return; end
            obj.selectLibraryItem(struct('Indices',row));
        end
        function selectLibraryItem(obj,event)
            if obj.UpdatingLibrary, return; end
            if isempty(event.Indices), obj.updateHistory(); return; end
            index = event.Indices(1,1);
            if index > numel(obj.LibraryRows), return; end
            obj.LibraryTable.Selection = index;
            template = obj.openLibrarySelection(); obj.updateHistory();
            if ~isempty(template), obj.selectDetailTab(obj.StepsTab); end
        end
        function updateHistory(obj)
            selected = obj.LibraryTable.Selection;
            runs = pipelineRun.empty;
            path = '';
            if ~isempty(selected) && selected(1)<=numel(obj.LibraryRows)
                item = obj.LibraryRows{selected(1)}; path = item.path;
                if strcmp(item.kind,'linked'), runs = item.link.runs; end
            end
            obj.LibraryCopy.UserData = path;
            obj.LibraryCopy.Enable = obj.onOff(~isempty(path));
            obj.HistoryRows = runs;
            columns = {'Run','Outcome','Date'};
            if ~isequal(obj.HistoryTable.ColumnName(:),columns(:))
                obj.HistoryTable.ColumnName = columns;
                obj.HistoryTable.ColumnWidth = {'auto',72,112};
            end
            data = cell(numel(runs),3);
            for k = 1:numel(runs)
                date = detecdivui.ProjectRuns.historyDate(runs(k));
                data(k,:) = {runs(k).runId,obj.outcome(runs(k)),date};
            end
            if ~isequal(obj.HistoryTable.Data,data), obj.HistoryTable.Data = data; end
            run = obj.selectedRun(); row = [];
            if ~isempty(run), row = find(arrayfun(@(item)isequal(item,run),runs),1); end
            if ~isequal(obj.HistoryTable.Selection,row), obj.HistoryTable.Selection = row; end
            visible = obj.onOff(~isempty(runs));
            height = 0;
            if ~isempty(runs), height = '1x'; end
            if ~strcmp(obj.HistoryPanel.Visible,visible), obj.HistoryPanel.Visible = visible; end
            if ~isequal(obj.BrowserGrid.RowHeight{2},height), obj.BrowserGrid.RowHeight{2} = height; end
        end
        function selectHistory(obj,event)
            if obj.UpdatingLibrary || isempty(event.Indices), return; end
            row = event.Indices(1,1);
            if row <= numel(obj.HistoryRows)
                if obj.selectProjectRun(obj.HistoryRows(row).runId,obj.RunsProject), obj.reviewRun(); end
            end
        end
        function returnToDraft(obj)
            if isempty(obj.openLibrarySelection()), return; end
            obj.selectDetailTab(obj.StepsTab);
        end
        function updateHubRunStatus(obj,run,state)
            if ~isvalid(run), return; end
            run.ctx.hub.status = state;
            if any(strcmpi(state,{'done','failed','cancelled','canceled'}))
                run.status = state;
            else
                run.status = ['hub_' state];
            end
            if ~isempty(obj.RunObjects)
                index = find(arrayfun(@(item)isequal(item,run),obj.RunObjects),1);
                if ~isempty(index) && index <= numel(obj.RunReviews), obj.RunReviews{index} = []; end
            end
            obj.updateHistory();
        end
        function runFinished(obj,project,run,result,entry)
            if ~isvalid(obj), return; end
            status = char(string(obj.field(result,'status','failed')));
            obj.Monitor.finish(entry,status,obj.field(result,'error',''));
            [loaded,~] = pipelineRunLoad(run.path);
            if ~isempty(loaded)
                loaded.status = status;
                runs = detecdivui.ProjectRuns.cached(project);
                index = find(strcmp({runs.runId},run.runId),1);
                if ~isempty(index), runs(index) = loaded; project.processing.pipelineRun = runs; end
            else
                run.status = status;
            end
            if isequal(project,obj.RunsProject)
                tab = obj.Tabs.SelectedTab;
                obj.refreshRuns(); obj.refreshLibrary();
                if ~isempty(obj.selectedRun()), obj.reviewRun(); end
                obj.selectDetailTab(tab);
            end
        end
        function template = openLinkedPipeline(obj,link)
            template = [];
            for k = 1:numel(obj.Templates)
                candidate = obj.Templates{k};
                if isvalid(candidate) && obj.matchesLinkedTemplate(candidate,link)
                    template = candidate; break;
                end
            end
            if isempty(template)
                activity = obj.Progress.begin('Opening linked pipeline...'); %#ok<NASGU>
                for k = 1:numel(link.paths)
                    path = link.paths{k};
                    if detecdivui.ProjectRuns.isSnapshotPath(path), continue; end
                    try
                        candidate = pipelineLoad(path);
                        if ~isempty(candidate) && strcmp(candidate.strid,link.name)
                            template = candidate; break;
                        end
                    catch
                        % An old source may be unavailable. Try the other run references.
                    end
                end
            end
            if ~isempty(template)
                if link.configured
                    obj.activateProjectWorkflow(obj.Session.Project,template);
                else
                    obj.addTemplate(template); obj.selectDraft();
                end
                return;
            end
            run = detecdivui.ProjectRuns.latestSnapshot(link.runs);
            if ~isempty(run)
                template = obj.templateForRun(run);
                obj.addTemplate(template); obj.selectDraft();
                obj.setStatus(['Pipeline source unavailable · Definition from ' run.runId]);
                return;
            end
            obj.setStatus(['Pipeline source unavailable: ' link.name]);
        end
        function yes = matchesLinkedTemplate(obj,template,link)
            yes = false;
            if ~strcmp(template.strid,link.name), return; end
            if ~isempty(template.path)
                yes = any(cellfun(@(path)detecdivui.RecentPipelines.samePath(template.path,path),link.paths));
            else
                yes = any(arrayfun(@(item)isequal(item.project,obj.RunsProject) && ...
                    isequal(item.template,template) && any(strcmp({link.runs.runId},item.run.runId)),obj.RunTemplates));
            end
        end
        function copyLibraryPath(obj)
            if isempty(obj.LibraryCopy.UserData), return; end
            try
                clipboard('copy',obj.LibraryCopy.UserData); obj.setStatus('Path copied');
            catch err
                obj.setStatus(err.message);
            end
        end
        function rememberPipeline(obj,path)
            try
                obj.RecentPipelines.remember(path); obj.refreshLibrary();
            catch err, obj.setStatus(['Pipeline is available; recent history was not saved: ' err.message]);
            end
        end
        function repairCompactViews(obj)
            if isgraphics(obj.GraphPanel) && isgraphics(obj.LibraryPanel)
                assert(~isempty(obj.CompactGraph) && isvalid(obj.CompactGraph) && isgraphics(obj.CompactGraph.Axes), ...
                    'detecdivui:PipelineViews','Pipeline view is no longer available. Reopen the viewer.');
                return;
            end
            % Class edits can leave a newly renamed cached property empty in
            % live viewers. Recover the existing views from their content;
            % recreating tabs here would lose graph/history UI state.
            assert(~isempty(obj.CompactGraph) && isvalid(obj.CompactGraph) && isgraphics(obj.CompactGraph.Axes) && ...
                isgraphics(obj.CompactRuns),'detecdivui:PipelineViews','Pipeline views are no longer available. Reopen the viewer.');
            graphTab = ancestor(obj.CompactGraph.Axes,'uitab');
            runsTab = ancestor(obj.CompactRuns,'uitab');
            assert(~isempty(graphTab) && ~isempty(runsTab) && isgraphics(graphTab.Parent,'uitabgroup') && ...
                isequal(graphTab.Parent,runsTab.Parent),'detecdivui:PipelineViews','Pipeline views are no longer available. Reopen the viewer.');
            obj.CompactTabs = graphTab.Parent; obj.PipelineTab = graphTab; obj.WorkflowTab = graphTab;
            obj.CompactRunsTab = runsTab;
            graphTab.Title = 'Pipeline'; graphTab.Tag = 'pipeline-graph-tab'; runsTab.Tag = 'pipeline-runs-tab';
            buttons = findall(runsTab,'Type','uibutton','Text','Graph');
            for button = reshape(buttons,1,[])
                button.Tag = 'pipeline-show-graph';
                button.ButtonPushedFcn = {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','graphView')};
            end
        end
        function selectCompactView(obj,view)
            obj.repairCompactViews();
            if isgraphics(obj.GraphPanel), return; end
            if strcmp(view,'runs')
                tab = obj.CompactRunsTab;
            elseif strcmp(view,'library')
                obj.createLibrary(); tab = obj.LibraryTab;
            else
                tab = obj.PipelineTab;
            end
            obj.CompactTabs.SelectedTab = tab;
        end
        function finishProposal(obj)
            obj.ApplyingProposal = false; obj.updateGraph();
        end
        function renderProposal(obj)
            if isempty(obj.Proposal) || obj.ApplyingProposal, return; end
            [base,state] = obj.planningContext(); p = obj.Proposal;
            expected = p.baseSignature; if p.applied, expected = p.appliedSignature; end
            if ~isequal(obj.ProposalProject,obj.Session.Project) || ~isequal(obj.ProposalTemplate,obj.Template) || ...
                    ~strcmp(expected,jsonencode(base)) || ~strcmp(p.inventorySignature,state.signature)
                obj.Proposal = []; obj.ProposalProject = []; obj.ProposalTemplate = [];
                obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
                if ~isempty(obj.Planner) && isvalid(obj.Planner), obj.Planner.invalidate('Context changed · Refresh to propose again'); end
                return;
            end
            obj.Graph.OnToggle = [];
            obj.CompactGraph.OnToggle = [];
            obj.CompactGraph.EditableModules = false;
            obj.Graph.show(p.viewNodes,p.viewEdges,0,true(1,numel(p.viewNodes)),p.statuses);
            obj.CompactGraph.show(p.viewNodes,p.viewEdges,0,true(1,numel(p.viewNodes)),p.statuses);
            label = 'Proposal'; if p.applied, label = 'Workflow draft'; end
            obj.RunState.Text = sprintf('%s · %d added / %d reused',label, ...
                nnz(strcmp(p.statuses,'Added')),nnz(strcmp(p.statuses,'Reused step')));
            obj.RunState.Tooltip = 'Reused step means a configuration was preserved; scientific results still require checks.';
        end
        function openPlanStep(obj,index,open)
            if ~isempty(obj.Proposal)
                nodes = obj.Proposal.viewNodes;
                if index<1 || index>numel(nodes), return; end
                id = nodes(index).id; target = [];
                if ~isempty(obj.Template), target = find(strcmp({obj.Template.nodes.id},id),1); end
                if ~isempty(target)
                    if open, obj.openSettings('Steps'); end
                    obj.showParams(target);
                else
                    at = find(strcmp(obj.Proposal.changes(:,1),id),1);
                    if ~isempty(at), obj.setStatus(strjoin(obj.Proposal.changes(at,[2 3 4]),' · ')); end
                end
            elseif open
                obj.openStep(index);
            else
                obj.showParams(index);
            end
        end
        function historySelected(~,event,events,details)
            if isempty(event.Indices), return; end
            selected = events{event.Indices(1,1)};
            details.Value = cellstr(splitlines(string(jsonencode(selected,'PrettyPrint',true))));
        end
        function id = nextRunId(obj)
            base = matlab.lang.makeValidName(char(string(obj.Template.strid))); n = 1; names = {}; root = '';
            if isempty(base), base = 'pipeline'; end
            if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                project = obj.Session.Project; runs = project.processing.pipelineRun;
                if ~isempty(runs), names = {runs.runId}; end
                if ~isempty(project.io.path), root = fullfile(project.io.path,project.io.file,'pipeline'); end
            end
            id = sprintf('%s_%d',base,n);
            while any(strcmp(names,id)) || (~isempty(root) && isfolder(fullfile(root,id)))
                n = n+1; id = sprintf('%s_%d',base,n);
            end
        end
        function followRun(obj)
            if obj.Busy || obj.UpdatingLibrary, return; end
            obj.bindBrowserCallbacks();
            obj.updateHistory();
            if ~isempty(obj.Proposal) || isempty(obj.RunPicker) || ~isvalid(obj.RunPicker) || ...
                    strcmp(obj.RunPicker.Value,'draft') || isempty(obj.RunObjects), return; end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if isempty(index) || ~isvalid(obj.RunObjects(index)), return; end
            run = obj.RunObjects(index);
            if isempty(obj.RunEditorTemplate)
                obj.RunState.Text = char(string(run.status));
            elseif ~strcmp(run.status,'new')
                tab = obj.Tabs.SelectedTab;
                obj.selectCompactRun();
                obj.selectDetailTab(tab);
            end
            obj.syncDetailTabs(run);
            if isfield(run.progress,'message') && ~isempty(run.progress.message)
                obj.RunState.Tooltip = char(string(run.progress.message));
            end
            obj.Runs.Data{index,2} = obj.outcome(run);
            if isgraphics(obj.CompactRuns)
                obj.CompactRuns.Data{index,2} = run.status;
                obj.CompactRuns.Data{index,4} = run.updatedAt;
            end
        end
        function ok = loadSelectedRun(obj)
            ok = true;
            run = obj.selectedRun();
            if isempty(run), return; end
            try
                template = obj.templateForRun(run);
                obj.RunPicker.Value = 'draft';
                obj.addTemplate(template); obj.selectDraft();
            catch err
                ok = false; obj.setStatus(err.message);
            end
        end
        function openStep(obj,index)
            if obj.canConfigureRun()
                obj.openSettings('Steps'); obj.showParams(index);
            else
                obj.openSettings('Run');
                obj.selectSavedStep(index);
            end
        end
        function selectCompactRun(obj)
            if ~obj.ApplyingProposal && ~isempty(obj.Proposal), obj.cancelProposal(); end
            if strcmp(obj.RunPicker.Value,'draft')
                if ~isempty(obj.RunEditorTemplate), obj.clearModuleSelection(); end
                obj.RunEditorTemplate = [];
                obj.Draft.select(obj.RunsProject,obj.Template); obj.loadSettings();
                obj.Inspect.UserData = []; obj.Inspect.Enable = 'off'; obj.MoreRun.Enable = 'off';
                obj.UseRunPipeline.Enable = 'off';
                if ~isempty(fieldnames(obj.LastRunReview)), obj.Checks.Data = cell(0,2); end
                obj.LastRunReview = struct(); obj.RunState.Text = 'Draft'; obj.updateGraph();
                obj.refreshLibrary(); return;
            end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if ~isempty(index), obj.selectRun(struct('Indices',[index 1])); end
        end
        function refreshSelectedRun(obj)
            if isempty(obj.Session) || isempty(obj.Session.Project), obj.refresh();
            else, obj.refreshProjectRuns(); end
            if ~strcmp(obj.RunPicker.Value,'draft'), obj.selectCompactRun(); obj.reviewRun(); end
        end
        function selectTemplate(obj)
            index = obj.Selector.Value;
            if obj.Template ~= obj.Templates{index}, obj.DefinitionContext = obj.DefinitionContext+1; end
            obj.Template = obj.Templates{index}; obj.EditingDraft = false;
            obj.RunPicker.Value = 'draft'; obj.refresh();
            obj.selectCompactView('pipeline');
            if ~isempty(obj.Template.path), obj.rememberPipeline(obj.Template.path); end
        end
        function selectStep(obj,event)
            if isempty(event.Indices), return; end
            obj.showParams(event.Indices(1,1));
        end
        function showParams(obj,index)
            obj.SelectedStep = index;
            nodes = obj.Draft.effectiveNodes(); node = nodes(index);
            obj.ModuleLabel.Text = sprintf('%s · %s',node.id,obj.field(node,'pkg',node.type));
            obj.ModuleLabel.Tooltip = obj.ModuleLabel.Text;
            obj.BindingRows = detecdivui.PipelineBindings.describe(node,nodes);
            bindings = cell(numel(obj.BindingRows),4);
            for k = 1:numel(obj.BindingRows)
                row = obj.BindingRows(k); scope = 'Pipeline';
                if obj.Draft.has(node.id,row.param), scope = 'This Run *'; end
                bindings(k,:) = {row.direction,row.resource,row.text,scope};
            end
            obj.BindingTable.Data = bindings; obj.BindingTable.UserData = obj.BindingRows;
            obj.SelectedBinding = 0; obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off';
            obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            template = obj.configurationTemplate();
            definition = template.nodes(index);
            [~,definitionKeys] = detecdivui.PipelineBindings.describe(definition,template.nodes);
            obj.showStaticParameters(definition,definitionKeys);
            obj.showClassifierLink(definition);
            obj.updateGraph();
        end
        function loadSettings(obj)
            obj.Setup.load(obj.Draft.Settings);
            if ~isempty(fieldnames(obj.Draft.Settings))
                obj.Scope.Value = 'Run selection';
            elseif strcmp(obj.Scope.Value,'Run selection')
                obj.Scope.Value = 'Current FOV';
            end
            if isempty(fieldnames(obj.Draft.Settings)) && ~isempty(obj.Session)
                if obj.Session.Position > 0, obj.Setup.Controls.fovs.Value = num2str(obj.Session.Position); end
                if obj.Session.Zone > 0, obj.Setup.Controls.rois.Value = num2str(obj.Session.Zone); end
            end
        end
        function settingsChanged(obj)
            if ~obj.canConfigureRun(), return; end
            settings = obj.overlay(obj.Draft.Settings,obj.Setup.values());
            obj.Draft.configure(settings); obj.Scope.Value = 'Run selection'; obj.invalidate(); obj.updateGraph();
        end
        function included = includedSteps(obj)
            included = false(1,0);
            template = obj.configurationTemplate();
            if isempty(template), return; end
            nodes = template.nodes; included = true(1,numel(nodes));
            if isfield(nodes,'enabled'), included = logical([nodes.enabled]); end
            if isfield(obj.Draft.Settings,'selectedNodes')
                included = included & ismember(string({nodes.id}),string(obj.Draft.Settings.selectedNodes));
            end
        end
        function updateGraph(obj)
            obj.updateViewIdentity();
            obj.CompactGraph.EditableModules = isempty(obj.selectedRun()) && isempty(obj.Proposal);
            template = obj.configurationTemplate(); run = obj.selectedRun();
            if isempty(template)
                obj.Graph.show(struct([]),struct([]),0);
                if isempty(run), obj.CompactGraph.show(struct([]),struct([]),0); end
            elseif obj.canConfigureRun()
                included = obj.includedSteps();
                obj.Graph.show(template.nodes,template.edges,obj.SelectedStep,included);
                if obj.EditingDraft || ~isempty(run)
                    obj.CompactGraph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
                    obj.CompactGraph.show(template.nodes,template.edges,obj.SelectedStep,included);
                else
                    obj.CompactGraph.OnToggle = [];
                    enabled = true(1,numel(template.nodes));
                    if isfield(template.nodes,'enabled'), enabled = logical([template.nodes.enabled]); end
                    obj.CompactGraph.show(template.nodes,template.edges,obj.SelectedStep,enabled);
                end
                state = 'Draft'; if ~isempty(run), state = 'New'; end
                obj.RunState.Text = sprintf('%s · %d / %d steps',state,nnz(included),numel(template.nodes));
                if isempty(run)
                    for k = 1:numel(included)
                        label = 'Excluded'; if included(k), label = 'Included'; end
                        obj.Steps.Data{k,3} = label;
                    end
                end
            end
            obj.renderProposal();
        end
        function toggleStep(obj,index)
            template = obj.configurationTemplate();
            if isempty(template) || ~obj.canConfigureRun() || index < 1 || index > numel(template.nodes), return; end
            node = template.nodes(index);
            if isfield(node,'enabled') && ~node.enabled, obj.setStatus('This module is disabled in the pipeline definition'); return; end
            included = obj.includedSteps(); included(index) = ~included(index);
            settings = obj.Setup.values();
            if strcmp(obj.Scope.Value,'Whole project'), settings.fovs = 'all'; settings.rois = 'all';
            elseif strcmp(obj.Scope.Value,'Current FOV')
                settings.fovs = num2str(obj.Session.Position); settings.rois = 'all';
            elseif strcmp(obj.Scope.Value,'Current ROI')
                settings.fovs = num2str(obj.Session.Position); settings.rois = num2str(obj.Session.Zone);
            end
            settings = obj.overlay(obj.Draft.Settings,settings);
            settings.selectedNodes = {template.nodes(included).id};
            obj.Draft.configure(settings); obj.invalidate(); obj.updateGraph();
            obj.setStatus(sprintf('%d steps selected',nnz(included)));
        end
        function ids = roiIds(obj,indices)
            ids = {};
            if isempty(indices), return; end
            fovs = obj.Session.Project.fov; ids = cellstr(string({fovs(indices(1)).roi.id}));
            text = obj.Setup.Controls.rois.Value;
            if ~strcmpi(strtrim(text),'all') && ~isempty(regexp(text,'[A-Za-z_]','once'))
                for k = indices(2:end)
                    assert(isequal(ids,cellstr(string({fovs(k).roi.id}))), ...
                        'detecdivui:ROISelection','Use numeric ROI indices across FOVs with different ROI IDs.');
                end
            end
        end
        function selectBinding(obj,event)
            if isempty(event.Indices), return; end
            index = event.Indices(1,1);
            if index < 1 || index > numel(obj.BindingRows), return; end
            obj.SelectedBinding = index; row = obj.BindingRows(index);
            choices = [{row.text},row.choices];
            isChoice = strcmp(detecdivui.RunDraft.valueKind(row.value),'choice');
            if isChoice, choices = [choices reshape(cellstr(string(row.value(1:end-1))),1,[])]; end
            choices = unique(choices,'stable');
            obj.BindingChoice.Items = choices; obj.BindingChoice.Value = row.text;
            editable = isChoice || (ischar(row.value) && (isempty(row.value) || isrow(row.value))) || ...
                (isstring(row.value) && isscalar(row.value)) || ...
                ((isnumeric(row.value) || islogical(row.value)) && isscalar(row.value) && ...
                (~isinteger(row.value) || abs(double(row.value)) <= flintmax));
            obj.BindingChoice.Enable = obj.onOff(editable); obj.BindingChoice.Tooltip = sprintf('%s · %s · %s',row.param,row.type,row.scope);
            template = obj.configurationTemplate(); node = template.nodes(obj.SelectedStep);
            if ~isempty(obj.RunEditorTemplate)
                obj.BindingScope.Items = {'This Run'}; obj.BindingScope.Value = 'This Run';
                obj.BindingScope.Enable = 'off';
                editable = editable && strcmp(row.scope,'run');
                obj.BindingChoice.Enable = obj.onOff(editable);
            else
                obj.BindingScope.Items = {'Pipeline'};
                if strcmp(row.scope,'run'), obj.BindingScope.Items = {'Pipeline','This Run'}; end
                obj.BindingScope.Value = 'Pipeline'; obj.BindingScope.Enable = 'on';
            end
            if obj.Draft.has(node.id,row.param), obj.BindingScope.Value = 'This Run'; end
            obj.BindingApply.Enable = obj.onOff(editable); obj.BindingReset.Enable = obj.onOff(obj.Draft.has(node.id,row.param));
            obj.ParameterViews.SelectedTab = obj.BindingsTab;
            if ~editable, obj.setStatus('This structured binding cannot be edited here'); end
        end
        function applyBinding(obj)
            if obj.SelectedBinding < 1 || obj.SelectedBinding > numel(obj.BindingRows), return; end
            try
                assert(obj.canConfigureRun(),'detecdivui:BindingRun','This run can no longer be edited.');
                row = obj.BindingRows(obj.SelectedBinding);
                template = obj.configurationTemplate(); node = template.nodes(obj.SelectedStep);
                assert(strcmp(obj.BindingApply.Enable,'on'),'detecdivui:BindingType','Use Edit Module for this structured binding');
                unchanged = strcmp(obj.BindingChoice.Value,row.text);
                hasOverride = obj.Draft.has(node.id,row.param);
                if unchanged && hasOverride == strcmp(obj.BindingScope.Value,'This Run')
                    obj.setStatus('Binding unchanged'); return;
                end
                value = row.value;
                if ~unchanged, value = detecdivui.PipelineBindings.storeValue(obj.BindingChoice.Value); end
                if ~unchanged && strcmp(detecdivui.RunDraft.valueKind(row.value),'choice')
                    selected = value; options = row.value(1:end-1);
                    if isstring(row.value{end}), selected = string(selected); end
                    if ~any(strcmp(string(options),string(selected))), options{end+1} = selected; end
                    value = [reshape(options,1,[]) {selected}];
                end
                if ~unchanged && (isnumeric(row.value) || islogical(row.value))
                    value = jsondecode(char(value));
                    validateattributes(value,{'numeric','logical'},{'scalar','real','finite'});
                    if islogical(row.value), assert(islogical(value),'detecdivui:BindingLogical','Enter true or false.');
                    elseif isinteger(row.value)
                        validateattributes(value,{'numeric'},{'integer','>=',double(intmin(class(row.value))),'<=' ,double(intmax(class(row.value)))});
                    end
                    value = cast(value,class(row.value));
                end
                if strcmp(obj.BindingScope.Value,'This Run')
                    overrides = obj.Draft.Overrides; at = find(strcmp({overrides.id},node.id),1);
                    if isempty(at), overrides(end+1) = struct('id',node.id,'params',struct()); at = numel(overrides); end
                    overrides(at).params.(row.param) = value;
                    obj.Draft.import(obj.Draft.Settings,overrides); obj.invalidate(); obj.showParams(obj.SelectedStep);
                else
                    params = struct(); params.(row.param) = value; obj.modifyDefinition(node.id,params);
                end
                obj.setStatus('Binding updated');
            catch err, obj.setStatus(err.message);
            end
        end
        function resetBinding(obj)
            if obj.SelectedBinding < 1 || obj.SelectedBinding > numel(obj.BindingRows), return; end
            if ~obj.canConfigureRun(), return; end
            template = obj.configurationTemplate(); node = template.nodes(obj.SelectedStep); row = obj.BindingRows(obj.SelectedBinding);
            obj.Draft.reset(node.id,row.param); obj.invalidate(); obj.showParams(obj.SelectedStep);
        end
        function clearStaticParameters(obj)
            obj.StaticParams.CellEditCallback = [];
            obj.StaticParams.ColumnEditable = [false false];
            obj.StaticParams.Data = cell(0,2);
            obj.StaticParams.UserData = {};
        end
        function showStaticParameters(obj,node,keys)
            obj.clearStaticParameters();
            if isempty(keys), return; end
            spec = classifierBinding.parameterSpecFromDefaults(node.params);
            data = cell(numel(keys),2);
            for row = 1:numel(keys)
                key = keys{row};
                at = find(strcmp({spec.param},key),1);
                label = key;
                if ~isempty(at), label = spec(at).label; end
                value = node.params.(key);
                kind = detecdivui.RunDraft.valueKind(value);
                if strcmp(kind,'choice')
                    display = char(string(value{end}));
                elseif strcmp(kind,'logical')
                    display = char(string(value));
                elseif strcmp(kind,'number') || obj.isStaticNumericArray(value)
                    display = jsonencode(value);
                else
                    display = detecdivui.PipelineBindings.valueText(value);
                end
                data(row,:) = {label,display};
            end
            obj.StaticParams.Data = data;
            obj.StaticParams.UserData = keys;
            if ~isempty(obj.RunEditorTemplate), return; end
            obj.StaticParams.ColumnEditable = [false true];
            token = obj.parameterToken(node.id);
            obj.StaticParams.CellEditCallback = @(table,event)obj.editStaticParameter(table,event,token,node.id,keys);
        end
        function editStaticParameter(obj,table,event,token,nodeId,keys)
            if isempty(event.Indices) || event.Indices(2) ~= 2, return; end
            row = event.Indices(1);
            if row < 1 || row > numel(keys), return; end
            try
                assert(obj.SelectedStep > 0 && isempty(obj.selectedRun()), ...
                    'detecdivui:StaticContext','Select a module in a pipeline draft.');
                obj.assertParameterToken(token,nodeId);
                node = obj.Template.nodes(obj.SelectedStep);
                assert(strcmp(node.id,nodeId),'detecdivui:StaticContext','The selected module changed.');
                key = keys{row};
                base = node.params.(key);
                value = obj.parseStaticValue(event.NewData,base);
                table.Data{row,2} = event.PreviousData;
                if isequaln(value,base), return; end
                obj.modifyDefinition(nodeId,struct(key,{value}));
            catch err
                if obj.SelectedStep > 0 && isempty(obj.selectedRun())
                    node = obj.Template.nodes(obj.SelectedStep);
                    [~,activeKeys] = detecdivui.PipelineBindings.describe(node,obj.Template.nodes);
                    obj.showStaticParameters(node,activeKeys);
                end
                obj.setStatus(err.message);
            end
        end
        function token = parameterToken(obj,nodeId)
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            index = find(strcmp({obj.Template.nodes.id},nodeId),1);
            token = struct('template',obj.Template,'project',project,'revision',obj.DefinitionContext,'view',obj.RunPicker.Value, ...
                'node',jsonencode(obj.Template.nodes(index)));
        end
        function assertParameterToken(obj,token,nodeId)
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            index = []; if ~isempty(obj.Template), index = find(strcmp({obj.Template.nodes.id},nodeId),1); end
            assert(isequal(obj.Template,token.template) && isequal(project,token.project) && ...
                strcmp(obj.RunPicker.Value,token.view) && obj.DefinitionContext == token.revision && isscalar(index) && ...
                strcmp(jsonencode(obj.Template.nodes(index)),token.node),'detecdivui:StaticContext', ...
                'The selected module, pipeline or project changed. Select the parameter again.');
        end
        function showClassifierLink(obj,node)
            show = ~isempty(node) && strcmpi(node.type,'classifier');
            if show
                [path,id,linked,show] = obj.classifierReference(node);
            end
            hasBar = ~isempty(obj.ClassifierLinkBar) && isgraphics(obj.ClassifierLinkBar);
            if ~show && ~hasBar, return; end
            grid = obj.ModuleLabel.Parent;
            if ~hasBar
                grid.RowHeight = {28,28,'1x'};
                obj.ParameterViews.Layout.Row = 3;
                obj.ClassifierLinkBar = uigridlayout(grid,[1 3],'Padding',[0 0 0 0], ...
                    'ColumnWidth',{'1x',127,66},'ColumnSpacing',4,'Tag','pipeline-classifier-link');
                obj.ClassifierLinkBar.Layout.Row = 2;
                obj.ClassifierLinkLabel = uilabel(obj.ClassifierLinkBar,'Interpreter','none', ...
                    'Tag','pipeline-classifier-reference');
                obj.LinkClassifierButton = uibutton(obj.ClassifierLinkBar,'Text','Link classifier...', ...
                    'Tag','pipeline-link-classifier','Tooltip','Choose a saved classifier for this module', ...
                    'ButtonPushedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','linkClassifier')});
                obj.UnlinkClassifierButton = uibutton(obj.ClassifierLinkBar,'Text','Unlink', ...
                    'Tag','pipeline-unlink-classifier','Tooltip','Remove the classifier reference from the pipeline', ...
                    'ButtonPushedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','unlinkClassifier')});
            end
            obj.ClassifierLinkBar.Visible = obj.onOff(show);
            height = 0;
            if show, height = 28; end
            grid.RowHeight = {28,height,'1x'};
            if ~show, return; end
            obj.ClassifierLinkLabel.Text = 'No linked classifier';
            obj.ClassifierLinkLabel.Tooltip = '';
            obj.LinkClassifierButton.Text = 'Link classifier...';
            if linked
                obj.ClassifierLinkLabel.Text = ['Classifier: ' id];
                obj.ClassifierLinkLabel.Tooltip = path;
                obj.LinkClassifierButton.Text = 'Change classifier...';
            end
            editable = isempty(obj.selectedRun()) && isempty(obj.Proposal);
            obj.LinkClassifierButton.Enable = obj.onOff(editable);
            obj.UnlinkClassifierButton.Enable = obj.onOff(editable && linked);
        end
        function [path,id,linked,show] = classifierReference(obj,node)
            policy = pipelineClassifierReferencePolicy(node);
            origin = obj.field(node,'origin',struct());
            if ~strcmpi(obj.field(origin,'kind',''),'classifier'), origin = struct(); end
            path = obj.field(node.params,'modulePath','');
            if isempty(path), path = obj.field(node,'modulePath',''); end
            if isempty(path), path = obj.field(origin,'path',''); end
            id = obj.field(node.params,'moduleId','');
            if isempty(id), id = obj.field(node,'moduleId',''); end
            if isempty(id), id = obj.field(origin,'id',''); end
            path = char(string(path)); id = char(string(id));
            linked = policy.hasReference || ~isempty(path);
            if linked && isempty(id)
                [~,id] = fileparts(regexprep(path,'[\\/]+$',''));
                if isempty(id), id = char(string(obj.field(node.params,'moduleVar',''))); end
            end
            % CellposeSAM ships a default model and also accepts fine-tuned classifiers.
            pkg = obj.field(node,'pkg',obj.field(node.params,'pkg',''));
            show = policy.showReference || linked || strcmpi(pkg,'cellposesam');
        end
        function editClassifierLink(obj,file)
            if ~isempty(obj.selectedRun()) || ~isempty(obj.Proposal) || isempty(obj.Template) || ...
                    obj.SelectedStep < 1 || obj.SelectedStep > numel(obj.Template.nodes)
                return;
            end
            node = obj.Template.nodes(obj.SelectedStep);
            if ~strcmpi(node.type,'classifier'), return; end
            token = obj.parameterToken(node.id);
            try
                [folder,~,linked,show] = obj.classifierReference(node);
                if ~show, return; end
                if nargin < 2
                    if isempty(folder) || ~isfolder(folder), folder = pwd; end
                    [name,folder] = uigetfile({'*_classification.mat','Saved classifiers'}, ...
                        'Link classifier',fullfile(folder,'*_classification.mat'));
                    if isequal(name,0), return; end
                    file = fullfile(folder,name);
                end
                if isempty(file) && ~linked, return; end
                link = struct();
                if ~isempty(file)
                    file = detecdivui.RecentClassifiers.normalizePath(file);
                    [folder,name,extension] = fileparts(file);
                    suffix = '_classification';
                    assert(strcmp(extension,'.mat') && endsWith(name,suffix) && numel(name)>numel(suffix) && isfile(file), ...
                        'detecdivui:ClassifierSnapshot','Choose an existing <classifier>_classification.mat snapshot.');
                    activity = obj.Progress.begin('Reading classifier...'); %#ok<NASGU>
                    [classifier,message] = classiLoad(file);
                    assert(isa(classifier,'classi') && isscalar(classifier) && isvalid(classifier), ...
                        'detecdivui:ClassifierSnapshot','Could not load the classifier. %s',char(string(message)));
                    id = name(1:end-numel(suffix));
                    assert(strcmp(char(string(classifier.strid)),id),'detecdivui:ClassifierSnapshot', ...
                        'The snapshot filename must match the saved classifier ID %s.',char(string(classifier.strid)));
                    expected = char(string(obj.field(node,'pkg',obj.field(node.params,'pkg',''))));
                    actual = char(string(classifier.classifierPkg));
                    assert(~isempty(expected) && strcmpi(actual,expected),'detecdivui:ClassifierPackage', ...
                        'This module uses %s. The selected classifier uses %s.',expected,actual);
                    link = struct('modulePath',folder,'moduleId',id);
                end
                obj.assertParameterToken(token,node.id);
                index = obj.SelectedStep;
                assert(index > 0 && index <= numel(obj.Template.nodes) && strcmp(obj.Template.nodes(index).id,node.id) && ...
                    isempty(obj.Proposal),'detecdivui:ClassifierLinkContext','Select the classifier module again.');
                copy = obj.copyTemplate();
                keys = {'modulePath','moduleId','moduleVar'};
                params = copy.nodes(index).params;
                params = rmfield(params,intersect(keys,fieldnames(params)));
                copy.nodes(index).params = obj.overlay(params,link);
                for key = keys
                    if isfield(copy.nodes,key{1}), copy.nodes(index).(key{1}) = []; end
                end
                origin = obj.field(copy.nodes(index),'origin',struct());
                if strcmpi(obj.field(origin,'kind',''),'classifier'), copy.nodes(index).origin = struct(); end
                overrides = obj.Draft.Overrides;
                at = find(strcmp({overrides.id},node.id),1);
                if ~isempty(at)
                    overrides(at).params = rmfield(overrides(at).params,intersect(keys,fieldnames(overrides(at).params)));
                end
                obj.installDefinition(copy,obj.Draft.Settings,overrides,index);
                if isempty(file), obj.setStatus('Classifier link removed');
                else, obj.setStatus(['Linked classifier ' id]); end
            catch err
                obj.setStatus(err.message);
            end
        end
        function modifyDefinition(obj,nodeId,params)
            settings = obj.Draft.Settings; overrides = obj.Draft.Overrides;
            copy = obj.copyTemplate();
            index = find(strcmp({copy.nodes.id},nodeId),1);
            for key = fieldnames(params)'
                name = key{1}; copy.nodes(index).params.(name) = params.(name);
                at = find(strcmp({overrides.id},nodeId),1);
                if ~isempty(at) && isfield(overrides(at).params,name), overrides(at).params = rmfield(overrides(at).params,name); end
            end
            obj.installDefinition(copy,settings,overrides,index);
            obj.setStatus('Pipeline draft updated');
        end
        function applyModuleChoice(obj,token,nodeId,module,status)
            try
                project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
                assert(isequal(obj.Template,token.template) && isequal(project,token.project) && ...
                    obj.DefinitionContext == token.revision && isempty(obj.selectedRun()) && isempty(obj.Proposal), ...
                    'detecdivui:ModuleContext','The pipeline changed. Open the module catalogue again.');

                params = struct();
                entry = module.entrypoints.parameters;
                if ~isempty(entry)
                    if endsWith(entry,'.executionSpec')
                        spec = feval(entry);
                        params = obj.field(spec,'defaults',struct());
                    elseif nargin(entry) == 0
                        params = feval(entry);
                    else
                        params = feval(entry,struct());
                    end
                end
                assert(isstruct(params) && isscalar(params),'detecdivui:ModuleDefaults', ...
                    'Invalid default parameters for %s.',module.name);
                params.pkg = module.pkg;
                type = module.type;
                if strcmp(module.pkg,'customModule'), type = 'custom'; end
                node = struct('id','','name',module.name,'type',type,'pkg',module.pkg, ...
                    'func',module.entrypoint,'params',params,'enabled',true);

                if isempty(obj.Template), obj.newTemplate(); end
                copy = obj.copyTemplate();
                settings = obj.Draft.Settings;
                overrides = obj.Draft.Overrides;
                if isempty(nodeId)
                    ids = {}; if ~isempty(copy.nodes), ids = {copy.nodes.id}; end
                    node.id = matlab.lang.makeUniqueStrings(matlab.lang.makeValidName(module.pkg),ids,namelengthmax);
                    index = numel(copy.nodes)+1;
                    if isfield(settings,'selectedNodes')
                        settings.selectedNodes = union(cellstr(string(settings.selectedNodes)),{node.id},'stable');
                    end
                else
                    index = find(strcmp({copy.nodes.id},nodeId),1);
                    assert(isscalar(index),'detecdivui:ModuleContext','The selected module is no longer available.');
                    node.id = nodeId;
                    node.enabled = obj.field(copy.nodes(index),'enabled',true);
                    if isfield(copy.nodes,'layout'), node.layout = copy.nodes(index).layout; end
                    overrides(strcmp({overrides.id},nodeId)) = [];
                end
                nodes = copy.nodes;
                if isempty(nodes)
                    nodes = node;
                else
                    fields = union(fieldnames(nodes),fieldnames(node),'stable');
                    for key = fields'
                        name = key{1};
                        if ~isfield(nodes,name), [nodes.(name)] = deal([]); end
                        if ~isfield(node,name), node.(name) = []; end
                    end
                    nodes(index) = orderfields(node,fieldnames(nodes));
                end
                copy.nodes = pipelineNormalizeNodes(nodes,'persist');
                obj.installDefinition(copy,settings,overrides,index);
                obj.openSettings('Module');
                delete(obj.ModulePicker);
                obj.setStatus([module.name ' · pipeline draft updated']);
            catch err
                if isgraphics(status), status.Text = err.message; status.Tooltip = err.message; end
            end
        end
        function copy = copyTemplate(obj)
            copy = pipeline();
            for key = properties(obj.Template)'
                copy.(key{1}) = obj.Template.(key{1});
            end
        end
        function installDefinition(obj,copy,settings,overrides,index)
            current = find(cellfun(@(p)isequal(p,obj.Template),obj.Templates),1);
            obj.Templates{current} = copy;
            obj.Template = copy;
            obj.DefinitionContext = obj.DefinitionContext+1;
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            obj.Draft.select(project,copy);
            obj.Draft.import(settings,overrides);
            scope = obj.Scope.Value;
            obj.refresh();
            obj.Scope.Value = scope;
            obj.selectCompactView('pipeline');
            obj.showParams(index);
        end
        function refreshRuns(obj)
            obj.repairCompactViews();
            selected = obj.RunPicker.Value;
            obj.RunObjects = []; obj.Runs.Data = cell(0,2); obj.Inspect.Enable = 'off';
            obj.RunPicker.ItemsData = {}; obj.RunPicker.Items = {'Draft'}; obj.RunPicker.ItemsData = {'draft'};
            obj.RunPicker.Value = 'draft'; obj.RunState.Text = 'Draft';
            obj.Inspect.UserData = [];
            obj.MoreRun.Enable = 'off'; obj.LastRunReview = struct();
            obj.RunReviews = {};
            obj.RunSummary.Data = cell(0,2); obj.RunNodes.Data = cell(0,3); obj.RunIssues.Data = cell(0,1);
            obj.RunGraph.show(struct([]),struct([]),0);
            obj.UseRunPipeline.Enable = 'off';
            if isgraphics(obj.CompactRuns), obj.CompactRuns.Data = cell(0,4); obj.CompactRunsTab.Title = 'Runs'; end
            if isempty(obj.Session) || isempty(obj.Session.Project)
                obj.RunsProject = []; obj.updateViewIdentity(); return;
            end
            changed = ~isequal(obj.RunsProject,obj.Session.Project); obj.RunsProject = obj.Session.Project;
            if changed, selected = 'draft'; end
            runs = detecdivui.ProjectRuns.cached(obj.Session.Project);
            runs = runs(isvalid(runs)); obj.RunObjects = runs;
            obj.RunReviews = cell(size(runs));
            data = cell(numel(runs),2);
            for k = 1:numel(runs), data(k,:) = {runs(k).runId,runs(k).status}; end
            obj.Runs.Data = data;
            history = cell(numel(runs),4);
            for k = 1:numel(runs), history(k,:) = {runs(k).runId,runs(k).status,detecdivui.ProjectRuns.pipelineName(runs(k)),runs(k).updatedAt}; end
            if isgraphics(obj.CompactRuns)
                obj.CompactRuns.Data = history; obj.CompactRunsTab.Title = sprintf('Runs (%d)',numel(runs));
            end
            if ~isempty(runs)
                obj.RunPicker.ItemsData = {}; obj.RunPicker.Items = [{'Draft'} {runs.runId}];
                obj.RunPicker.ItemsData = [{'draft'} {runs.runId}];
                if any(strcmp(obj.RunPicker.ItemsData,selected))
                    obj.RunPicker.Value = selected; obj.selectCompactRun();
                end
            end
            if strcmp(obj.RunPicker.Value,'draft') && ~isempty(obj.RunEditorTemplate)
                obj.selectCompactRun();
            end
            obj.updateViewIdentity();
        end
        function clearModuleSelection(obj)
            obj.SelectedStep = 0;
            obj.ModuleLabel.Text = 'Select a module'; obj.ModuleLabel.Tooltip = '';
            obj.showClassifierLink([]);
            obj.clearStaticParameters();
            obj.BindingTable.Data = cell(0,4); obj.BindingTable.UserData = struct([]);
            obj.BindingRows = struct([]); obj.SelectedBinding = 0;
            obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off';
        end
        function selectRun(obj,event)
            if isempty(event.Indices), return; end
            obj.clearModuleSelection();
            obj.Inspect.UserData = event.Indices(1,1); obj.Inspect.Enable = 'on';
            obj.UseRunPipeline.Enable = 'on';
            obj.RunPicker.Value = obj.RunObjects(obj.Inspect.UserData).runId;
            obj.EditingDraft = false;
            obj.Checks.Data = cell(0,2);
            run = obj.RunObjects(obj.Inspect.UserData);
            obj.RunEditorTemplate = [];
            if strcmp(run.status,'new') && isfield(run.ctx,'pipelineSpec') && isstruct(run.ctx.pipelineSpec) && ...
                    isscalar(run.ctx.pipelineSpec) && isfield(run.ctx.pipelineSpec,'nodes')
                try
                    obj.RunEditorTemplate = obj.templateForRun(run,true);
                catch err
                    obj.setStatus(err.message);
                end
            end
            if ~isempty(obj.RunEditorTemplate)
                obj.Draft.select(obj.RunsProject,obj.RunEditorTemplate);
                if isempty(fieldnames(obj.Draft.Settings))
                    settings = detecdivui.RunSetup.fromRun(run); settings.runId = run.runId;
                    execution = obj.field(run.ctx,'run',struct());
                    obj.Draft.import(settings,obj.field(execution,'nodeParams',struct('id',{},'params',{})));
                end
                obj.LastRunReview = struct();
                obj.loadSettings();
                obj.showRunGraph(run,struct());
                obj.updateGraph(); obj.refreshLibrary(); obj.selectDetailTab(obj.RunTab);
                return;
            end
            obj.Draft.select(obj.RunsProject,obj.Template); obj.loadSettings();
            obj.updateViewIdentity(); obj.refreshLibrary(); obj.selectDetailTab(obj.RunTab);
            if ~isempty(obj.RunReviews{obj.Inspect.UserData})
                obj.MoreRun.Enable = 'on'; obj.showRunReview(obj.RunReviews{obj.Inspect.UserData}); return;
            end
            obj.MoreRun.Enable = 'on'; obj.LastRunReview = struct();
            obj.RunNodes.Data = cell(0,3); obj.RunIssues.Data = cell(0,1);
            obj.RunPicker.Tooltip = [run.runId ' · ' detecdivui.ProjectRuns.pipelineName(run)];
            obj.RunState.Text = run.status;
            obj.showRunGraph(run,struct());
            obj.RunSummary.Data = {'Run',run.runId;'Status',run.status;'Created',run.createdAt; ...
                'Updated',run.updatedAt;'Pipeline',detecdivui.ProjectRuns.pipelineName(run); ...
                'Pipeline source',run.templatePath;'Folder',run.path};
        end
        function showRunReview(obj,review)
            obj.LastRunReview = review;
            obj.RunSummary.Data = {'Run',review.runId;'Status',review.status; ...
                'Started',review.summary.startedAt;'Updated',review.summary.lastEventAt; ...
                'Completed steps',review.summary.doneNodes;'Failed steps',review.summary.failedNodes; ...
                'Folder',review.runPath};
            data = cell(numel(review.nodes),3);
            for k = 1:numel(review.nodes)
                data(k,:) = {review.nodes(k).nodeId,review.nodes(k).status,review.nodes(k).durationSec};
            end
            obj.RunNodes.Data = data; obj.RunIssues.Data = reshape(review.issues,[],1);
            obj.Checks.Data = [repmat({'Issue'},numel(review.issues),1) reshape(review.issues,[],1)];
            obj.showRunGraph(obj.RunObjects(obj.Inspect.UserData),review);
        end
        function status = outcome(obj,run)
            status = run.status;
            if isempty(obj.RunObjects) || ~ismember(status,{'done','failed','canceled','cancelled'}), return; end
            index = find(strcmp({obj.RunObjects.runId},run.runId),1);
            if ~isempty(index) && index <= numel(obj.RunReviews) && ~isempty(obj.RunReviews{index})
                status = obj.RunReviews{index}.status;
            end
        end
        function showRunGraph(obj,run,review,selected)
            if nargin < 4, selected = 0; end
            nodes = struct([]); edges = struct([]);
            if isfield(run.ctx,'pipelineSpec') && isfield(run.ctx.pipelineSpec,'nodes')
                nodes = run.ctx.pipelineSpec.nodes;
                if isfield(run.ctx.pipelineSpec,'edges'), edges = run.ctx.pipelineSpec.edges; end
            elseif isfield(review,'nodes')
                for k = 1:numel(review.nodes)
                    nodes(k).id = review.nodes(k).nodeId; nodes(k).name = review.nodes(k).nodeId; nodes(k).type = '';
                end
            end
            included = true(1,numel(nodes)); statuses = repmat({''},1,numel(nodes));
            if ~isempty(nodes) && isfield(run.ctx,'run') && isfield(run.ctx.run,'selectedNodes') && ~isempty(run.ctx.run.selectedNodes)
                included = ismember(string({nodes.id}),string(run.ctx.run.selectedNodes));
            end
            if isfield(review,'nodes')
                for k = 1:numel(nodes)
                    index = find(strcmp({review.nodes.nodeId},nodes(k).id),1);
                    if ~isempty(index), statuses{k} = review.nodes(index).status; end
                end
            end
            obj.RunGraph.show(nodes,edges,0,included,statuses);
            if ~obj.canConfigureRun()
                obj.CompactGraph.OnToggle = [];
                obj.CompactGraph.EditableModules = false;
                obj.CompactGraph.show(nodes,edges,selected,included,statuses);
                status = run.status; if isfield(review,'status'), status = review.status; end
                obj.RunState.Text = char(string(status));
                obj.updateViewIdentity();
            end
        end
        function selectSavedStep(obj,index)
            run = obj.selectedRun();
            nodes = obj.CompactGraph.Model.nodes;
            if isempty(run) || index < 1 || index > numel(nodes), return; end
            obj.showRunGraph(run,obj.LastRunReview,index);
            node = nodes(index);
            row = find(strcmp(obj.RunNodes.Data(:,1),node.id),1);
            if ~isempty(row), obj.RunNodes.Selection = [row 1]; end
            obj.setStatus(char(string(obj.field(node,'name',node.id))));
        end
        function updateViewIdentity(obj)
            if ~isgraphics(obj.ViewName), return; end
            run = obj.selectedRun();
            obj.syncDetailTabs(run);
            ready = ~isempty(obj.Template) || ~isempty(run);
            hasProject = ~isempty(obj.Session) && ~isempty(obj.Session.Project);
            editable = obj.canConfigureRun();
            hasDefinition = ~isempty(obj.configurationTemplate());
            canSave = editable && hasDefinition && hasProject;
            obj.RunOptions.Visible = obj.onOff(editable);
            obj.RunDetails.Visible = obj.onOff(~editable);
            obj.BackToDraft.Visible = obj.onOff(~isempty(run));
            obj.Setup.Controls.runId.Editable = obj.onOff(isempty(run));
            obj.Save.Enable = obj.onOff(isempty(run) && ~isempty(obj.Template));
            width = 0; if ~isempty(run), width = 78; end
            if obj.ViewName.Parent.ColumnWidth{2} ~= width, obj.ViewName.Parent.ColumnWidth{2} = width; end
            obj.LaunchButton.Enable = obj.onOff(canSave && ~obj.Busy);
            obj.LaunchButton.Tooltip = 'Validate, save and start this run';
            obj.Validate.Enable = obj.onOff(editable && hasDefinition && ~obj.Busy);
            obj.DryRun.Enable = obj.Validate.Enable;
            define = findall(obj.ChecksTab,'Tag','pipeline-define-rois');
            define.Enable = obj.onOff(isempty(run) && hasProject);
            obj.SettingsButton.Enable = obj.onOff(ready);
            obj.NewRun.Enable = obj.onOff(ready && hasProject);
            obj.SaveRun.Enable = obj.onOff(canSave);
            menu = findall(obj.ViewName.ContextMenu,'Tag','pipeline-use-run-menu');
            menu.Enable = obj.onOff(~isempty(run));
            if isempty(run)
                name = 'Pipeline'; if ~isempty(obj.Template), name = char(string(obj.Template.strid)); end
                id = strtrim(obj.Setup.Controls.runId.Value);
                suggested = obj.field(obj.Draft.Settings,'suggestedRunId','');
                if isempty(id), id = suggested; end
                if obj.EditingDraft && ~isempty(obj.Template) && ~isempty(id), name = [name ' - ' id]; end
                obj.ViewName.Text = name; obj.ViewName.Tooltip = name;
                obj.Setup.Controls.runId.Placeholder = 'Automatic';
                if ~isempty(suggested), obj.Setup.Controls.runId.Placeholder = suggested; end
                obj.SettingsButton.Tooltip = 'Edit the selected pipeline draft and run settings';
            else
                name = detecdivui.ProjectRuns.pipelineName(run);
                obj.ViewName.Text = [run.runId ' · ' name];
                obj.SettingsButton.Tooltip = 'Review the selected saved run';
                if editable
                    obj.ViewName.Text = [name ' - ' run.runId];
                    obj.SettingsButton.Tooltip = 'Edit the selected saved run';
                end
                obj.ViewName.Tooltip = ['Saved run · ' obj.ViewName.Text ' · ' char(string(obj.Session.Project.io.file))];
            end
            if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                obj.NewRun.Tooltip = ['New run for ' char(string(obj.Session.Project.io.file))];
            end
        end
        function syncDetailTabs(obj,run)
            visible = obj.StepsTab;
            if isempty(run)
                if obj.EditingDraft && ~isempty(obj.Template)
                    visible = [obj.RunTab obj.StepsTab obj.ChecksTab obj.Monitor.Tab];
                end
            elseif obj.canConfigureRun()
                visible = [obj.RunTab obj.StepsTab obj.ChecksTab obj.Monitor.Tab];
            else
                visible = obj.RunTab;
                status = regexprep(lower(char(string(run.status))),'^hub_','');
                if ismember(status,{'submitting','submitted','pending','queued','running','starting','canceling','cancelling'})
                    visible = [visible obj.Monitor.Tab];
                end
            end
            if isequal(obj.Tabs.Children(:),visible(:)), return; end
            % UITab has no Visible property. Park the tabs without discarding their controls.
            if ~isgraphics(obj.HiddenDetailTabs,'uitabgroup')
                obj.HiddenDetailTabs = uitabgroup(obj.Tabs.Parent,'Visible','off','Tag','pipeline-hidden-detail-tabs');
                obj.HiddenDetailTabs.Layout.Row = obj.Tabs.Layout.Row;
                obj.HiddenDetailTabs.Layout.Column = obj.Tabs.Layout.Column;
            end
            for tab = visible
                if ~isequal(tab.Parent,obj.Tabs), tab.Parent = obj.Tabs; end
            end
            selected = obj.Tabs.SelectedTab;
            if isempty(selected) || ~any(visible == selected), obj.selectDetailTab(visible(1)); end
            for tab = reshape(obj.Tabs.Children,1,[])
                if ~any(visible == tab), tab.Parent = obj.HiddenDetailTabs; end
            end
            obj.Tabs.Children = visible(:);
        end
        function selectDetailTab(obj,tab)
            if isgraphics(tab,'uitab') && isequal(tab.Parent,obj.Tabs)
                obj.Tabs.SelectedTab = tab;
            end
        end
        function inspectRun(obj)
            index = obj.Inspect.UserData;
            if isempty(index), return; end
            activity = obj.Progress.begin('Opening run inspector...'); %#ok<NASGU>
            try
                pipelineRunInspector(obj.RunObjects(index),obj.Session.Project);
            catch err
                obj.setStatus(err.message);
            end
        end
        function invalidate(obj)
            obj.LastReport = struct(); obj.LastOK = false;
            obj.Checks.Data = cell(0,2); obj.setStatus('Ready');
            if isequal(obj.Tabs.SelectedTab,obj.ChecksTab), obj.selectDetailTab(obj.StepsTab); end
        end
        function run = selectedRun(obj)
            run = [];
            if strcmp(obj.RunPicker.Value,'draft') || isempty(obj.RunObjects), return; end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if ~isempty(index) && isvalid(obj.RunObjects(index)), run = obj.RunObjects(index); end
        end
        function allowed = canConfigureRun(obj)
            run = obj.selectedRun();
            allowed = isempty(run) || (~isempty(obj.RunEditorTemplate) && strcmp(run.status,'new'));
        end
        function template = configurationTemplate(obj)
            template = obj.Template;
            if ~isempty(obj.RunEditorTemplate) && ~isempty(obj.selectedRun()), template = obj.RunEditorTemplate; end
        end
        function template = templateForRun(obj,run,editor)
            if nargin < 3, editor = false; end
            signature = '';
            if isfield(run.ctx,'pipelineSpec'), signature = jsonencode(run.ctx.pipelineSpec); end
            for k = 1:numel(obj.RunTemplates)
                record = obj.RunTemplates(k);
                if isequal(record.project,obj.Session.Project) && isequal(record.run,run) && ...
                        record.editor == editor && isvalid(record.template) && strcmp(record.signature,signature)
                    template = record.template; return;
                end
            end
            template = detecdivui.ProjectRuns.snapshot(run);
            obj.RunTemplates(end+1) = struct('project',obj.Session.Project,'run',run, ...
                'template',template,'signature',signature,'editor',editor);
        end
        function endCheck(obj)
            obj.Busy = false; obj.updateViewIdentity();
        end
        function setStatus(obj,message)
            obj.Status.Text = message; obj.Status.Tooltip = message;
            detecdivui.Callback.call(obj.OnStatus,message);
        end
        function draftNotice(obj)
            if obj.Draft.takeDiscarded() > 0, obj.setStatus('Run settings reset after template changes'); end
        end
    end
    methods (Static, Access = private)
        function yes = isStaticNumericArray(value)
            yes = isnumeric(value) && isreal(value) && ismatrix(value) && all(isfinite(value(:))) && ...
                (~isinteger(value) || all(abs(double(value(:))) <= flintmax));
        end
        function value = parseStaticValue(input,base)
            text = char(string(input));
            kind = detecdivui.RunDraft.valueKind(base);
            if ischar(base) && isempty(base), kind = 'text'; end
            switch kind
                case 'text'
                    value = text;
                    if isstring(base), value = string(text); end
                case 'choice'
                    options = string(base(1:end-1));
                    assert(any(strcmp(options,text)),'detecdivui:StaticChoice', ...
                        'Choose one of %s.',char(join(options,', ')));
                    value = base;
                    if isstring(base{end}), text = string(text); end
                    value{end} = text;
                case 'logical'
                    text = strtrim(text);
                    assert(any(strcmpi(text,{'true','false'})), ...
                        'detecdivui:StaticLogical','Enter true or false.');
                    value = strcmpi(text,'true');
                otherwise
                    assert(detecdivui.PipelineWidget.isStaticNumericArray(base), ...
                        'detecdivui:StaticType','This structured value is read-only.');
                    if isscalar(base)
                        value = str2double(text);
                        validateattributes(value,{'numeric'},{'scalar','real','finite'});
                    else
                        value = jsondecode(text);
                        validateattributes(value,{'numeric'},{'2d','real','finite'});
                        if isempty(value) && isempty(base), value = base; return; end
                        if isrow(base) && isvector(value), value = reshape(value,1,[]); end
                    end
                    if isinteger(base)
                        validateattributes(value,{'numeric'},{'integer','>=',max(-flintmax,double(intmin(class(base)))), ...
                            '<=',min(flintmax,double(intmax(class(base))))});
                    end
                    value = cast(value,class(base));
                    assert(all(isfinite(value(:))),'detecdivui:StaticNumber','The value is outside the supported range.');
            end
        end
        function name = pipelineFileLabel(path)
            [folder,name,extension] = fileparts(char(path));
            if strcmpi([name extension],'pipeline.json'), [~,name] = fileparts(folder);
            else, name = [name extension]; end
        end
        function name = disambiguateLibraryName(name,path)
            folder = fileparts(char(path)); [parent,leaf] = fileparts(folder); [~,label] = fileparts(parent);
            if isempty(label), label = leaf; end
            name = sprintf('%s (%s)',name,label);
        end
        function matches = matchesRawSource(project,position,raw)
            matches = false;
            if isempty(raw) || position < 1 || position > numel(project.fov), return; end
            root = regexprep(strrep(char(string(raw)),'\','/'),'/+$','');
            paths = cellstr(string(project.fov(position).srcpath));
            for k = 1:numel(paths)
                path = regexprep(strrep(paths{k},'\','/'),'/+$','');
                if strcmpi(path,root) || startsWith(lower(path),[lower(root) '/']), matches = true; return; end
            end
        end
        function settings = freshPlanSettings(settings)
            settings.runId = '';
            if ~isfield(settings,'extraContext'), return; end
            extra = settings.extraContext;
            invocation = {'runId','path','runPath','eventLogPath','cancelTokenPath','progressJsonPath','jobId','hubJobId','job'};
            for key = {'run','io','store','hub'}
                name = key{1};
                if isfield(extra,name) && isstruct(extra.(name))
                    extra.(name) = rmfield(extra.(name),intersect(fieldnames(extra.(name)),invocation));
                end
            end
            extra = rmfield(extra,intersect(fieldnames(extra),{'runId','cancel','progress','progressDlg','progressCallback'}));
            settings.extraContext = extra;
        end
        function value = overlay(value,fields)
            for key = fieldnames(fields)', value.(key{1}) = fields.(key{1}); end
        end
        function value = field(item,name,default)
            value = default;
            if isstruct(item) && isfield(item,name), value = item.(name); end
        end
        function value = onOff(condition)
            if condition, value = 'on'; else, value = 'off'; end
        end
    end
end
