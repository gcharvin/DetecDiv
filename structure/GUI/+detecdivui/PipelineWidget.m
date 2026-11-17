classdef PipelineWidget < handle
    % Dockable pipeline frontend. Contracts, validation and editors stay shared.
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
        SettingsFigure
        CompactGraph
        AdvancedEditor = []
        Proposal = []
        Planner = []
        PlanHistory = struct('project',{},'event',{})
        RecentPipelines
    end
    properties
        OnStatus = []
        OnChanged = []
        OnDefineROIs = []
        OnProjectUpdated = []
        OnTemplateOpened = []
    end
    properties (Access = private)
        Session
        Selector
        Target
        Scope
        Steps
        Params
        SelectedStep = 0
        ModuleLabel
        EditModuleButton
        ChangeTypeButton
        ParamKeys = {}
        ParamSpecs
        SelectedParam = 0
        ValueText
        ValueNumber
        ValueLogical
        ValueChoice
        ApplyParam
        ResetParam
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
        Syncing = false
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
        RunTemplates = struct('project',{},'run',{},'template',{},'signature',{})
        DefinitionEditor = false
        DefinitionTemplate = []
        LibraryTab
        LibraryTable
        LibraryRows = {}
        HistoryTable
        HistoryRows = []
        HistoryPanel
        BrowserGrid
        RunOptions
        RunDetails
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
        RunParametersTab
        StaticButton
        StaticDialog = []
    end
    methods
        function obj = PipelineWidget(parent,recentFile)
            if nargin < 2, recentFile = fullfile(prefdir,'recentPipelines.mat'); end
            obj.RecentPipelines = detecdivui.RecentPipelines(recentFile);
            obj.Draft = detecdivui.RunDraft();
            obj.SettingsFigure = ancestor(parent,'figure');
            compact = uigridlayout(parent,[2 1],'Tag','pipeline-workspace');
            compact.Padding = [8 6 8 6]; compact.RowHeight = {'1x',24};
            workspace = uipanel(compact,'BorderType','none');
            columns = uigridlayout(workspace,[1 2]); columns.Padding = [0 0 0 0];
            columns.ColumnWidth = {285,285}; columns.Scrollable = 'on';

            left = uigridlayout(columns,[5 1]); left.Padding = [0 0 0 0];
            left.RowHeight = {138,0,22,'1x',28}; obj.BrowserGrid = left;
            obj.LibraryPanel = uipanel(left,'BorderType','none','Tag','pipeline-library-panel');
            obj.HistoryPanel = uipanel(left,'Title','Runs','Tag','pipeline-history-panel','Visible','off');
            history = uigridlayout(obj.HistoryPanel,[1 1],'Padding',[0 0 0 0]);
            obj.HistoryTable = uitable(history,'Data',cell(0,3),'RowName',{}, ...
                'ColumnName',{'Run','Updated','Outcome'},'ColumnWidth',{'auto',112,72}, ...
                'SelectionType','row','Multiselect','off', ...
                'Tag','pipeline-history','CellSelectionCallback',@(~,event)obj.selectHistory(event));
            header = uigridlayout(left,[1 2],'Padding',[0 0 0 0],'ColumnSpacing',4);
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
            obj.GraphPanel = uipanel(left,'BorderType','none','Tag','pipeline-graph-panel');
            obj.CompactGraph = detecdivui.PipelineGraph(obj.GraphPanel,'pipeline-compact-graph');
            obj.CompactGraph.OnSelect = detecdivui.Callback(obj,'widgetEvent','openStep');
            obj.CompactGraph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.createLibrary();
            leftActions = uigridlayout(left,[1 3],'Padding',[0 0 0 0],'ColumnSpacing',4);
            root = uigridlayout(columns,[2 1]); root.Padding = [0 0 0 0];
            root.RowHeight = {'1x',28};
            workspace.SizeChangedFcn = @(panel,~)obj.resizeWorkspace(panel,columns,root);
            obj.resizeWorkspace(workspace,columns,root);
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
            uibutton(actions,'Text','Editor...','Tag','pipeline-editor', ...
                'Tooltip','Open the existing advanced pipeline editor and run configuration', ...
                'ButtonPushedFcn',@(~,~)obj.openEditor());
            obj.Target = uilabel(legacy,'Text','—','Interpreter','none','Tag','pipeline-target');
            obj.Scope = uidropdown(legacy,'Items',{'Current FOV','Current ROI','Whole project','Run selection'}, ...
                'Enable','off','Tag','pipeline-scope','Tooltip','Target used for validation and dry run', ...
                'ValueChangedFcn',@(~,~)obj.invalidate());
            obj.Tabs = uitabgroup(root);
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
            stepsGrid = uigridlayout(obj.StepsTab,[3 1],'Padding',[4 4 4 4]);
            stepsGrid.RowHeight = {56,'1x',28};
            obj.Graph = detecdivui.PipelineGraph(hidden,'pipeline-graph');
            obj.Graph.OnSelect = detecdivui.Callback(obj,'widgetEvent','select');
            obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.Steps = uitable(legacy,'Data',cell(0,3),'Tag','pipeline-steps', ...
                'CellSelectionCallback',@(~,event)obj.selectStep(event));
            moduleActions = uigridlayout(stepsGrid,[2 3]); moduleActions.Padding = [0 0 0 0];
            moduleActions.ColumnWidth = {'1x','1x','1x'};
            moduleActions.RowHeight = {22,28};
            obj.ModuleLabel = uilabel(moduleActions,'Text','—','Interpreter','none','Tag','pipeline-selected-module');
            obj.ModuleLabel.Layout.Column = [1 3];
            obj.StaticButton = uibutton(moduleActions,'Text','Static...' ,'Enable','off', ...
                'Tag','pipeline-static-parameters','ButtonPushedFcn',@(~,~)obj.openStaticParameters());
            obj.EditModuleButton = uibutton(moduleActions,'Text','Edit...' ,'Enable','off', ...
                'Tag','pipeline-edit-module','Tooltip','Edit the selected module in Pipeline Designer', ...
                'ButtonPushedFcn',@(~,~)obj.editModule());
            obj.ChangeTypeButton = uibutton(moduleActions,'Text','Change Type...','Enable','off', ...
                'Tag','pipeline-change-type','Tooltip','Replace the selected module using the existing module catalogue', ...
                'ButtonPushedFcn',@(~,~)obj.editModule('',true));
            obj.ParameterViews = uitabgroup(stepsGrid,'Tag','pipeline-parameter-views');
            obj.ParameterViews.Layout.Row = 2;
            obj.BindingsTab = uitab(obj.ParameterViews,'Title','Parameter Bindings','Tag','pipeline-bindings-tab');
            obj.RunParametersTab = uitab(obj.ParameterViews,'Title','Run Parameters','Tag','pipeline-run-parameters-tab');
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
            runParams = uigridlayout(obj.RunParametersTab,[2 1]); runParams.Padding = [4 4 4 4];
            runParams.RowHeight = {'1x',28};
            obj.Params = uitable(runParams,'Data',cell(0,3),'RowName',{}, ...
                'ColumnName',{'Parameter','Value','Scope'},'ColumnWidth',{'auto','auto',65}, ...
                'Tag','pipeline-parameters','Tooltip','Select a run parameter to edit; * marks a run override', ...
                'CellSelectionCallback',@(~,event)obj.selectParam(event));
            edit = uigridlayout(runParams,[1 3]); edit.Padding = [0 0 0 0];
            edit.ColumnWidth = {'1x',48,48};
            input = uigridlayout(edit,[1 1]); input.Padding = [0 0 0 0];
            obj.ValueText = uieditfield(input,'text','Enable','off','Tag','pipeline-value-text', ...
                'Placeholder','Select a run parameter');
            obj.ValueNumber = uieditfield(input,'numeric','Visible','off','Tag','pipeline-value-number');
            obj.ValueLogical = uicheckbox(input,'Text','','Visible','off','Tag','pipeline-value-logical');
            obj.ValueChoice = uidropdown(input,'Items',{'—'},'Visible','off','Tag','pipeline-value-choice');
            for item = {obj.ValueText,obj.ValueNumber,obj.ValueLogical,obj.ValueChoice}
                control = item{1}; control.Layout.Row = 1; control.Layout.Column = 1;
            end
            input.RowHeight = {'1x'}; input.ColumnWidth = {'1x'};
            obj.ApplyParam = uibutton(edit,'Text','Apply','Enable','off','Tag','pipeline-apply-param', ...
                'Tooltip','Apply this value to the run draft without changing the template', ...
                'ButtonPushedFcn',@(~,~)obj.applyParameter());
            obj.ResetParam = uibutton(edit,'Text','Reset','Enable','off','Tag','pipeline-reset-param', ...
                'Tooltip','Use the template value for this run parameter', ...
                'ButtonPushedFcn',@(~,~)obj.resetParameter());
            checks = uigridlayout(stepsGrid,[1 2]); checks.Padding = [0 0 0 0];
            checks.Layout.Row = 3;
            checks.ColumnWidth = {'1x','1x'};
            obj.Validate = uibutton(checks,'Text','Validate','Enable','off','Tag','pipeline-validate', ...
                'Tooltip','Validate template contracts against the selected target', ...
                'ButtonPushedFcn',@(~,~)obj.check('validate'));
            obj.DryRun = uibutton(checks,'Text','Dry Run','Enable','off','Tag','pipeline-dry-run', ...
                'Tooltip','Resolve bindings and check prerequisites without executing steps', ...
                'ButtonPushedFcn',@(~,~)obj.check('dry'));
            obj.ChecksTab = uitab(obj.Tabs,'Title','Checks');
            checksGrid = uigridlayout(obj.ChecksTab,[2 1],'Padding',[4 4 4 4]);
            checksGrid.RowHeight = {'1x',28};
            obj.Checks = uitable(checksGrid,'Data',cell(0,2),'RowName',{}, ...
                'ColumnName',{'Level','Message'},'ColumnWidth',{65,'auto'},'Tag','pipeline-checks');
            checks.Parent = checksGrid; checks.Layout.Row = 2;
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
            obj.RunState = uilabel(legacy,'Text','Draft','Tag','pipeline-run-state','Interpreter','none');
            obj.NewRun.Parent = leftActions; obj.NewRun.Layout.Row = 1; obj.NewRun.Layout.Column = 1;
            uibutton(leftActions,'Text','Plan...','Tag','pipeline-plan', ...
                'ButtonPushedFcn',@(~,~)obj.openPlanner());
            uibutton(leftActions,'Text','Refresh','Tag','pipeline-refresh', ...
                'ButtonPushedFcn',@(~,~)obj.refreshSelectedRun());
            footer = uigridlayout(root,[1 3],'Padding',[0 0 0 0],'ColumnSpacing',4);
            obj.SettingsButton = uibutton(footer,'Text','Run Settings','Enable','off', ...
                'Tag','pipeline-settings','ButtonPushedFcn',@(~,~)obj.openSettings('Run'));
            obj.Save.Parent = footer; obj.Save.Layout.Row = 1; obj.Save.Layout.Column = 2;
            advanced = findall(hidden,'Tag','pipeline-editor');
            advanced.Parent = footer; advanced.Layout.Row = 1; advanced.Layout.Column = 3; advanced.Text = 'Advanced...';
            obj.Status = uilabel(compact,'Text','Ready','Interpreter','none','Tag','pipeline-status');
            obj.Progress = detecdivui.Progress(compact,obj.Status,'pipeline-progress');
            obj.FollowTimer = timer('ExecutionMode','fixedSpacing','Period',1.5,'BusyMode','drop', ...
                'Tag','DetecDivPipelineFollow','TimerFcn', ...
                {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','follow')});
            start(obj.FollowTimer);
            obj.refreshLibrary();
        end
        function openSettings(obj,page)
            if nargin < 2, page = 'Run'; end
            if ~obj.syncAdvanced(), return; end
            if strcmp(page,'Steps'), page = 'Module'; end
            if strcmp(page,'Runs'), page = 'Run'; end
            tabs = obj.Tabs.Children;
            index = find(strcmp({tabs.Title},page),1);
            if ~isempty(index), obj.Tabs.SelectedTab = tabs(index); end
        end
        function openPlanner(obj,intent)
            if nargin<2, intent = ''; end
            try
                assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor), ...
                    'detecdivui:PlannerEditor','Close the advanced editor before proposing a workflow change.');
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
            assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor), ...
                'detecdivui:PlannerEditor','Close the advanced editor and refresh the proposal.');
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
            assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor), ...
                'detecdivui:PlannerEditor','Close the advanced editor and refresh the proposal.');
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
            if ~isempty(obj.StaticDialog) && isvalid(obj.StaticDialog), delete(obj.StaticDialog); end
            if ~isempty(obj.Planner) && isvalid(obj.Planner), delete(obj.Planner); end
            if isgraphics(obj.PlanHistoryFigure), delete(obj.PlanHistoryFigure); end
            if ~isempty(obj.FollowTimer) && isvalid(obj.FollowTimer), stop(obj.FollowTimer); delete(obj.FollowTimer); end
            if ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                editor = obj.AdvancedEditor; editor.clearViewerBridge();
                if ~editor.viewerHasActiveRun(), delete(editor); end
            end
        end
        function rebindCallbacks(obj)
            obj.repairCompactViews();
            obj.Setup.OnChanged = detecdivui.Callback(obj,'widgetEvent','settings');
            obj.Graph.OnSelect = detecdivui.Callback(obj,'widgetEvent','select');
            obj.Graph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
            obj.CompactGraph.OnSelect = detecdivui.Callback(obj,'widgetEvent','openStep');
            status = detecdivui.Callback(obj,'widgetEvent','graphStatus');
            obj.Graph.OnStatus = status; obj.CompactGraph.OnStatus = status; obj.RunGraph.OnStatus = status;
            for name = {'Graph','CompactGraph','RunGraph'}
                graph = obj.(name{1});
                graph.OnEdit = detecdivui.Callback(obj,'widgetEvent','editModule',name{1});
                graph.OnChangeType = detecdivui.Callback(obj,'widgetEvent','changeType',name{1});
            end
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
                case 'advanced', obj.acceptAdvanced(varargin{:});
                case 'roiDefinition', obj.acceptRoiDefinition(varargin{:});
                case 'editorROIs', result = obj.requestEditorROIs(varargin{:});
                case 'editorROIResult', obj.acceptEditorROIs(varargin{:});
                case 'follow', obj.followRun();
                case 'graphStatus', obj.setStatus(varargin{1});
                case 'graphView', obj.selectCompactView('pipeline');
                case 'library', obj.showLibrary();
                case 'librarySelect', obj.selectLibraryItem(varargin{:});
                case 'libraryOpen', obj.openLibrarySelection();
                case 'libraryCopy', obj.copyLibraryPath();
                case 'libraryClear', obj.clearRecentPipelines();
                case 'editModule', obj.editGraphModule(varargin{:},false);
                case 'changeType', obj.editGraphModule(varargin{:},true);
                case 'static', obj.openStaticParameters(varargin{:});
                otherwise, error('detecdivui:WidgetEvent','Unknown pipeline widget event.');
            end
        end
        function setContext(obj,session)
            changedProject = ~isequal(obj.RunsProject,session.Project);
            if ~isempty(obj.Session) && changedProject
                if ~obj.syncAdvanced()
                    obj.NewRun.Enable = 'off'; obj.SettingsButton.Enable = 'off'; obj.SaveRun.Enable = 'off'; return;
                end
            end
            obj.Session = session;
            project = session.Project;
            if changedProject && ~isempty(project)
                runs = detecdivui.ProjectRuns.cached(project);
                [~,configuredId] = detecdivui.ProjectRuns.configuredPipeline(project);
                history = arrayfun(@detecdivui.ProjectRuns.pipelineName,runs,'UniformOutput',false);
                if all(ismember(history,{configuredId,'import_raw_data','define_rois'}))
                    obj.activateProjectWorkflow(project);
                end
            end
            obj.Draft.select(project,obj.Template);
            obj.loadSettings();
            obj.NewRun.Enable = obj.onOff(~isempty(project) && ~isempty(obj.Template));
            obj.SaveRun.Enable = obj.NewRun.Enable;
            if isempty(project)
                obj.Target.Text = '—'; obj.Scope.Enable = 'off';
            else
                obj.Target.Text = char(string(project.io.file));
                obj.Target.Tooltip = session.breadcrumb(); obj.Scope.Enable = 'on';
            end
            if obj.SelectedStep > 0 && ~isempty(obj.Template) && obj.SelectedStep <= numel(obj.Template.nodes)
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
            obj.refreshRuns(); obj.openSettings('Runs');
        end
        function selected = selectProjectRun(obj,runId,project)
            selected = false;
            if nargin > 2 && (isempty(obj.Session) || ~isequal(obj.Session.Project,project))
                obj.setStatus('Close or apply the pipeline editor before switching project runs'); return;
            end
            if ~obj.syncAdvanced(), return; end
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
                if ~obj.syncAdvanced(), return; end
                for k = 1:numel(obj.Templates)
                    candidate = obj.Templates{k};
                    if isvalid(candidate) && ~isempty(candidate.path) && ...
                            detecdivui.RecentPipelines.samePath(candidate.path,path)
                        obj.addTemplate(candidate); obj.selectDraft();
                        obj.setStatus('Pipeline selected');
                        obj.rememberPipeline(path); template = candidate; return;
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
            if strcmp(data.kind,'recent')
                template = obj.openRecent(data.path);
            elseif strcmp(data.kind,'linked')
                template = obj.openLinkedPipeline(data.link);
            elseif strcmp(data.kind,'run')
                obj.selectProjectRun(data.run.runId,data.project);
            elseif strcmp(data.kind,'open') && isvalid(data.template)
                candidate = data.template;
                index = find(cellfun(@(p)isequal(p,candidate) || (~isempty(candidate.path) && ...
                    ~isempty(p.path) && detecdivui.RecentPipelines.samePath(p.path,candidate.path)),obj.Templates),1);
                if isempty(index) || ~obj.syncAdvanced(), return; end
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
            obj.RunPicker.Value = 'draft'; obj.selectCompactRun(); obj.selectCompactView('pipeline');
        end
        function template = newTemplate(obj,name)
            template = [];
            if ~obj.syncAdvanced(), return; end
            if nargin < 2 || isempty(name), name = 'untitled_pipeline'; end
            names = cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false);
            template = pipeline(); template.strid = matlab.lang.makeUniqueStrings(char(name),names);
            obj.addTemplate(template); obj.RunPicker.Value = 'draft'; obj.selectCompactRun();
            obj.selectCompactView('pipeline');
            detecdivui.Callback.call(obj.OnTemplateOpened,template);
        end
        function editor = openDefinitionEditor(obj,nodeId)
            editor = [];
            if nargin < 2, nodeId = ''; end
            if obj.DefinitionEditor && ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                editor = obj.AdvancedEditor;
                if ~isempty(nodeId), editor.selectViewerModule(nodeId); end
                editor.UIFigure.Visible = 'on'; figure(editor.UIFigure); return;
            end
            if ~obj.syncAdvanced(), return; end
            if ~isempty(obj.selectedRun()) && isempty(obj.useRunPipeline()), return; end
            if isempty(obj.Template), obj.newTemplate(); end
            activity = obj.Progress.begin('Opening pipeline designer...'); %#ok<NASGU>
            try
                editor = pipeline2(obj.Template,'ViewerDefinitionOnly',true);
                obj.DefinitionEditor = true; obj.DefinitionTemplate = obj.Template;
                obj.AdvancedEditor = editor;
                editor.configureViewerBridge(detecdivui.Callback(obj,'widgetEvent','advanced'), ...
                    detecdivui.Callback(obj,'widgetEvent','editorROIs'),true);
                if ~isempty(nodeId), editor.selectViewerModule(nodeId); end
            catch err, obj.setStatus(err.message);
            end
        end
        function editor = editModule(obj,nodeId,changeType)
            editor = [];
            if nargin < 3, changeType = false; end
            if nargin < 2 || isempty(nodeId)
                if isempty(obj.Template) || obj.SelectedStep < 1 || obj.SelectedStep > numel(obj.Template.nodes), return; end
                nodeId = obj.Template.nodes(obj.SelectedStep).id;
            end
            try
                if ~isempty(obj.Proposal) && ~obj.Proposal.applied
                    obj.setStatus('Apply the workflow proposal before editing its modules'); return;
                end
                editor = obj.openDefinitionEditor(nodeId);
                if isempty(editor), return; end
                selected = find(strcmp({obj.Template.nodes.id},nodeId),1);
                if ~isempty(selected), obj.showParams(selected); end
                if changeType, editor.changeViewerModuleType(nodeId); end
            catch err, obj.setStatus(err.message);
            end
        end
        function dialog = openStaticParameters(obj,nodeId)
            dialog = [];
            if nargin < 2, nodeId = ''; end
            if ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                obj.setStatus('Close the Pipeline Designer before editing static parameters'); return;
            end
            if ~obj.syncAdvanced(), return; end
            if ~isempty(obj.selectedRun()) && isempty(obj.useRunPipeline()), return; end
            if isempty(obj.Template), return; end
            index = obj.SelectedStep;
            if ~isempty(nodeId), index = find(strcmp({obj.Template.nodes.id},nodeId),1); end
            if isempty(index) || index < 1, return; end
            node = obj.Template.nodes(index);
            [~,keys] = detecdivui.PipelineBindings.describe(node,obj.Template.nodes);
            token = obj.parameterToken(node.id);
            if ~isempty(obj.StaticDialog) && isvalid(obj.StaticDialog), delete(obj.StaticDialog); end
            dialog = detecdivui.StaticParameterDialog(node,keys, ...
                detecdivui.Callback(obj,'applyStaticParameters',token),detecdivui.Callback(obj,'editStaticAdvanced',token));
            obj.StaticDialog = dialog;
        end
        function applyStaticParameters(obj,token,nodeId,params)
            obj.assertParameterToken(token,nodeId);
            index = find(strcmp({obj.Template.nodes.id},nodeId),1);
            [~,keys] = detecdivui.PipelineBindings.describe(obj.Template.nodes(index),obj.Template.nodes);
            changed = struct();
            for k = 1:numel(keys)
                key = keys{k};
                if ~isequaln(params.(key),obj.Template.nodes(index).params.(key)), changed.(key) = params.(key); end
            end
            if ~isempty(fieldnames(changed)), obj.modifyDefinition(nodeId,changed); end
        end
        function editStaticAdvanced(obj,token,nodeId)
            obj.assertParameterToken(token,nodeId);
            obj.editModule(nodeId);
        end
        function template = useRunPipeline(obj)
            template = [];
            if ~obj.syncAdvanced(), return; end
            run = obj.selectedRun(); if isempty(run), return; end
            try
                template = detecdivui.ProjectRuns.snapshot(run);
                overrides = obj.field(obj.field(run.ctx,'run',struct()),'nodeParams',struct('id',{},'params',{}));
                template.nodes = pipelineApplyRunNodeParams(template.nodes,overrides);
                names = cellfun(@(p)p.strid,obj.Templates,'UniformOutput',false);
                template.strid = matlab.lang.makeUniqueStrings([template.strid '_from_' run.runId],names);
                obj.addTemplate(template);
                settings = detecdivui.RunSetup.fromRun(run); settings = obj.freshPlanSettings(settings);
                settings.description = ['Based on run ' run.runId];
                obj.Draft.configure(settings); obj.loadSettings();
                obj.RunPicker.Value = 'draft'; obj.selectCompactRun();
                obj.selectCompactView('pipeline');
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
            if ~obj.Syncing && ~obj.syncAdvanced(), return; end
            assert(isa(template,'pipeline') && isscalar(template) && isvalid(template), ...
                'detecdivui:Pipeline','A live pipeline template is required.');
            if isempty(obj.Template) || obj.Template ~= template, obj.DefinitionContext = obj.DefinitionContext+1; end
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
            if ~obj.syncAdvanced(), return; end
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
                if nargin < 2
                    [file,folder] = uigetfile('*.json','Open Pipeline');
                    if isequal(file,0), return; end
                    path = fullfile(folder,file);
                end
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
                obj.addTemplate(template);
                if ~isequal(obj.Template,template), template = []; return; end
                obj.selectDraft();
                detecdivui.Callback.call(obj.OnTemplateOpened,template);
                obj.setStatus('Pipeline opened');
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
            obj.Steps.Data = cell(0,3); obj.Params.Data = cell(0,3);
            obj.BindingTable.Data = cell(0,4); obj.BindingRows = struct([]); obj.SelectedBinding = 0;
            obj.StaticButton.Enable = 'off'; obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off';
            obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            obj.SelectedStep = 0; obj.clearParamEditor();
            obj.ModuleLabel.Text = '—'; obj.ModuleLabel.Tooltip = '';
            obj.EditModuleButton.Enable = 'off'; obj.ChangeTypeButton.Enable = 'off';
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
                if ~isempty(nodes), obj.showParams(1); end
            end
            obj.invalidate(); obj.refreshRuns();
            obj.refreshLibrary();
            obj.updateGraph();
            obj.draftNotice();
            detecdivui.Callback.call(obj.OnChanged);
        end
        function [template,ok,report] = prepareRoiSegmentation(obj,session,position,zone,channel)
            assert(~obj.Busy,'detecdivui:PipelineBusy','Wait for the current pipeline check to finish.');
            assert(isequal(obj.Session,session) && session.Position==position && session.Zone==zone, ...
                'detecdivui:AssistantTargetChanged','The active ROI changed. Send the request again.');
            assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor), ...
                'detecdivui:PlannerEditor','Close the advanced editor before preparing segmentation.');
            spec = cellposesam.executionSpec();
            params = spec.defaults;
            params.pkg = 'cellposesam'; params.channels = {channel}; params.trackInstances = false;
            template = pipeline();
            names = cellfun(@(item)item.strid,obj.Templates,'UniformOutput',false);
            template.strid = matlab.lang.makeUniqueStrings('ROI_Segmentation',names,namelengthmax);
            template.description = 'CellposeSAM segmentation of the selected ROI';
            template.nodes = struct('id','segment','name','CellposeSAM','type','classifier', ...
                'pkg','cellposesam','func','cellposesam.classify','enabled',true,'params',params);
            settings = detecdivui.RunSetup.defaults();
            settings.fovs = num2str(position); settings.rois = num2str(zone);
            settings.description = template.description;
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
        function [ok,report] = check(obj,mode)
            ok = false; report = struct();
            if ~obj.syncAdvanced(), return; end
            if obj.Busy || isempty(obj.Template), return; end
            obj.Busy = true; finish = onCleanup(@()obj.endCheck());
            activity = obj.Progress.begin('Checking pipeline...'); %#ok<NASGU>
            obj.Validate.Enable = 'off'; obj.DryRun.Enable = 'off';
            obj.setStatus('Checking pipeline...');
            try
                ctx = obj.context();
                % The shared binding resolver can mutate handle templates.
                % Validate a value snapshot so Dry Run preserves the live template.
                template = struct('name',obj.Template.strid,'path',obj.Template.path, ...
                    'nodes',obj.Template.nodes,'edges',obj.Template.edges,'branches',obj.Template.branches);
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
            obj.Tabs.SelectedTab = obj.ChecksTab;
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
            selectedIds = {obj.Template.nodes(included).id};
            ctx.run.selectedNodes = selectedIds;
            if isempty(obj.Session) || isempty(obj.Session.Project), return; end
            session = obj.Session; project = session.Project;
            [~,indices] = session.positionItems(); roiIndex = [];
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
                    roiIndex = detecdivui.RunSetup.selection(settings.rois,obj.roiIds(indices));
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
            roiFovs = indices; if rawMode, roiFovs = []; end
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
            if ~isempty(rois), ctx.roiList = rois; ctx.rois = rois; end
            frames = detecdivui.RunSetup.selection(settings.frames);
            ctx.sel = struct('fovs',indices,'rois',roiIndex,'frames',frames);
            ctx.run = struct('fovIndex',indices,'rois',roiIndex,'frames',frames, ...
                'nodeParams',obj.Draft.Overrides);
            ctx.run.selectedNodes = selectedIds;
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
            for k = 1:numel(obj.Template.nodes)
                node = obj.Template.nodes(k);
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
            if isfield(obj.Draft.Settings,'intentProposal')
                ctx.workflowIntent = obj.Draft.Settings.intentProposal;
                effective = struct('nodes',obj.Draft.effectiveNodes(),'edges',obj.Template.edges,'branches',obj.Template.branches);
                ctx.workflowIntent.modifiedAfterProposal = ~isfield(ctx.workflowIntent,'graphSignature') || ...
                    ~strcmp(ctx.workflowIntent.graphSignature,detecdivui.IntentPlanner.configurationSignature(effective));
            end
        end
        function run = draftRun(obj)
            assert(~isempty(obj.Template),'detecdivui:Pipeline','Select a pipeline.');
            run = pipelineRun(); run.runId = obj.nextRunId();
            run.templateId = obj.Template.strid; run.templatePath = obj.Template.path;
            run.pipelineRef = struct('id',obj.Template.strid,'path',obj.Template.path,'version',obj.Template.version);
            ctx = obj.context();
            ctx = rmfield(ctx,intersect(fieldnames(ctx),{'shallow','shallowObj','images','fovList','roiList','rois'}));
            run.ctx = ctx;
            run.ctx.pipelineSpec = struct('name',obj.Template.strid,'path',obj.Template.path, ...
                'nodes',obj.Template.nodes,'edges',obj.Template.edges,'branches',obj.Template.branches, ...
                'version',obj.Template.version,'runProfiles',obj.Template.runProfiles);
            settings = obj.Setup.values(); run.description = settings.description;
            if ~isempty(strtrim(settings.runId)), run.runId = strtrim(settings.runId); end
            if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                project = obj.Session.Project; run.projectName = project.io.file;
                if ~isempty(project.io.path), run.projectPath = fullfile(project.io.path,project.io.file); end
                run.targetRef.projectPath = run.projectPath; run.targetRef.projectName = run.projectName;
                run.targetRef.fovIds = ctx.sel.fovs; run.targetRef.roiIds = ctx.sel.rois;
            end
        end
        function forgetProject(obj,project)
            if ~isempty(obj.Session) && isequal(obj.Session.Project,project), obj.syncAdvanced(); end
            obj.Draft.forgetProject(project);
            obj.RunTemplates = obj.RunTemplates(~arrayfun(@(item)isequal(item.project,project),obj.RunTemplates));
            if isequal(obj.ProposalProject,project), obj.cancelProposal(); end
            obj.PlanHistory = obj.PlanHistory(~arrayfun(@(item)isequal(item.project,project),obj.PlanHistory));
            if isgraphics(obj.PlanHistoryFigure), delete(obj.PlanHistoryFigure); end
        end
        function rebindProject(obj,oldProject,newProject)
            obj.Draft.rebindProject(oldProject,newProject);
            obj.RunTemplates = obj.RunTemplates(~arrayfun(@(item)isequal(item.project,oldProject),obj.RunTemplates));
            for k = 1:numel(obj.PlanHistory)
                if isequal(obj.PlanHistory(k).project,oldProject), obj.PlanHistory(k).project = newProject; end
            end
            if isequal(obj.ProposalProject,oldProject), obj.cancelProposal(); end
        end
        function newRun(obj)
            if ~obj.syncAdvanced(), return; end
            if ~obj.loadSelectedRun(), return; end
            if isempty(obj.Template) || isempty(obj.Session) || isempty(obj.Session.Project), return; end
            % Starting over is explicit; it never creates a folder or starts work.
            obj.Draft.newRun(); obj.Setup.load(struct());
            settings = obj.Setup.values();
            if obj.Session.Position > 0, settings.fovs = num2str(obj.Session.Position); end
            if obj.Session.Zone > 0, settings.rois = num2str(obj.Session.Zone); end
            obj.Draft.configure(settings); obj.loadSettings();
            obj.Scope.Value = 'Run selection'; obj.refresh(); obj.Tabs.SelectedTab = obj.RunTab;
            obj.setStatus('New run draft');
            obj.RunPicker.Value = 'draft'; obj.openSettings('Run');
            obj.updateGraph();
        end
        function run = saveRun(obj)
            run = [];
            if ~obj.syncAdvanced(), return; end
            activity = obj.Progress.begin('Saving run...'); %#ok<NASGU>
            try
                draft = obj.draftRun(); project = obj.Session.Project;
                detecdiv_local_run_lock('assert',project);
                assert(~isempty(project.io.path) && isfolder(fullfile(project.io.path,project.io.file)), ...
                    'detecdivui:ProjectPath','Save the project before saving a run.');
                settings = obj.Setup.values(); id = strtrim(settings.runId);
                assert(isempty(id) || (~isempty(regexp(id,'^[A-Za-z0-9][A-Za-z0-9_.-]*$','once')) && ~ismember(id,{'.','..'})), ...
                    'detecdivui:RunId','Use letters, numbers, dots, underscores or hyphens for the run ID.');
                existing = project.processing.pipelineRun; names = {};
                if ~isempty(existing), names = {existing.runId}; end
                update = [];
                if ~isempty(id) && any(strcmp(names,id))
                    update = existing(find(strcmp(names,id),1));
                    assert(strcmp(update.status,'new'),'detecdivui:RunExists', ...
                        'This run has execution history. Use New Run or Advanced to resume it.');
                elseif ~isempty(id)
                    assert(~any(strcmp(names,id)) && ~isfolder(fullfile(project.io.path,project.io.file,'pipeline',id)), ...
                        'detecdivui:RunExists','Run ID already exists. Choose a new ID.');
                else
                    base = matlab.lang.makeValidName(char(string(obj.Template.strid))); n = 1;
                    id = sprintf('%s_%d',base,n);
                    while any(strcmp(names,id)) || isfolder(fullfile(project.io.path,project.io.file,'pipeline',id))
                        n = n+1; id = sprintf('%s_%d',base,n);
                    end
                end
                if isempty(update)
                    run = pipelineRunNew(project,obj.Template.strid,obj.Template.path,'runId',id, ...
                    'ctx',draft.ctx,'description',draft.description,'pipelineRef',draft.pipelineRef, ...
                    'targetRef',draft.targetRef,'notifyWorkspace',false);
                else
                    run = update; run.ctx = draft.ctx; run.description = draft.description;
                    run.pipelineRef = draft.pipelineRef; run.targetRef = draft.targetRef;
                end
                pipelineRunSave(run,struct('sidecars',false,'verbose',false));
                shallowSave(project,'shallowObj');
                settings.runId = run.runId;
                if isfield(obj.Draft.Settings,'selectedNodes'), settings.selectedNodes = obj.Draft.Settings.selectedNodes; end
                obj.Draft.configure(settings); obj.Setup.load(settings);
                obj.refreshRuns(); obj.setStatus(['Run saved: ' run.runId]);
                obj.RunPicker.Value = run.runId; obj.selectCompactRun();
            catch err
                run = []; obj.setStatus(err.message);
            end
        end
        function launchRun(obj)
            if obj.Busy || ~isempty(obj.selectedRun()), return; end
            [ok,~] = obj.check('validate');
            if ~ok, return; end
            settings = obj.Setup.values();
            if strcmp(settings.executionTarget,'local_wsl')
                obj.openEditor();
                return;
            end
            run = obj.saveRun();
            if isempty(run), return; end
            project = obj.Session.Project;
            activity = obj.Progress.begin('Submitting run...'); %#ok<NASGU>
            try
                if strcmp(settings.executionTarget,'hub')
                    detecdiv_hub_submit_pipeline_run(run,project);
                else
                    snapshot = detecdivui.ProjectRuns.snapshot(run);
                    snapshot.setPath(fullfile(run.path,'pipeline_snapshot'));
                    pipelineSave(snapshot,'Artifacts',false,'Audit',false);
                    snapshotFile = fullfile(snapshot.path,'pipeline.json');
                    detecdiv_local_submit_pipeline_run(run,project,snapshotFile, ...
                        'TemplateSnapshotPath',snapshotFile, ...
                        'CompletionCallback',@(result,~,~)obj.runFinished(project,run,result));
                    run.status = 'queued';
                end
                obj.Tabs.SelectedTab = obj.RunTab;
                obj.selectCompactRun();
                obj.setStatus(['Submitted ' run.runId]);
            catch err
                obj.setStatus(err.message);
            end
        end
        function saveTemplate(obj,parent)
            if ~obj.syncAdvanced(), return; end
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
        function editor = openEditor(obj)
            if obj.DefinitionEditor && ~obj.syncAdvanced(), editor = []; return; end
            if ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                editor = obj.AdvancedEditor; editor.UIFigure.Visible = 'on'; return;
            end
            editor = [];
            if ~obj.loadSelectedRun(), return; end
            activity = obj.Progress.begin('Opening pipeline editor...'); %#ok<NASGU>
            try
                args = {};
                if ~isempty(obj.Template), args{end+1} = obj.Template; end
                if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                    projectName = matlab.lang.makeValidName(char(string(obj.Session.Project.io.file)));
                    if isempty(projectName), projectName = 'project'; end
                    projectName = matlab.lang.makeUniqueStrings(projectName,evalin('base','who'),namelengthmax);
                    args = [args {obj.Session.Project,'UnlockRuntime',true,'ProjectVarName',projectName}];
                    if obj.Session.Position > 0 && ~ismember(obj.Scope.Value,{'Whole project','Run selection'})
                        args = [args {'fovs',mat2str(obj.Session.Position)}];
                        if strcmp(obj.Scope.Value,'Current ROI') && obj.Session.Zone > 0
                            args = [args {'rois',mat2str(obj.Session.Zone)}];
                        end
                    end
                end
                hasDraft = ~isempty(obj.Template) && ~isempty(obj.Session) && ~isempty(obj.Session.Project);
                if hasDraft
                    ids = matlab.lang.makeValidName({obj.Template.nodes.id});
                    assert(numel(unique(ids)) == numel(ids),'detecdivui:EditorNodeIds', ...
                        'Step IDs collide in the advanced editor. Reset run overrides and rename the step IDs.');
                    draft = obj.draftRun();
                    existing = obj.Session.Project.processing.pipelineRun;
                    if ~isempty(existing)
                        index = find(strcmp({existing.runId},draft.runId),1);
                        if ~isempty(index)
                            assert(~any(strcmp(existing(index).status,{'running','queued','hub_running','hub_queued','preflight'})), ...
                                'detecdivui:RunActive','This run is active. Use its advanced window to monitor it or choose New Run.');
                            existing(index).ctx = obj.overlay(existing(index).ctx,draft.ctx);
                            draft = existing(index);
                        end
                    end
                    args{end+1} = draft;
                    args = [args {'EditExistingRun',true}];
                end
                editor = pipeline2(args{:});
                if hasDraft
                    % A seed run normally recommends restart/replace. This
                    % is a new unsaved draft: restore the user's explicit
                    % run policy and output choice through existing callbacks.
                    settings = obj.Setup.values();
                    progress = 'Resume previous progress';
                    if strcmp(settings.runPolicy,'restart'), progress = 'Restart from scratch'; end
                    editor.ResumeoptionsDropDown.Value = progress;
                    editor.ResumeoptionsDropDown.ValueChangedFcn(editor.ResumeoptionsDropDown,[]);
                    editor.RuntimeOutputPolicyDropDown.Value = settings.outputPolicy;
                    editor.RuntimeOutputPolicyDropDown.ValueChangedFcn(editor.RuntimeOutputPolicyDropDown,[]);
                    values = editor.ExecutionDropDown.ItemsData;
                    if isempty(values), values = editor.ExecutionDropDown.Items; end
                    device = settings.gpuPolicy; if strcmp(device,'module_default'), device = 'auto'; end
                    index = find(strcmpi(values,device),1);
                    if ~isempty(index), editor.ExecutionDropDown.Value = values{index}; end
                    existing = []; names = {}; occupied = false;
                    if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                        project = obj.Session.Project; existing = project.processing.pipelineRun;
                        occupied = isfolder(fullfile(project.io.path,project.io.file,'pipeline',strtrim(settings.runId)));
                    end
                    if ~isempty(existing), names = {existing.runId}; end
                    if ~isempty(strtrim(settings.runId)) && ~any(strcmp(names,strtrim(settings.runId))) && ~occupied
                        editor.TemplateidEditField.Value = strtrim(settings.runId);
                        editor.TemplateidEditField.ValueChangedFcn(editor.TemplateidEditField,[]);
                    end
                end
                if hasDraft
                    obj.AdvancedEditor = editor;
                    editor.configureViewerBridge(detecdivui.Callback(obj,'widgetEvent','advanced'), ...
                        detecdivui.Callback(obj,'widgetEvent','editorROIs'));
                end
            catch err
                obj.setStatus(err.message);
            end
        end
        function ok = syncAdvanced(obj)
            ok = true;
            if obj.Syncing, return; end
            if isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor)
                obj.AdvancedEditor = []; obj.DefinitionEditor = false; obj.DefinitionTemplate = []; return;
            end
            activity = obj.Progress.begin('Applying advanced settings...'); %#ok<NASGU>
            try
                state = obj.AdvancedEditor.exportViewerDraft();
                if state.busy
                    obj.AdvancedEditor.clearViewerBridge(); obj.AdvancedEditor = []; return;
                end
                editor = obj.AdvancedEditor; obj.AdvancedEditor = [];
                obj.acceptAdvanced(state); editor.clearViewerBridge(); delete(editor);
            catch err
                if exist('editor','var') && isvalid(editor), obj.AdvancedEditor = editor; end
                ok = false; obj.setStatus(err.message);
            end
        end
        function acceptAdvanced(obj,state)
            obj.Syncing = true; release = onCleanup(@()obj.endSync());
            if obj.DefinitionEditor
                assert(~isempty(obj.DefinitionTemplate) && isequal(obj.Template,obj.DefinitionTemplate), ...
                    'detecdivui:TemplateContext','Select the original pipeline before applying its definition.');
                settings = obj.Draft.Settings; overrides = obj.Draft.Overrides;
                originalNodes = obj.Template.nodes;
                selectedId = '';
                if obj.SelectedStep > 0 && obj.SelectedStep <= numel(originalNodes), selectedId = originalNodes(obj.SelectedStep).id; end
                copy = pipeline();
                for field = properties(obj.Template)', copy.(field{1}) = obj.Template.(field{1}); end
                for field = {'nodes','edges','branches'}, copy.(field{1}) = obj.field(state.pipeline,field{1},struct([])); end
                copy.strid = obj.field(state.pipeline,'name',copy.strid);
                copy.path = obj.field(state.pipeline,'path',copy.path);
                nodeIds = {}; if isfield(copy.nodes,'id'), nodeIds = {copy.nodes.id}; end
                index = find(cellfun(@(p)p == obj.Template,obj.Templates),1);
                obj.Templates{index} = copy; obj.Template = copy;
                % A replacement module gets fresh defaults. Keep the run's
                % other settings/overrides; do not shadow edited parameters.
                for k = numel(overrides):-1:1
                    before = find(strcmp({originalNodes.id},overrides(k).id),1);
                    after = find(strcmp(nodeIds,overrides(k).id),1);
                    if isempty(before) || isempty(after) || ...
                            ~strcmp(originalNodes(before).type,copy.nodes(after).type) || ...
                            ~strcmp(obj.field(originalNodes(before),'pkg',''),obj.field(copy.nodes(after),'pkg','')) || ...
                            ~isequaln(obj.field(originalNodes(before),'func',''),obj.field(copy.nodes(after),'func',''))
                        overrides(k) = []; continue;
                    end
                    keys = fieldnames(overrides(k).params);
                    for j = 1:numel(keys)
                        key = keys{j};
                        if ~isequaln(obj.field(originalNodes(before).params,key,[]),obj.field(copy.nodes(after).params,key,[]))
                            overrides(k).params = rmfield(overrides(k).params,key);
                        end
                    end
                end
                if isfield(settings,'selectedNodes'), settings.selectedNodes = intersect(settings.selectedNodes,nodeIds,'stable'); end
                project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
                obj.Draft.select(project,copy); obj.Draft.import(settings,overrides);
                obj.DefinitionEditor = false; obj.DefinitionTemplate = [];
                obj.refresh(); obj.RunPicker.Value = 'draft'; obj.updateGraph();
                selected = find(strcmp(nodeIds,selectedId),1);
                if ~isempty(selected), obj.showParams(selected); end
                detecdivui.Callback.call(obj.OnTemplateOpened,copy); obj.setStatus('Pipeline definition applied'); return;
            end
            if ~isempty(obj.Session) && ~isequal(state.project,obj.Session.Project) && ~isempty(obj.OnProjectUpdated)
                old = obj.Session.Project; fresh = state.project;
                sameId = ~isempty(old) && strlength(string(old.projectId)) > 0 && strcmp(old.projectId,fresh.projectId);
                samePath = ~isempty(old) && strlength(string(old.io.path)) > 0 && ...
                    strcmpi(fullfile(old.io.path,old.io.file),fullfile(fresh.io.path,fresh.io.file));
                if sameId || samePath, detecdivui.Callback.call(obj.OnProjectUpdated,fresh); end
            end
            assert(~isempty(obj.Session) && isequal(state.project,obj.Session.Project), ...
                'detecdivui:RunContext','Select the original project before applying advanced settings.');
            spec = state.pipeline;
            if ~isequaln(spec.nodes,obj.Template.nodes) || ~isequaln(spec.edges,obj.Template.edges) || ...
                    ~isequaln(spec.branches,obj.Template.branches)
                copy = pipeline();
                for field = properties(obj.Template)', copy.(field{1}) = obj.Template.(field{1}); end
                copy.nodes = spec.nodes; copy.edges = spec.edges; copy.branches = spec.branches;
                index = find(cellfun(@(p)p == obj.Template,obj.Templates),1);
                obj.Templates{index} = copy; obj.Template = copy;
            end
            settings = state.settings; settings.extraContext = state.ctx;
            if isfield(state.ctx,'workflowIntent'), settings.intentProposal = state.ctx.workflowIntent;
            elseif isfield(obj.Draft.Settings,'intentProposal'), settings.intentProposal = obj.Draft.Settings.intentProposal; end
            obj.Draft.select(obj.Session.Project,obj.Template);
            obj.Draft.import(settings,state.ctx.run.nodeParams);
            obj.refresh(); obj.setStatus('Advanced settings applied');
            obj.RunPicker.Value = 'draft'; obj.updateGraph();
        end
        function defineROIs(obj)
            if isempty(obj.OnDefineROIs) || isempty(obj.Template) || obj.SelectedStep < 1, return; end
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
        function opened = requestEditorROIs(obj,project,node,callback,source)
            opened = false;
            if nargin < 5, source = struct(); end
            try
                assert(isa(callback,'detecdivui.Callback') && ~isempty(obj.AdvancedEditor) && ...
                    isvalid(obj.AdvancedEditor) && isequal(callback.Owner,obj.AdvancedEditor), ...
                    'detecdivui:ROIEditor','Reopen the module in the active pipeline editor.');
                assert(~isempty(obj.Session) && ~isempty(obj.Session.Project) && obj.Session.Position > 0, ...
                    'detecdivui:ROIContext','Select a project FOV in the viewer before defining ROIs.');
                if isempty(project), project = obj.Session.Project; end
                assert(isequal(project,obj.Session.Project),'detecdivui:ROIContext', ...
                    'Select the pipeline editor''s project in the viewer.');
                position = obj.Session.Position;
                indices = obj.field(node.params,'fovIndex',[]);
                if ~isempty(indices) && ~ismember(position,indices), position = indices(1); end
                if strcmp(obj.field(source,'inputSourceMode',''),'raw_dataloader')
                    raw = obj.field(source,'rawDataPath','');
                    assert(obj.matchesRawSource(project,position,raw),'detecdivui:ROIRawSource', ...
                        'Open the selected raw acquisition in Projects before defining ROIs on it.');
                end
                scope = struct('pipeline',obj.Template.strid,'node',node.id,'position',position, ...
                    'definitionOnly',obj.DefinitionEditor);
                bound = detecdivui.Callback(obj,'widgetEvent','editorROIResult', ...
                    obj.AdvancedEditor,obj.DefinitionContext,project,position,callback);
                opened = detecdivui.Callback.call(obj.OnDefineROIs,project,node,bound,scope);
            catch err, obj.setStatus(err.message);
            end
        end
        function acceptEditorROIs(obj,editor,token,project,position,callback,ctx)
            assert(~isempty(obj.AdvancedEditor) && isvalid(editor) && isequal(obj.AdvancedEditor,editor) && ...
                token == obj.DefinitionContext && isequal(project,obj.Session.Project) && ...
                obj.Session.Position == position && isequal(ctx.shallow,project) && ctx.fovIndex == position, ...
                'detecdivui:ROIContext','The image or pipeline context changed. Reopen Define ROIs from the module.');
            detecdivui.Callback.call(callback,ctx);
        end
        function acceptRoiDefinition(obj,token,project,position,node,signature,ctx)
            assert(token == obj.DefinitionContext && isequal(project,obj.Session.Project) && ...
                obj.Session.Position == position && ctx.fovIndex == position && isequal(ctx.shallow,project), ...
                'detecdivui:ROIContext','The project or pipeline changed. Open Define ROIs again.');
            index = find(strcmp({obj.Template.nodes.id},node.id),1);
            assert(~isempty(index) && strcmp(jsonencode(obj.Template.nodes(index)),signature), ...
                'detecdivui:ROIContext','The ROI step changed. Open Define ROIs again.');
            % ROI geometry is a definition; edit a working template copy only.
            state = struct('project',obj.Session.Project,'pipeline',struct('nodes',obj.Template.nodes, ...
                'edges',obj.Template.edges,'branches',obj.Template.branches),'settings',obj.Draft.Settings, ...
                'ctx',struct('run',struct('nodeParams',obj.Draft.Overrides)));
            values = obj.Setup.values();
            for field = fieldnames(values)', state.settings.(field{1}) = values.(field{1}); end
            state.pipeline.nodes(index).params = ctx.params;
            at = find(strcmp({state.ctx.run.nodeParams.id},node.id),1);
            if isempty(at)
                state.ctx.run.nodeParams(end+1) = struct('id',node.id,'params',struct()); at = numel(state.ctx.run.nodeParams);
            end
            for key = fieldnames(ctx.params)'
                if strcmp(pipelineParamScope(state.pipeline.nodes(index),key{1}),'run')
                    state.ctx.run.nodeParams(at).params.(key{1}) = ctx.params.(key{1});
                end
            end
            obj.acceptAdvanced(state);
        end
        function review = reviewRun(obj)
            review = struct(); index = obj.Inspect.UserData;
            if isempty(index), return; end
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
        function createLibrary(obj)
            if isgraphics(obj.LibraryTable), return; end
            grid = uigridlayout(obj.LibraryPanel,[2 1]); grid.Padding = [0 0 0 0];
            grid.RowHeight = {24,'1x'}; grid.RowSpacing = 4;
            buttons = uigridlayout(grid,[1 3]); buttons.Padding = [0 0 0 0]; buttons.ColumnWidth = {'1x',65,65};
            obj.LibraryName = uilabel(buttons,'Text','Pipelines','FontWeight','bold','Tag','pipeline-library-name');
            uibutton(buttons,'Text','New...','Tag','pipeline-library-new', ...
                'Tooltip','Create an independent pipeline','ButtonPushedFcn',@(~,~)obj.newTemplate());
            obj.LibraryOpen = uibutton(buttons,'Text','Open...','Tag','pipeline-library-file', ...
                'Tooltip','Open a pipeline JSON file','ButtonPushedFcn',@(~,~)obj.openTemplate());
            obj.LibraryTable = uitable(grid,'Tag','pipeline-library','RowName',{}, ...
                'ColumnName',{'Pipeline','Source'},'ColumnWidth',{'auto',95}, ...
                'SelectionType','row','Multiselect','off', ...
                'CellSelectionCallback',@(~,event)obj.selectLibraryItem(event));
            menu = uicontextmenu(ancestor(grid,'figure'),'Tag','pipeline-recent-menu');
            obj.LibraryCopy = uimenu(menu,'Text','Copy Pipeline Path','Enable','off','Tag','pipeline-library-copy', ...
                'MenuSelectedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','libraryCopy')});
            uimenu(menu,'Text','Clear Recent Pipelines','Tag','pipeline-clear-recent', ...
                'MenuSelectedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','libraryClear')});
            obj.LibraryTable.ContextMenu = menu;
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
            for path = reshape(obj.RecentPipelines.Paths,1,[])
                if any(cellfun(@(item)~isempty(item.path) && ...
                        detecdivui.RecentPipelines.samePath(item.path,path),rows)), continue; end
                rows{end+1} = struct('kind','recent','path',char(path)); %#ok<AGROW>
                data(end+1,:) = {obj.pipelineFileLabel(path),'Recent'}; %#ok<AGROW>
            end
            obj.LibraryRows = rows; obj.LibraryTable.UserData = rows;
            if ~isequal(obj.LibraryTable.Data,data), obj.LibraryTable.Data = data; end
            if ~isequal(obj.LibraryTable.Selection,chosen), obj.LibraryTable.Selection = chosen; end
            obj.updateHistory();
        end
        function endLibraryUpdate(obj)
            obj.UpdatingLibrary = false;
        end
        function selectLibraryItem(obj,event)
            if obj.UpdatingLibrary, return; end
            if isempty(event.Indices), obj.updateHistory(); return; end
            index = event.Indices(1,1);
            if index > numel(obj.LibraryRows), return; end
            obj.LibraryTable.Selection = index;
            template = obj.openLibrarySelection(); obj.updateHistory();
            if ~isempty(template), obj.Tabs.SelectedTab = obj.RunTab; end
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
            data = cell(numel(runs),3);
            for k = 1:numel(runs)
                date = runs(k).updatedAt;
                if isempty(date), date = runs(k).createdAt; end
                data(k,:) = {runs(k).runId,date,obj.outcome(runs(k))};
            end
            if ~isequal(obj.HistoryTable.Data,data), obj.HistoryTable.Data = data; end
            run = obj.selectedRun(); row = [];
            if ~isempty(run), row = find(arrayfun(@(item)isequal(item,run),runs),1); end
            if ~isequal(obj.HistoryTable.Selection,row), obj.HistoryTable.Selection = row; end
            visible = obj.onOff(~isempty(runs));
            height = 0;
            if ~isempty(runs), height = min(135,45+22*numel(runs)); end
            if ~strcmp(obj.HistoryPanel.Visible,visible), obj.HistoryPanel.Visible = visible; end
            if obj.BrowserGrid.RowHeight{2} ~= height, obj.BrowserGrid.RowHeight{2} = height; end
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
            obj.Tabs.SelectedTab = obj.RunTab;
        end
        function resizeWorkspace(~,panel,grid,settings)
            width = panel.InnerPosition(3);
            if width >= 580
                if ~isequal(grid.ColumnWidth,{'1x','1x'}), grid.ColumnWidth = {'1x','1x'}; end
                if settings.Layout.Column == 2, return; end
                settings.Layout.Column = 2; settings.Layout.Row = 1;
                grid.RowHeight = {'1x'};
            else
                widths = {'1x'};
                if width < 250, widths = {250}; end
                if settings.Layout.Row ~= 2
                    grid.RowHeight = {500,540};
                    settings.Layout.Row = 2; settings.Layout.Column = 1;
                end
                if ~isequal(grid.ColumnWidth,widths), grid.ColumnWidth = widths; end
            end
        end
        function runFinished(obj,project,run,result)
            if ~isvalid(obj), return; end
            [loaded,~] = pipelineRunLoad(run.path);
            if ~isempty(loaded)
                runs = detecdivui.ProjectRuns.cached(project);
                index = find(strcmp({runs.runId},run.runId),1);
                if ~isempty(index), runs(index) = loaded; project.processing.pipelineRun = runs; end
            elseif isfield(result,'status')
                run.status = char(string(result.status));
            end
            if isequal(project,obj.RunsProject)
                obj.refreshRuns(); obj.refreshLibrary();
                if ~isempty(obj.selectedRun()), obj.reviewRun(); end
            end
        end
        function template = openLinkedPipeline(obj,link)
            template = [];
            if ~obj.syncAdvanced(), return; end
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
        function editGraphModule(obj,graph,index,changeType)
            graph = obj.(graph); nodes = graph.Model.nodes;
            if index < 1 || index > numel(nodes), return; end
            obj.editModule(nodes(index).id,changeType);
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
            if obj.Busy || obj.Syncing || obj.UpdatingLibrary, return; end
            obj.updateHistory();
            if ~isempty(obj.Proposal) || isempty(obj.RunPicker) || ~isvalid(obj.RunPicker) || ...
                    strcmp(obj.RunPicker.Value,'draft') || isempty(obj.RunObjects), return; end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if isempty(index) || ~isvalid(obj.RunObjects(index)), return; end
            run = obj.RunObjects(index); obj.RunState.Text = char(string(run.status));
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
            if strcmp(obj.RunPicker.Value,'draft'), return; end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if isempty(index), return; end
            run = obj.RunObjects(index);
            try
                template = obj.templateForRun(run);
            catch err
                ok = false; obj.setStatus(err.message); return;
            end
            if isempty(obj.Template) || ~isequal(obj.Template,template), obj.addTemplate(template); end
            ctx = run.ctx; settings = detecdivui.RunSetup.fromRun(run); settings.runId = run.runId;
            if ~isfield(ctx,'run'), ctx.run = struct(); end
            if ~isfield(ctx.run,'nodeParams'), ctx.run.nodeParams = struct('id',{},'params',{}); end
            spec = struct('nodes',obj.Template.nodes,'edges',obj.Template.edges,'branches',obj.Template.branches);
            if isfield(ctx,'pipelineSpec'), spec = ctx.pipelineSpec; end
            obj.acceptAdvanced(struct('project',obj.Session.Project,'pipeline',spec,'settings',settings,'ctx',ctx));
        end
        function endSync(obj)
            obj.Syncing = false;
        end
        function openStep(obj,index)
            if strcmp(obj.RunPicker.Value,'draft')
                obj.openSettings('Steps'); obj.showParams(index);
            else
                obj.openSettings('Run');
                obj.selectSavedStep(index);
            end
        end
        function selectCompactRun(obj)
            if ~obj.ApplyingProposal && ~isempty(obj.Proposal), obj.cancelProposal(); end
            if strcmp(obj.RunPicker.Value,'draft')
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
            if ~obj.syncAdvanced(), return; end
            if obj.Template ~= obj.Templates{index}, obj.DefinitionContext = obj.DefinitionContext+1; end
            obj.Template = obj.Templates{index}; obj.RunPicker.Value = 'draft'; obj.refresh();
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
            obj.EditModuleButton.Enable = 'on'; obj.ChangeTypeButton.Enable = 'on';
            params = obj.field(node,'params',struct());
            [obj.BindingRows,staticKeys] = detecdivui.PipelineBindings.describe(node,nodes);
            bindings = cell(numel(obj.BindingRows),4);
            for k = 1:numel(obj.BindingRows)
                row = obj.BindingRows(k); scope = 'Pipeline';
                if obj.Draft.has(node.id,row.param), scope = 'This Run *'; end
                bindings(k,:) = {row.direction,row.resource,row.text,scope};
            end
            obj.BindingTable.Data = bindings; obj.BindingTable.UserData = obj.BindingRows;
            obj.SelectedBinding = 0; obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off';
            obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            obj.StaticButton.Enable = obj.onOff(~isempty(staticKeys));
            bindingKeys = {}; if ~isempty(obj.BindingRows), bindingKeys = {obj.BindingRows.param}; end
            data = cell(0,3);
            obj.ParamKeys = {}; obj.ParamSpecs = struct([]); obj.clearParamEditor();
            if isstruct(params) && isscalar(params)
                spec = classifierBinding.parameterSpecFromDefaults(params);
                keep = arrayfun(@(s)~ismember(s.param,bindingKeys) && ...
                    (~ismember(s.param,staticKeys) || obj.Draft.has(node.id,s.param)) && ...
                    strcmp(pipelineParamScope(node,s.param),'run'),spec);
                spec = spec(keep);
                keys = {spec.param}; obj.ParamKeys = keys; obj.ParamSpecs = spec;
                for k = 1:numel(keys)
                    value = params.(keys{k});
                    if strcmp(detecdivui.RunDraft.valueKind(value),'choice')
                        text = char(string(value{end}));
                    elseif ischar(value) || (isstring(value) && isscalar(value))
                        text = char(string(value));
                    elseif (isnumeric(value) || islogical(value)) && numel(value) <= 12
                        text = mat2str(value);
                    else
                        text = sprintf('%s %s',mat2str(size(value)),class(value));
                    end
                    scope = pipelineParamScope(node,keys{k});
                    if obj.Draft.has(node.id,keys{k}), scope = sprintf('%s *',scope); end
                    data(end+1,:) = {spec(k).label,text,scope}; %#ok<AGROW>
                end
            end
            obj.Params.Data = data; obj.Params.UserData = obj.ParamKeys;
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
            settings = obj.Setup.values();
            if isfield(obj.Draft.Settings,'intentProposal'), settings.intentProposal = obj.Draft.Settings.intentProposal; end
            if isfield(obj.Draft.Settings,'extraContext'), settings.extraContext = obj.Draft.Settings.extraContext; end
            if isfield(obj.Draft.Settings,'selectedNodes'), settings.selectedNodes = obj.Draft.Settings.selectedNodes; end
            obj.Draft.configure(settings); obj.Scope.Value = 'Run selection'; obj.invalidate(); obj.updateGraph();
        end
        function included = includedSteps(obj)
            included = false(1,0);
            if isempty(obj.Template), return; end
            nodes = obj.Template.nodes; included = true(1,numel(nodes));
            if isfield(nodes,'enabled'), included = logical([nodes.enabled]); end
            if isfield(obj.Draft.Settings,'selectedNodes')
                included = included & ismember(string({nodes.id}),string(obj.Draft.Settings.selectedNodes));
            end
        end
        function updateGraph(obj)
            obj.updateViewIdentity();
            if isempty(obj.Template)
                obj.Graph.show(struct([]),struct([]),0); obj.CompactGraph.show(struct([]),struct([]),0);
                run = obj.selectedRun(); if ~isempty(run), obj.showRunGraph(run,obj.LastRunReview); end
                obj.renderProposal(); return;
            end
            obj.Graph.show(obj.Template.nodes,obj.Template.edges,obj.SelectedStep,obj.includedSteps());
            if strcmp(obj.RunPicker.Value,'draft')
                obj.CompactGraph.OnToggle = detecdivui.Callback(obj,'widgetEvent','toggle');
                obj.CompactGraph.show(obj.Template.nodes,obj.Template.edges,obj.SelectedStep,obj.includedSteps());
                obj.RunState.Text = sprintf('Draft · %d / %d steps',nnz(obj.includedSteps()),numel(obj.Template.nodes));
            end
            included = obj.includedSteps();
            for k = 1:numel(included)
                state = 'Excluded'; if included(k), state = 'Included'; end
                obj.Steps.Data{k,3} = state;
            end
            obj.renderProposal();
        end
        function toggleStep(obj,index)
            if isempty(obj.Template) || index > numel(obj.Template.nodes), return; end
            if ~isempty(obj.selectedRun()), return; end
            node = obj.Template.nodes(index);
            if isfield(node,'enabled') && ~node.enabled, obj.setStatus('Enable this step in Editor first'); return; end
            included = obj.includedSteps(); included(index) = ~included(index);
            settings = obj.Setup.values();
            if strcmp(obj.Scope.Value,'Whole project'), settings.fovs = 'all'; settings.rois = 'all';
            elseif strcmp(obj.Scope.Value,'Current FOV')
                settings.fovs = num2str(obj.Session.Position); settings.rois = 'all';
            elseif strcmp(obj.Scope.Value,'Current ROI')
                settings.fovs = num2str(obj.Session.Position); settings.rois = num2str(obj.Session.Zone);
            end
            settings.selectedNodes = {obj.Template.nodes(included).id};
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
        function selectParam(obj,event)
            if isempty(event.Indices), return; end
            obj.ParameterViews.SelectedTab = obj.RunParametersTab;
            row = event.Indices(1,1);
            if row < 1 || row > numel(obj.ParamKeys), return; end
            obj.clearParamEditor(); obj.SelectedParam = row;
            nodes = obj.Draft.effectiveNodes(); node = nodes(obj.SelectedStep);
            key = obj.ParamKeys{row}; value = node.params.(key);
            kind = detecdivui.RunDraft.valueKind(value);
            editable = strcmp(pipelineParamScope(node,key),'run') && ~strcmp(kind,'complex');
            obj.ValueText.Visible = 'off';
            switch kind
                case 'number'
                    control = obj.ValueNumber; control.Value = double(value);
                case 'logical'
                    control = obj.ValueLogical; control.Value = value;
                case 'choice'
                    control = obj.ValueChoice;
                    control.Items = unique(cellstr(string(value(1:end-1))),'stable');
                    control.Value = char(string(value{end}));
                otherwise
                    control = obj.ValueText;
                    if strcmp(kind,'text'), control.Value = char(value); else, control.Value = ''; end
            end
            control.Visible = 'on'; control.Enable = obj.onOff(editable);
            control.Tooltip = obj.ParamSpecs(row).tip;
            if isempty(control.Tooltip), control.Tooltip = key; end
            obj.ApplyParam.Enable = obj.onOff(editable);
            obj.ResetParam.Enable = obj.onOff(obj.Draft.has(node.id,key));
            if ~editable, obj.setStatus('Use Edit Module for this parameter'); end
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
            obj.BindingScope.Items = {'Pipeline'};
            if strcmp(row.scope,'run'), obj.BindingScope.Items = {'Pipeline','This Run'}; end
            obj.BindingScope.Value = 'Pipeline'; obj.BindingScope.Enable = 'on';
            node = obj.Template.nodes(obj.SelectedStep);
            if obj.Draft.has(node.id,row.param), obj.BindingScope.Value = 'This Run'; end
            obj.BindingApply.Enable = obj.onOff(editable); obj.BindingReset.Enable = obj.onOff(obj.Draft.has(node.id,row.param));
            obj.ParameterViews.SelectedTab = obj.BindingsTab;
            if ~editable, obj.setStatus('Use Edit Module for this structured binding'); end
        end
        function applyBinding(obj)
            if obj.SelectedBinding < 1 || obj.SelectedBinding > numel(obj.BindingRows), return; end
            try
                row = obj.BindingRows(obj.SelectedBinding); node = obj.Template.nodes(obj.SelectedStep);
                assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor), ...
                    'detecdivui:AdvancedParameters','Close the Pipeline Designer before editing bindings');
                assert(strcmp(obj.RunPicker.Value,'draft'),'detecdivui:BindingRun','Open Settings for the selected run before editing bindings');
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
            if ~strcmp(obj.RunPicker.Value,'draft'), obj.setStatus('Open Settings for this run before editing bindings'); return; end
            if ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                obj.setStatus('Close the Pipeline Designer before editing bindings'); return;
            end
            node = obj.Template.nodes(obj.SelectedStep); row = obj.BindingRows(obj.SelectedBinding);
            obj.Draft.reset(node.id,row.param); obj.invalidate(); obj.showParams(obj.SelectedStep);
        end
        function token = parameterToken(obj,nodeId)
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            index = find(strcmp({obj.Template.nodes.id},nodeId),1);
            token = struct('template',obj.Template,'project',project,'revision',obj.DefinitionContext,'view',obj.RunPicker.Value, ...
                'node',jsonencode(obj.Template.nodes(index)));
        end
        function assertParameterToken(obj,token,nodeId)
            assert(isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor),'detecdivui:AdvancedParameters', ...
                'Close the Pipeline Designer before applying these parameters.');
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            index = []; if ~isempty(obj.Template), index = find(strcmp({obj.Template.nodes.id},nodeId),1); end
            assert(isequal(obj.Template,token.template) && isequal(project,token.project) && ...
                strcmp(obj.RunPicker.Value,token.view) && obj.DefinitionContext == token.revision && isscalar(index) && ...
                strcmp(jsonencode(obj.Template.nodes(index)),token.node),'detecdivui:StaticContext', ...
                'The pipeline or project changed. Open Static Parameters again.');
        end
        function modifyDefinition(obj,nodeId,params)
            settings = obj.Draft.Settings; overrides = obj.Draft.Overrides;
            copy = pipeline(); for key = properties(obj.Template)', copy.(key{1}) = obj.Template.(key{1}); end
            index = find(strcmp({copy.nodes.id},nodeId),1);
            for key = fieldnames(params)'
                name = key{1}; copy.nodes(index).params.(name) = params.(name);
                at = find(strcmp({overrides.id},nodeId),1);
                if ~isempty(at) && isfield(overrides(at).params,name), overrides(at).params = rmfield(overrides(at).params,name); end
            end
            at = find(cellfun(@(p)isequal(p,obj.Template),obj.Templates),1);
            obj.Templates{at} = copy; obj.Template = copy; obj.DefinitionContext = obj.DefinitionContext+1;
            project = []; if ~isempty(obj.Session), project = obj.Session.Project; end
            obj.Draft.select(project,copy); obj.Draft.import(settings,overrides);
            obj.refresh(); obj.selectDraft(); obj.showParams(index);
            obj.setStatus('Pipeline draft updated');
        end
        function applyParameter(obj)
            if obj.SelectedParam == 0, return; end
            try
                assert(strcmp(obj.RunPicker.Value,'draft') && (isempty(obj.AdvancedEditor) || ~isvalid(obj.AdvancedEditor)), ...
                    'detecdivui:RunParameterOwner','Close the Pipeline Designer and select a draft before editing run parameters.');
                row = obj.SelectedParam; nodes = obj.Draft.effectiveNodes(); node = nodes(obj.SelectedStep);
                key = obj.ParamKeys{row}; kind = detecdivui.RunDraft.valueKind(node.params.(key));
                switch kind
                    case 'number', value = obj.ValueNumber.Value;
                    case 'logical', value = obj.ValueLogical.Value;
                    case 'choice', value = obj.ValueChoice.Value;
                    otherwise, value = obj.ValueText.Value;
                end
                obj.Draft.set(node.id,key,value); obj.invalidate();
                obj.showParams(obj.SelectedStep); obj.selectParam(struct('Indices',[row 1]));
                obj.setStatus('Run parameter updated');
            catch err
                obj.setStatus(err.message);
            end
        end
        function resetParameter(obj)
            if obj.SelectedParam == 0, return; end
            if ~strcmp(obj.RunPicker.Value,'draft') || ~isempty(obj.AdvancedEditor) && isvalid(obj.AdvancedEditor)
                obj.setStatus('Close the Pipeline Designer and select a draft before editing run parameters'); return;
            end
            row = obj.SelectedParam; node = obj.Template.nodes(obj.SelectedStep);
            obj.Draft.reset(node.id,obj.ParamKeys{row}); obj.invalidate();
            obj.showParams(obj.SelectedStep); obj.selectParam(struct('Indices',[row 1]));
            obj.setStatus('Template value restored');
        end
        function clearParamEditor(obj)
            obj.SelectedParam = 0;
            for item = {obj.ValueText,obj.ValueNumber,obj.ValueLogical,obj.ValueChoice}
                control = item{1}; control.Visible = 'off'; control.Enable = 'off';
            end
            obj.ValueText.Visible = 'on'; obj.ValueText.Value = '';
            obj.ApplyParam.Enable = 'off'; obj.ResetParam.Enable = 'off';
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
            obj.updateViewIdentity();
        end
        function selectRun(obj,event)
            if isempty(event.Indices), return; end
            obj.SelectedBinding = 0; obj.BindingApply.Enable = 'off'; obj.BindingReset.Enable = 'off';
            obj.BindingChoice.Enable = 'off'; obj.BindingScope.Enable = 'off'; obj.clearParamEditor();
            obj.Inspect.UserData = event.Indices(1,1); obj.Inspect.Enable = 'on';
            obj.UseRunPipeline.Enable = 'on';
            obj.RunPicker.Value = obj.RunObjects(obj.Inspect.UserData).runId;
            obj.ModuleLabel.Text = 'Select a pipeline to edit a module';
            obj.ModuleLabel.Tooltip = '';
            obj.StaticButton.Enable = 'off'; obj.EditModuleButton.Enable = 'off';
            obj.ChangeTypeButton.Enable = 'off';
            obj.BindingTable.Data = cell(0,4); obj.BindingRows = struct([]);
            obj.Params.Data = cell(0,3); obj.ParamKeys = {}; obj.ParamSpecs = struct([]);
            obj.SelectedStep = 0;
            obj.updateViewIdentity(); obj.refreshLibrary();
            obj.Tabs.SelectedTab = obj.RunTab;
            obj.Checks.Data = cell(0,2);
            if ~isempty(obj.RunReviews{obj.Inspect.UserData})
                obj.MoreRun.Enable = 'on'; obj.showRunReview(obj.RunReviews{obj.Inspect.UserData}); return;
            end
            obj.MoreRun.Enable = 'on'; obj.LastRunReview = struct();
            obj.RunNodes.Data = cell(0,3); obj.RunIssues.Data = cell(0,1);
            run = obj.RunObjects(obj.Inspect.UserData);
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
            if ~ismember(status,{'done','failed','canceled','cancelled'}), return; end
            index = find(strcmp({obj.RunObjects.runId},run.runId),1);
            if ~isempty(index) && ~isempty(obj.RunReviews{index})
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
            if ~strcmp(obj.RunPicker.Value,'draft')
                obj.CompactGraph.OnToggle = [];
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
            ready = ~isempty(obj.Template) || ~isempty(run);
            hasProject = ~isempty(obj.Session) && ~isempty(obj.Session.Project);
            obj.RunOptions.Visible = obj.onOff(isempty(run));
            obj.RunDetails.Visible = obj.onOff(~isempty(run));
            obj.BackToDraft.Visible = obj.RunDetails.Visible;
            width = 0; if ~isempty(run), width = 78; end
            if obj.ViewName.Parent.ColumnWidth{2} ~= width, obj.ViewName.Parent.ColumnWidth{2} = width; end
            obj.LaunchButton.Enable = obj.onOff(isempty(run) && ~isempty(obj.Template) && hasProject);
            if strcmp(obj.Setup.Controls.executionTarget.Value,'local_wsl')
                obj.LaunchButton.Text = 'WSL Setup...';
                obj.LaunchButton.Tooltip = 'Open WSL execution in the advanced editor';
            else
                obj.LaunchButton.Text = 'Run';
                obj.LaunchButton.Tooltip = 'Validate, save and start this run';
            end
            obj.Validate.Enable = obj.onOff(isempty(run) && ~isempty(obj.Template) && ~obj.Busy);
            obj.DryRun.Enable = obj.Validate.Enable;
            define = findall(obj.ChecksTab,'Tag','pipeline-define-rois');
            define.Enable = obj.onOff(isempty(run) && hasProject);
            obj.SettingsButton.Enable = obj.onOff(ready);
            obj.NewRun.Enable = obj.onOff(ready && hasProject);
            obj.SaveRun.Enable = obj.onOff(~isempty(obj.Template) && hasProject);
            menu = findall(obj.ViewName.ContextMenu,'Tag','pipeline-use-run-menu');
            menu.Enable = obj.onOff(~isempty(run));
            if isempty(run)
                name = 'Pipeline'; if ~isempty(obj.Template), name = char(string(obj.Template.strid)); end
                obj.ViewName.Text = name; obj.ViewName.Tooltip = name;
                obj.SettingsButton.Tooltip = 'Edit the selected pipeline draft and run settings';
            else
                obj.ViewName.Text = [run.runId ' · ' detecdivui.ProjectRuns.pipelineName(run)];
                obj.ViewName.Tooltip = ['Saved run · ' obj.ViewName.Text ' · ' char(string(obj.Session.Project.io.file))];
                obj.SettingsButton.Tooltip = 'Review the selected saved run';
            end
            if ~isempty(obj.Session) && ~isempty(obj.Session.Project)
                obj.NewRun.Tooltip = ['New run for ' char(string(obj.Session.Project.io.file))];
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
            if isequal(obj.Tabs.SelectedTab,obj.ChecksTab), obj.Tabs.SelectedTab = obj.StepsTab; end
        end
        function run = selectedRun(obj)
            run = [];
            if strcmp(obj.RunPicker.Value,'draft') || isempty(obj.RunObjects), return; end
            index = find(strcmp({obj.RunObjects.runId},obj.RunPicker.Value),1);
            if ~isempty(index) && isvalid(obj.RunObjects(index)), run = obj.RunObjects(index); end
        end
        function template = templateForRun(obj,run)
            signature = '';
            if isfield(run.ctx,'pipelineSpec'), signature = jsonencode(run.ctx.pipelineSpec); end
            for k = 1:numel(obj.RunTemplates)
                record = obj.RunTemplates(k);
                if isequal(record.project,obj.Session.Project) && isequal(record.run,run) && ...
                        isvalid(record.template) && strcmp(record.signature,signature)
                    template = record.template; return;
                end
            end
            template = detecdivui.ProjectRuns.snapshot(run);
            obj.RunTemplates(end+1) = struct('project',obj.Session.Project,'run',run,'template',template,'signature',signature);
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
