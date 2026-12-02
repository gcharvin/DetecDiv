classdef Viewer < handle
    % Conventional desktop shell; legacy readers are accessed through Session.
    properties (SetAccess = private)
        Session
        Figure
        Host
        Sessions = {}
        ActiveProject = 0
        DisplayModel
        WorkspaceObjects = struct('object',{},'variables',{},'kind',{})
        Pipeline
        Progress
        ProjectProgress
        DisplayProgress
        ROIs
        Masks
        Tracks
        Data
        Objects
        RecentProjects
        RecentClassifiers
        Classifiers
        MovieExport
        Hub
        Measurements
        Assistant
    end
    properties (Access = private)
        LayerDialog = []
        MovieTab = []
        MoviePage = []
        ProjectBrowser
        BrowserLevel = 'project'
        BrowserProcessor = 0
        ProjectName
        DetailsPanel
        ProjectPath
        ProjectInfo
        ProjectPipelinesButton
        ProjectDetailsIsProject = true
        CopyPath
        Channels
        LayerTable
        LayerKind
        ColorField
        ColorPicker
        AnnotationBar
        MaskBar
        MaskModeButton
        TrackModeButton
        MaskOptions
        MaskStyle
        MaskWidth
        Histogram
        MinField
        MaxField
        ContrastSlider
        AutoButton
        OpacitySlider
        DisplayModels = {}
        Frame
        TimeSlider
        FrameCount
        Previous
        Next
        Crumb
        Status
        Back
        Axes
        ImageGrid
        ImageAxes = gobjects(0)
        ImageHandles = gobjects(0)
        ImageVectors = gobjects(0,1)
        ImageLink = []
        ImageRevision = 0
        OverlayChannels
        Overlays
        BrowserMenu
        ToolsMenu
        OverlayMenu
        CloseMenu
        CopyMenu
        SavePipelineMenu
        OpenPipelineMenu
        NewPipelineMenu
        PlanWorkflowMenu
        ProcessCommands = {}
        AssistantSegmentationMenu
        AssistantProvider
        AssistantBudget
        ProjectRunsMenu
        RelinkMenu
        LoadImage
        CodexCommand
        HubConnectionCommand
        RelinkImage
        ImageRequested = false
        MissingRaw = false
        ParentMenu
        PreviousMenu
        NextMenu
        ViewStates = {}
        PreferredChannel = ''
        SelectedZone = 0
        RenderKey = ''
        MaxFrame = 1
        Closing = false
        DisplayTabs
        DisplayRoot
        DisplayPage
        ROIsPage
        ROIsTab
        MasksTab
        TracksTab
        EditTracksMenu
        AnnotationSelection = []
        MaskPickPoint = []
        EditContoursMenu
        SaveMasksMenu
        ImageMenu
        DefineROIMenu
        ImageROIMenu
        BrowserROIMenu
        SaveProjectMenu
        DrawingROI = false
        GestureFrame = []
        MeasurementsVisible = false
        KeyboardView
        KeyboardState = struct()
        KeyboardSelection = {}
        KeyboardGeneration = 0
        KeyboardFocusRequest = 0
        JumpKeys = {'l','m'}
        NavigationMode = 'none'
        ZoomButton
        PanButton
        ResetButton
        JumpBackMenu
        JumpForwardMenu
        ShortcutFigure = []
        LoadedObjects = struct('object',{},'variables',{},'kind',{})
        RecentMenu
        RecentCommands = {}
        ClearRecentCommand
        RecentClassifiersMenu
        RecentClassifierCommands = {}
        ClearRecentClassifiersCommand
        ClassifierSources = struct('object',{},'path',{})
        ProjectSources = {}
        PreviewTimer = []
        PendingPreview = []
        ConstructionComplete = true % Existing live viewers predate this startup flag.
        SessionParticipates = false
        SettingsWindow = []
        ObjectsTabs
        ObjectsBrowserTab
        ObjectsRoot
        ObjectsPage
        MasksPage
        TracksPage
        ObjectsSync = false
        DisplayTools
        HistogramButton
        HistogramRequested = []
        PresetClipboard = []
        PresetCommands = {}
        PresetItems = gobjects(0)
        PresetButton
        PresetMenu
        ImageTabs
        ImageTabStrip
        NextImageTabId = 0
        ImageTabRevision = 0
        ImageViews = struct('tab',{},'project',{},'position',{},'zone',{}, ...
            'frame',{},'channel',{},'overlay',{},'xlim',{},'ylim',{})
        ActiveImageView = 0
        SwitchingImageView = false
    end
    methods
        function obj = Viewer(project, visibility, layoutFile, autoSave,recentFile,recentPipelineFile,recentClassifierFile,provider,budget)
            if nargin<8, provider = @detecdivui.AssistantIntent.mock; end
            if nargin<9, budget = detecdivui.AssistantIntent.defaultBudget(); end
            obj.AssistantProvider = provider; obj.AssistantBudget = budget;
            obj.ConstructionComplete = false;
            startup = detecdivui.startupGuard('begin');
            construction = onCleanup(@()obj.finishConstruction(startup));
            if nargin < 1, project = []; end
            if nargin < 2, visibility = 'on'; end
            if nargin < 5, recentFile = fullfile(prefdir,'recentProjects.mat'); end
            if nargin < 6, recentPipelineFile = fullfile(prefdir,'recentPipelines.mat'); end
            if nargin < 7, recentClassifierFile = fullfile(prefdir,'recentClassifiers.mat'); end
            obj.RecentProjects = detecdivui.RecentProjects(recentFile);
            obj.RecentClassifiers = detecdivui.RecentClassifiers(recentClassifierFile);
            obj.Hub=detecdivui.HubConnection(); obj.Hub.OnChanged=detecdivui.Callback(obj,'hubChanged');
            obj.Session = detecdivui.Session();
            obj.Host = detecdivui.DockingHost(layoutFile,autoSave);
            obj.Host.OnClosed = detecdivui.Callback(obj,'delete');
            obj.Figure = obj.Host.widgetFigure('Image');
            [~,specialKeys] = detecdiv_prefs_get_shortcuts();
            if numel(specialKeys{3}) == 2 && numel(unique(lower(string(specialKeys{3})))) == 2 && ...
                    all(cellfun(@(key)~isempty(key),specialKeys{3}))
                obj.JumpKeys = cellfun(@lower,specialKeys{3},'UniformOutput',false);
            end
            obj.createMenus();
            imageWorkspace = uigridlayout(obj.Figure,[2 1]);
            imageWorkspace.Padding = [0 0 0 0]; imageWorkspace.RowSpacing = 0;
            imageWorkspace.RowHeight = {30,'1x'};
            obj.ImageTabStrip = uihtml(imageWorkspace,'Tag','image-tab-strip', ...
                'HTMLSource',fullfile(fileparts(mfilename('fullpath')),'imageTabs.html'), ...
                'DataChangedFcn',@(~,event)obj.imageTabEvent(event.Data));
            % Native tabs retain navigation handles; the visible header adds
            % accessible close buttons without moving the image axes.
            obj.ImageTabs = uitabgroup(obj.Figure,'Tag','image-tabs','Visible','off', ...
                'SelectionChangedFcn',@(~,~)obj.imageTabSelected());
            uitab(obj.ImageTabs,'Title','Image','Tag','empty-image-tab');
            obj.syncImageTabStrip();
            root = uigridlayout(imageWorkspace,[4 1]);
            root.RowHeight = {32,'1x',24,0};
            root.Padding = [8 6 8 6];
            root.BackgroundColor = [0.95 0.96 0.97];
            location = uigridlayout(root,[1 4]);
            location.ColumnWidth = {100,'1x',100,130}; location.Padding = [0 0 0 0];
            obj.Back = uibutton(location,'Text','← FOV','Enable','off', ...
                'Tag','parent-fov','Tooltip','Return to the parent FOV', ...
                'ButtonPushedFcn',@(~,~)obj.returnToPosition());
            obj.Crumb = uilabel(location,'Text','', ...
                'Interpreter','none','FontSize',12,'Tag','breadcrumb');
            obj.LoadImage = uibutton(location,'Text','Load Image','Enable','off', ...
                'Tag','load-image','Tooltip','Load the selected FOV or ROI on demand', ...
                'ButtonPushedFcn',@(~,~)obj.loadCurrentImage());
            obj.RelinkImage = uibutton(location,'Text','Relink Raw Data...','Visible','off', ...
                'Tag','relink-raw-data','Tooltip','Locate raw data using the existing project relink helper', ...
                'ButtonPushedFcn',@(~,~)obj.relinkRawData());
            nav = uigridlayout(obj.Host.widgetFigure('Projects'),[3 1]);
            nav.Padding = [4 4 4 4];
            nav.RowHeight = {'1x',168,22};
            obj.ProjectBrowser = uihtml(nav,'Tag','projects-browser', ...
                'HTMLSource',fullfile(fileparts(mfilename('fullpath')),'projectBrowser.html'), ...
                'DataChangedFcn',{@detecdivui.Callback.eventWithSource, ...
                    detecdivui.Callback(obj,'projectBrowserEvent')});
            browserMenu = uicontextmenu(obj.Host.widgetFigure('Projects'));
            obj.BrowserROIMenu = uimenu(browserMenu,'Text','Define ROIs...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.openROITool());
            obj.ProjectBrowser.ContextMenu = browserMenu;
            details = uipanel(nav,'Title','Project','Tag','project-details');
            obj.DetailsPanel = details;
            info = uigridlayout(details,[4 1]);
            info.Padding = [6 4 6 4]; info.RowHeight = {22,54,'1x',26};
            obj.ProjectName = uilabel(info,'Text','—','FontWeight','bold', ...
                'Interpreter','none','Tag','project-name');
            pathRow = uigridlayout(info,[1 2]); pathRow.Padding = [0 0 0 0];
            pathRow.ColumnWidth = {'1x',48};
            obj.ProjectPath = uitextarea(pathRow,'Value',{'—'},'Editable','off', ...
                'Tag','project-path','Tooltip','Project folder');
            obj.CopyPath = uibutton(pathRow,'Text','Copy','Enable','off', ...
                'Tag','copy-project-path','Tooltip','Copy the project folder path', ...
                'ButtonPushedFcn',@(~,~)obj.copyProjectPath());
            obj.ProjectInfo = uitable(info,'Data',cell(0,2),'ColumnName',{}, ...
                'ColumnWidth',{105,'auto'},'RowName',{},'Tag','project-information', ...
                'ColumnEditable',[false false],'Visible','off');
            obj.ProjectInfo.Layout.Row = 3;
            obj.ProjectPipelinesButton = uibutton(info,'Text','Linked Pipelines','Tag','project-linked-pipelines', ...
                'Enable','off','Tooltip','Browse this project’s pipelines and their runs', ...
                'ButtonPushedFcn',@(~,~)obj.showProjectRuns());
            obj.ProjectPipelinesButton.Layout.Row = 3;
            projectStatus = uilabel(nav,'Text','','Tag','projects-status');
            obj.ProjectProgress = detecdivui.Progress(nav,projectStatus,'projects-progress');
            canvas = uigridlayout(root,[3 1]);
            canvas.RowHeight = {0,'1x',60}; canvas.Padding = [0 0 0 0]; canvas.RowSpacing = 0;
            obj.AnnotationBar = uigridlayout(canvas,[1 3],'Visible','off','Tag','image-annotation-toolbar');
            obj.AnnotationBar.Padding = [0 0 0 4]; obj.AnnotationBar.ColumnSpacing = 4;
            obj.AnnotationBar.ColumnWidth = {62,62,'1x'};
            obj.MaskModeButton = uibutton(obj.AnnotationBar,'Text','Masks', ...
                'Tooltip','Select and paint frame-local mask labels', ...
                'ButtonPushedFcn',@(~,~)obj.openContourTool());
            obj.TrackModeButton = uibutton(obj.AnnotationBar,'Text','Tracks', ...
                'Tooltip','Select and edit track identities across frames', ...
                'ButtonPushedFcn',@(~,~)obj.openTracksTool());
            obj.MaskBar = uigridlayout(obj.AnnotationBar,[1 3]);
            obj.MaskBar.Padding = [0 0 0 0]; obj.MaskBar.ColumnSpacing = 4;
            obj.MaskBar.ColumnWidth = {84,52,78};
            obj.ImageGrid = uigridlayout(canvas,[1 1]); obj.ImageGrid.Padding = [0 0 0 0];
            obj.ImageGrid.ColumnSpacing = 8;
            obj.Axes = uiaxes(obj.ImageGrid,'Color',[0.07 0.09 0.11],'Tag','image-view','Toolbar',[]);
            obj.ImageAxes = obj.Axes;
            obj.ImageMenu = uicontextmenu(obj.Figure);
            obj.ImageROIMenu = uimenu(obj.ImageMenu,'Text','Define ROIs...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.openROITool());
            uimenu(obj.ImageMenu,'Text','Edit Masks...','MenuSelectedFcn',@(~,~)obj.openContourTool());
            uimenu(obj.ImageMenu,'Text','Edit Tracks...','MenuSelectedFcn',@(~,~)obj.openTracksTool());
            uimenu(obj.ImageMenu,'Text','Export Movie...','Separator','on','MenuSelectedFcn',@(~,~)obj.openMovieExport());
            uimenu(obj.ImageMenu,'Text','Measure Intensity...','MenuSelectedFcn',@(~,~)obj.openMeasurements());
            obj.Axes.ContextMenu = obj.ImageMenu;
            obj.Axes.XTick = []; obj.Axes.YTick = [];
            timeline = uigridlayout(canvas,[2 5]);
            timeline.RowHeight = {26,20};
            timeline.ColumnWidth = {32,32,80,'1x',90}; timeline.Padding = [0 0 0 0];
            obj.Previous = uibutton(timeline,'Text','‹','Enable','off', ...
                'Tag','previous-frame','Tooltip','Previous frame (Left Arrow)', ...
                'ButtonPushedFcn',@(~,~)obj.stepFrame(-1));
            obj.Next = uibutton(timeline,'Text','›','Enable','off', ...
                'Tag','next-frame','Tooltip','Next frame (Right Arrow)', ...
                'ButtonPushedFcn',@(~,~)obj.stepFrame(1));
            obj.Frame = uieditfield(timeline,'numeric','Value',1,'Limits',[1 Inf], ...
                'RoundFractionalValues','on','Enable','off','Tag','frame-number', ...
                'Tooltip','Frame number','ValueChangedFcn',@(src,~)obj.setFrame(src.Value));
            obj.FrameCount = uilabel(timeline,'Text','/ 1');
            obj.FrameCount.Layout.Column = 5;
            navigation = uigridlayout(timeline,[1 4]); navigation.Layout.Row = 1; navigation.Layout.Column = 4;
            navigation.Padding = [0 0 0 0]; navigation.ColumnSpacing = 4;
            navigation.ColumnWidth = {'1x',56,52,56};
            obj.ZoomButton = uibutton(navigation,'state','Text','Zoom','Enable','off','Tag','image-zoom', ...
                'Tooltip','Drag a rectangle to zoom; scroll to zoom at the pointer', ...
                'ValueChangedFcn',@(src,~)obj.navigationButton('zoom',src.Value)); obj.ZoomButton.Layout.Column = 2;
            obj.PanButton = uibutton(navigation,'state','Text','Pan','Enable','off','Tag','image-pan', ...
                'Tooltip','Drag to move the image; click Pan again to return to selection', ...
                'ValueChangedFcn',@(src,~)obj.navigationButton('pan',src.Value));
            obj.ResetButton = uibutton(navigation,'Text','Reset','Enable','off','Tag','image-reset', ...
                'Tooltip','Fit the complete image (0)','ButtonPushedFcn',@(~,~)obj.resetView());
            obj.TimeSlider = uislider(timeline,'Limits',[1 2],'Value',1, ...
                'MajorTicks',[],'MinorTicks',[],'Enable','off','Tag','time-slider', ...
                'Tooltip','Browse frames', ...
                'ValueChangingFcn',@(~,event)obj.queuePreview('frame',event.Value), ...
                'ValueChangedFcn',@(src,~)obj.setFrame(round(src.Value)));
            obj.TimeSlider.Layout.Row = 2; obj.TimeSlider.Layout.Column = [1 5];
            displayRoot = uigridlayout(obj.Host.widgetFigure('Display'),[1 1]);
            displayRoot.Padding = [0 0 0 0];
            obj.DisplayRoot = displayRoot;
            % Selection tokens retain controller state, never a second visible
            % tab strip below the native dockable document header.
            obj.DisplayTabs = uitabgroup(obj.Host.widgetFigure('Display'),'Tag','display-tabs','Visible','off');
            uitab(obj.DisplayTabs,'Title','Display');
            displayPanel = uipanel(displayRoot,'BorderType','none','Tag','display-page');
            obj.DisplayPage = displayPanel;
            tools = uigridlayout(displayPanel,[13 1]); obj.DisplayTools = tools;
            tools.RowSpacing = 6; tools.Scrollable = 'on';
            tools.RowHeight = {22,'1x',28,28,0,150,0,28,28,0,28,22,22};
            heading = uigridlayout(tools,[1 3]); heading.Padding = [0 0 0 0]; heading.ColumnWidth = {42,'1x',45};
            uilabel(heading,'Text','Layers','FontWeight','bold');
            obj.OverlayChannels = uicheckbox(heading,'Text','Overlay channels','Value',true, ...
                'Enable','off','Tag','display-overlay','Tooltip','Combine channels when checked; show them side by side when unchecked. Masks appear on every panel.', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('presentation'));
            obj.HistogramButton = uibutton(heading,'state','Text','Hist.','Value',true,'Enable','off', ...
                'Tag','display-histogram-toggle','Tooltip','Show or hide the detailed histogram', ...
                'ValueChangedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','histogramVisibility')});
            obj.LayerTable = detecdivui.LayerTable(tools);
            obj.LayerTable.OnEdit = detecdivui.Callback(obj,'widgetEvent','layerEdit');
            active = uigridlayout(tools,[1 3]); active.Padding = [0 0 0 0]; active.ColumnSpacing = 4;
            active.ColumnWidth = {'1x','1x',82};
            % Retain the legacy channel state/callback bridge outside the
            % visible layout. The Layers table is the active-layer selector.
            obj.Channels = uidropdown(obj.Host.widgetFigure('Display'),'Items',{'—'},'ItemsData',1,'Visible','off', ...
                'Enable','off','Tag','channels','Tooltip','Select the layer to adjust', ...
                'ValueChangedFcn',@(~,~)obj.render());
            uibutton(active,'Text','Solo','Tag','solo-layer','Tooltip','Show only the active layer', ...
                'ButtonPushedFcn',@(~,~)obj.soloLayer());
            uibutton(active,'Text','Fit','Tooltip','Fit the complete image to the viewport', ...
                'Tag','fit-image','ButtonPushedFcn',@(~,~)obj.resetView());
            obj.PresetButton = uibutton(active,'Text','Presets...','Tag','display-presets','Enable','off', ...
                'Tooltip','Copy, paste, save or load display settings by layer name', ...
                'ButtonPushedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'showDisplayPresets')});
            obj.PresetMenu = uicontextmenu(obj.Host.widgetFigure('Display'));
            actions = {'copy','paste','save','load'};
            labels = {'Copy Display Preset','Paste Display Preset','Save Display Preset...','Load Display Preset...'};
            for k = 1:numel(actions)
                obj.PresetItems(k) = uimenu(obj.PresetMenu,'Text',labels{k},'Enable','off', ...
                    'MenuSelectedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'displayPreset',actions{k})});
            end
            obj.PresetButton.ContextMenu = obj.PresetMenu;
            obj.LayerKind = uidropdown(tools,'Items',{'Intensity','Labels'},'Enable','off', ...
                'Tag','layer-kind','Tooltip','Labels requires an integer label map', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('kind'));
            obj.MaskOptions = uigridlayout(tools,[1 2]); obj.MaskOptions.Padding = [0 0 0 0];
            obj.MaskOptions.ColumnWidth = {'1x',54}; obj.MaskOptions.Visible = 'off';
            obj.MaskStyle = uidropdown(obj.MaskOptions,'Items',{'Fill','Contours','Fill + Contours'}, ...
                'Tag','mask-style','Tooltip','Label layer appearance', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('mask-style'));
            obj.MaskWidth = uieditfield(obj.MaskOptions,'numeric','Value',1,'Limits',[0 Inf], ...
                'Tag','mask-width','Tooltip','Contour line width in points', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('mask-style'));
            obj.Histogram = detecdivui.HistogramView(tools);
            obj.Histogram.OnEdit = detecdivui.Callback(obj,'widgetEvent','layerEdit');
            limits = uigridlayout(tools,[1 2]); limits.Padding = [0 0 0 0]; limits.Visible = 'off';
            limits.ColumnWidth = {'1x','1x'};
            obj.MinField = uieditfield(limits,'numeric','Value',0,'Enable','off', ...
                'Tag','contrast-min','Tooltip','Minimum intensity in source units', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('limits'));
            obj.MaxField = uieditfield(limits,'numeric','Value',1,'Enable','off', ...
                'Tag','contrast-max','Tooltip','Maximum intensity in source units', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('limits'));
            obj.ContrastSlider = uislider(tools,'range','Limits',[0 1],'Value',[0 1], ...
                'Enable','off','MajorTicks',[],'MinorTicks',[],'Tag','contrast-range', ...
                'Tooltip','Adjust contrast for the active layer', ...
                'ValueChangingFcn',@(~,event)obj.queuePreview('contrast',event.Value), ...
                'ValueChangedFcn',@(~,~)obj.editLayer('range'));
            obj.AutoButton = uibutton(tools,'Text','Auto','Enable','off','Tag','auto-contrast', ...
                'Tooltip','Set contrast from this frame and keep it while browsing', ...
                'ButtonPushedFcn',@(~,~)obj.editLayer('auto'));
            opacity = uigridlayout(tools,[1 2]); opacity.Padding = [0 0 4 0]; opacity.ColumnWidth = {43,'1x'};
            opacity.Visible = 'off';
            uilabel(opacity,'Text','Weight');
            obj.OpacitySlider = uislider(opacity,'Limits',[0 1],'Value',1,'Enable','off', ...
                'MajorTicks',[0 1],'Tag','layer-opacity','Tooltip','Active layer opacity / intensity weight', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('opacity'));
            color = uigridlayout(tools,[1 2]); color.Padding = [0 0 0 0];
            color.ColumnWidth = {34,'1x'};
            obj.ColorPicker = uicolorpicker(color,'Value',[1 1 1],'Enable','off','Tag','layer-color-picker', ...
                'Tooltip','Choose the active layer color', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('picker'));
            obj.ColorField = uidropdown(color,'Items',{'1 1 1','1 0 0','0 1 0','0 0 1', ...
                'parula','turbo','gray','hot','jet','hsv'},'Editable','on','Enable','off','Value','1 1 1', ...
                'Tag','layer-color','Tooltip','RGB triplet or score colormap; Labels for label colors', ...
                'ValueChangedFcn',@(~,~)obj.editLayer('color'));
            obj.Overlays = uicheckbox(tools,'Text','ROI outlines','Value',true, ...
                'Enable','off','Tag','reference-zones', ...
                'Tooltip','Show reference ROI rectangles; positions are not drift-corrected', ...
                'ValueChangedFcn',@(src,~)obj.setOutlines(src.Value));
            displayStatus = uilabel(tools,'Text','','Tag','display-status');
            obj.DisplayProgress = detecdivui.Progress(tools,displayStatus,'display-progress');
            displayPanel.SizeChangedFcn = {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','displayResize')};
            obj.Status = uilabel(root,'Text','Ready','Interpreter','none','Tag','status');
            obj.Progress = detecdivui.Progress(root,obj.Status,'image-progress');
            obj.KeyboardView = uihtml(root,'Tag','image-keyboard', ...
                'HTMLSource',fullfile(fileparts(mfilename('fullpath')),'imageKeyboard.html'), ...
                'DataChangedFcn',@(~,event)obj.imageKey(event.Data));
            obj.KeyboardView.Layout.Row = 4;
            root.RowHeight = {32,'1x',24,0};
            obj.Pipeline = detecdivui.PipelineWidget(obj.Host.widgetFigure('Pipeline'),recentPipelineFile);
            obj.Classifiers = detecdivui.ClassifierWidget(obj.Host.widgetFigure('Classifier'),obj);
            obj.ensureDataWidget();
            obj.DisplayTabs.SelectionChangedFcn = @(~,~)obj.displayTabSelected();
            obj.rebindCallbacks();
            obj.Host.start(visibility);
            drawnow nocallbacks;
            obj.Axes = detecdivui.ImageAxes.initialize(obj.Axes); obj.ImageAxes = obj.Axes;
            obj.Data.initializeAxes();
            if obj.Host.isWidgetVisible('Data'), obj.ensureDataWidget(); end
            if obj.Host.isWidgetVisible('Objects'), obj.ensureObjectsWidget(); end
            if obj.Host.isWidgetVisible('Measurements'), obj.ensureMeasurements(); obj.Measurements.setActive(true); end
            if iscell(project)
                for k = 1:numel(project), obj.addProject(project{k}); end
            elseif ~isempty(project)
                for k = 1:numel(project), obj.addProject(project(k)); end
            end
            obj.BrowserMenu.Checked = obj.onOff(obj.Host.isWidgetVisible('Projects'));
            obj.ToolsMenu.Checked = obj.onOff(obj.Host.isWidgetVisible('Display'));
            if ~isempty(obj.Host.LastLayoutError), obj.Status.Text = obj.Host.LastLayoutError; end
            obj.Host.syncMenus();
            obj.ConstructionComplete = true;
        end
        function index = addProject(obj,project,discoverRuns,deferView)
            % Add or focus a project; existing projects stay in the tree.
            if nargin < 3, discoverRuns = true; end
            if nargin < 4, deferView = false; end
            assert(isa(project,'shallow') && isscalar(project), ...
                'detecdivui:Project','A shallow project is required.');
            obj.noteSessionContent();
            activity = obj.ProjectProgress.begin('Opening project...'); %#ok<NASGU>
            index = obj.findProject(project);
            issues = {};
            if discoverRuns && (index == 0 || ~isequal(obj.Sessions{index}.Project,project))
                [~,issues] = detecdivui.ProjectRuns.discover(project);
            end
            if index == 0
                obj.Sessions{end+1} = detecdivui.Session(project);
                obj.DisplayModels{end+1} = detecdivui.LayerModel();
                obj.DisplayModels{end}.ReadOverride = detecdivui.Callback(obj,'maskPlane');
                obj.DisplayModels{end}.AnnotationOverride = detecdivui.Callback(obj,'annotationState');
                obj.ViewStates{end+1} = struct('frame',1,'channel','','selectedROI',0);
                obj.ProjectSources{end+1} = '';
                index = numel(obj.Sessions);
            elseif ~isequal(obj.Sessions{index}.Project,project)
                session = obj.Sessions{index}; old = session.Project;
                detecdivui.WorkspaceExposure.forget(old);
                position = session.Position; zone = session.Zone;
                obj.Pipeline.rebindProject(old,project);
                if obj.hasROIWidget(), obj.ROIs.forgetProject(old); end
                session.setProject(project);
                if position > 0 && position <= numel(project.fov)
                    session.selectPosition(position);
                    if zone > 0 && zone <= numel(project.fov(position).roi), session.selectZone(zone); end
                end
                obj.DisplayModels{index}.invalidate();
                for k = 1:numel(obj.ImageViews)
                    if isequal(obj.ImageViews(k).project,old), obj.ImageViews(k).project = project; end
                end
            end
            if ~deferView
                obj.activate(index);
                obj.selectProjectNode();
                obj.refreshView(false);
            end
            detecdivui.WorkspaceExposure.publish(project);
            if ~isempty(issues), obj.widgetEvent('status',strjoin(issues,'; ')); end
        end
        function closeProject(obj,index)
            % Closing removes the UI reference only; scientific data is unchanged.
            if nargin < 2, index = obj.ActiveProject; end
            if index == 0, return; end
            if ~isempty(obj.LayerDialog) && isvalid(obj.LayerDialog) && obj.LayerDialog.Draft.SaveFailed
                obj.LayerDialog.close(); return;
            end
            validateattributes(index,{'numeric'},{'scalar','integer','positive','<=',numel(obj.Sessions)});
            if obj.hasMaskWidget() && ~obj.Masks.resolve(obj.Sessions{index}.Project, ...
                    detecdivui.Callback(obj,'closeProjectHandle',obj.Sessions{index}.Project)), return; end
            if obj.hasMaskWidget()
                if obj.ActiveProject == index, obj.closeContourTool(); obj.closeTracksTool(); end
                obj.Masks.forgetProject(obj.Sessions{index}.Project);
            end
            if obj.hasTracksWidget(), obj.Tracks.forgetProject(obj.Sessions{index}.Project); end
            if ~isempty(obj.AnnotationSelection) && isequal(obj.AnnotationSelection.project,obj.Sessions{index}.Project)
                obj.AnnotationSelection = [];
            end
            activity = obj.ProjectProgress.begin('Closing project...'); %#ok<NASGU>
            active = obj.Session;
            wasActive = index == obj.ActiveProject;
            obj.Pipeline.forgetProject(obj.Sessions{index}.Project);
            if obj.hasROIWidget(), obj.ROIs.forgetProject(obj.Sessions{index}.Project); end
            if ~isempty(obj.Measurements)&&isvalid(obj.Measurements), obj.Measurements.forgetProject(obj.Sessions{index}.Project); end
            obj.storeView();
            obj.forgetImageViews(obj.Sessions{index}.Project);
            if isempty(obj.Sessions{index}.Classifier)
                detecdivui.WorkspaceExposure.forget(obj.Sessions{index}.Project);
            end
            obj.Sessions(index) = []; obj.ViewStates(index) = [];
            if numel(obj.ProjectSources) >= index, obj.ProjectSources(index) = []; end
            obj.DisplayModels(index) = [];
            remaining = find(cellfun(@(session)isequal(session,active),obj.Sessions),1);
            if ~wasActive
                obj.ActiveProject = remaining;
                obj.selectCurrentNode(); obj.refreshProjectInfo();
                if ~isempty(obj.RenderKey)
                    obj.RenderKey = sprintf('%d:%d:%d',remaining,obj.Session.Position,obj.Session.Zone);
                end
                return;
            end
            obj.ActiveProject = 0;
            obj.Session = detecdivui.Session();
            obj.DisplayModel = [];

            if ~isempty(obj.Sessions)
                if isempty(remaining), remaining = min(index,numel(obj.Sessions)); end
                obj.activate(remaining); obj.selectProjectNode();
            end
            obj.refreshView(false);
        end
        function project = openProject(obj,path)
            project = [];
            try
                if nargin < 2
                    [file,folder] = uigetfile( ...
                        {'*.json;*.mat','DetecDiv Projects (*.json, *.mat)'},'Open Project');
                    if isequal(file,0), return; end
                    path = fullfile(folder,file);
                end
                activity = obj.ProjectProgress.begin('Loading project...'); %#ok<NASGU>
                path = detecdivui.RecentProjects.resolve(path);
                [project,message] = shallowLoad(path,'ProgressCallback',@(payload)obj.ProjectProgress.report(payload));
                assert(~isempty(project),'detecdivui:ProjectLoad','Could not open project. %s',char(string(message)));
                obj.addProject(project); obj.ProjectSources{obj.ActiveProject} = path; obj.rememberProject(path);
            catch err
                project = []; obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function classifier = openClassifier(obj,path)
            classifier = [];
            try
                if nargin < 2
                    [file,folder] = uigetfile({'classifier.json;*.mat','DetecDiv classifiers (JSON and MAT)'},'Open Classifier');
                    if isequal(file,0), return; end
                    path = fullfile(folder,file);
                end
                activity = obj.Classifiers.Progress.begin('Loading classifier...'); %#ok<NASGU>
                path = detecdivui.RecentClassifiers.normalizePath(path);
                [classifier,message] = classiLoad(path);
                assert(isa(classifier,'classi') && isscalar(classifier) && isvalid(classifier), ...
                    'detecdivui:ClassifierLoad','Could not open this classifier. %s',char(string(message)));
                obj.Classifiers.add(classifier);
                obj.Status.Text = 'Classifier opened';
                obj.rememberClassifier(path,classifier);
            catch err
                classifier = []; obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function template = openPipeline(obj,path)
            if nargin < 2, template = obj.Pipeline.openTemplate();
            else, template = obj.Pipeline.openTemplate(path); end
            if ~isempty(template), obj.Host.focusWidget('Pipeline'); end
        end
        function ok = rememberClassifier(obj,path,classifier)
            ok = false;
            try
                path = detecdivui.RecentClassifiers.normalizePath(path);
                at = find(arrayfun(@(r)isequal(r.object,classifier),obj.ClassifierSources),1);
                record = struct('object',classifier,'path',path);
                if isempty(at), obj.ClassifierSources(end+1) = record;
                else, obj.ClassifierSources(at) = record; end
                obj.RecentClassifiers.remember(path); ok = true;
            catch err
                message = ['Classifier opened/saved; recent history was not saved: ' err.message];
                obj.Status.Text = message; obj.Status.Tooltip = message;
                obj.Classifiers.annotationStatus(message);
            end
            obj.refreshRecentClassifiersMenu();
        end
        function classifier = openRecentClassifier(obj,path)
            classifier = [];
            try
                path = detecdivui.RecentClassifiers.normalizePath(path);
                % Prefer the currently selected snapshot when explicit Open
                % has loaded several independent handles from the same file.
                candidates = fliplr(obj.Classifiers.Classifiers);
                if ~isempty(obj.Classifiers.Current), candidates = [{obj.Classifiers.Current} candidates]; end
                for item = candidates
                    c = item{1}; if ~isvalid(c), continue; end
                    source = '';
                    at = find(arrayfun(@(r)isequal(r.object,c),obj.ClassifierSources),1);
                    if ~isempty(at), source = obj.ClassifierSources(at).path;
                    elseif ~isempty(c.datasetFile)
                        source = fullfile(c.path,'classifier.json');
                    elseif ~isempty(c.path) && ~isempty(c.strid)
                        [folder,name] = c.getPath(); source = fullfile(folder,[name '_classification.mat']);
                    end
                    if isempty(source) || ~detecdivui.RecentClassifiers.samePath(source,path), continue; end
                    if ~isequal(obj.Session.Classifier,c)
                        index = 0;
                        session = find(cellfun(@(s)isequal(s.Classifier,c),obj.Sessions),1);
                        if ~isempty(session), index = obj.Sessions{session}.Zone; end
                        obj.showClassifierROI(c,index);
                    end
                    obj.Host.focusWidget('Classifier'); obj.rememberClassifier(path,c); classifier = c; return;
                end
                classifier = obj.openClassifier(path);
            catch err
                obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function showClassifierROI(obj,classifier,index)
            % Share canonical ROI handles with the existing image/editing
            % controllers through a transient Session projection only.
            k = find(cellfun(@(s)~isempty(s.Classifier) && isequal(s.Classifier,classifier),obj.Sessions),1);
            if isempty(k)
                obj.Sessions{end+1} = detecdivui.Session(classifier);
                obj.DisplayModels{end+1} = detecdivui.LayerModel();
                obj.DisplayModels{end}.ReadOverride = detecdivui.Callback(obj,'maskPlane');
                obj.DisplayModels{end}.AnnotationOverride = detecdivui.Callback(obj,'annotationState');
                obj.ViewStates{end+1} = struct('frame',1,'channel','','selectedROI',0);
                obj.ProjectSources{end+1} = ''; k = numel(obj.Sessions);
            elseif ~isequal(obj.Sessions{k}.Project.fov(1).roi,classifier.roi)
                obj.forgetImageViews(obj.Sessions{k}.Project);
                obj.Sessions{k}.Project.fov(1).roi = classifier.roi;
                obj.DisplayModels{k}.invalidate();
            end
            obj.activate(k); obj.Session.selectPosition(1);
            [~,available] = obj.Session.zoneItems();
            if index == 0 && ~isempty(available), index = available(1); end
            obj.Session.selectZone(index); obj.SelectedZone = index;
            obj.Classifiers.selectROI(classifier,index);
            obj.refreshView(index > 0);
        end
        function prepareClassifierSave(obj,classifier)
            if obj.hasMaskWidget(), obj.Masks.saveDrafts(classifier.roi); end
        end
        function refreshSavedClassifier(obj,classifier)
            % classiSave rewrites ROI files and clears the in-memory image caches.
            if obj.hasMaskWidget(), obj.Masks.forgetCleanSource(classifier.roi); end
            if obj.ImageRequested && isequal(obj.Session.Classifier,classifier) && obj.Session.Zone > 0
                obj.loadCurrentImage();
            end
        end
        function ok = resolveClassifierEdits(obj,classifier,callback)
            ok = true;
            if obj.hasMaskWidget()
                ok = obj.Masks.resolve([],callback,classifier.roi);
            end
        end
        function annotationSaved(obj,source)
            if ~isempty(obj.Classifiers) && isvalid(obj.Classifiers), obj.Classifiers.annotationChanged(source); end
        end
        function annotationMetadataSaved(obj,source)
            if obj.hasMaskWidget(), obj.Masks.forgetCleanSource(source); end
            if obj.Session.Zone > 0 && isequal(obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone),source)
                obj.loadCurrentImage();
            end
        end
        function yes = annotationEditingAllowed(obj,source)
            classifier = obj.Session.Classifier;
            if nargin > 1
                classifier = [];
                for c = reshape(obj.Classifiers.Classifiers,1,[])
                    if any(arrayfun(@(r)isequal(r,source),c{1}.roi)), classifier = c{1}; break; end
                end
            end
            yes = isempty(classifier) || obj.Classifiers.canEditDataset(classifier);
        end
        function target = annotationTarget(obj,provider)
            c = obj.contourContext();
            assert(~isempty(c.roi),'detecdivui:AnnotationROI','Select and load a ROI first.');
            target = detecdivui.AnnotationTarget.describe(c.roi,provider,obj.Session.Classifier);
        end
        function yes = annotationLayerEditable(obj,provider)
            c = obj.contourContext(); yes = false;
            if isempty(c.roi) || ~any(strcmp(c.masks,provider)), return; end
            target = obj.annotationTarget(provider);
            yes = obj.annotationEditingAllowed() && target.editable && numel(target.families)<=1;
        end
        function assertAnnotationLayer(obj,source,provider)
            assert(detecdivui.MaskDraft.isLabel(source,provider),'detecdivui:AnnotationLayer','Select a mask layer in Display first.');
            assert(isempty(obj.LayerDialog) || ~isvalid(obj.LayerDialog) || ~obj.LayerDialog.Draft.SaveFailed, ...
                'detecdivui:AnnotationLayerSave','Retry the incomplete layer save before editing annotations.');
            assert(obj.annotationEditingAllowed(source),'detecdivui:ClassifierReview','Switch this classifier to Edit first.');
            classifier = [];
            if ~isempty(obj.Session.Classifier) && any(arrayfun(@(r)isequal(r,source),obj.Session.Classifier.roi))
                classifier = obj.Session.Classifier;
            end
            target = detecdivui.AnnotationTarget.describe(source,provider,classifier);
            assert(target.editable,'detecdivui:AnnotationGT','Select this classifier''s GT layer to edit; predictions remain read-only.');
            assert(numel(target.families)<=1,'detecdivui:AnnotationShared', ...
                'Separate the tracking results into dedicated mask layers before editing.');
        end
        function prepareAnnotationLayer(obj,painting)
            if nargin < 2, painting = false; end
            c=obj.contourContext();
            assert(~isempty(c.roi) && ~isempty(c.masks),'detecdivui:AnnotationROI','Load a ROI with a mask layer first.');
            provider=obj.activeLayer();
            if ~any(strcmp(c.masks,provider))
                editable=cellfun(@(name)obj.annotationLayerEditable(name),c.masks);
                at=find(editable,1);
                assert(~isempty(at),'detecdivui:AnnotationLayer','Select an editable GT or dedicated mask layer in Display.');
                provider=c.masks{at};
            end
            obj.assertAnnotationLayer(c.roi,provider);
            index = find(strcmp({obj.DisplayModel.Layers.name},provider),1);
            layer = obj.DisplayModel.Layers(index);
            refresh = ~layer.visible || ~strcmp(provider,obj.activeLayer());
            if painting
                style = obj.DisplayModel.labelStyle(index);
                if layer.opacity == 0
                    obj.DisplayModel.setOpacity(index,.45);
                    refresh = true;
                end
                if strcmp(style.mode,'Contours')
                    obj.DisplayModel.setLabelStyle(index,'Fill + Contours',style.width);
                    refresh = true;
                end
            end
            if refresh, obj.selectDisplayLayer(provider); end
        end
        function dialog = createAnnotationLayers(obj,newResult)
            if nargin<2, newResult=''; end
            dialog = [];
            try
                c = obj.contourContext(); provider = obj.activeLayer();
                assert(~isempty(c.roi) && any(strcmp(c.masks,provider)),'detecdivui:AnnotationLayer','Select a mask layer in Display first.');
                assert(obj.annotationEditingAllowed(),'detecdivui:ClassifierReview','Switch to Edit before creating mask layers.');
                if obj.hasMaskWidget() && ~obj.Masks.resolve([],detecdivui.Callback(obj,'createAnnotationLayers',newResult),c.roi), return; end
                if ~isempty(obj.LayerDialog) && isvalid(obj.LayerDialog)
                    assert(~obj.LayerDialog.Draft.SaveFailed,'detecdivui:AnnotationLayerSave','Retry the incomplete layer save first.');
                    delete(obj.LayerDialog);
                end
                [~,status] = score_getCellModel(c.roi);
                assert(ismember(status,{'ok','missing'}),'detecdivui:AnnotationModel','Cannot read this ROI tracking model.');
                keep = uint32(0); model = c.roi.cellModel;
                if ~isempty(obj.Session.Classifier)
                    spec = annotationManager.specForClassifier(obj.Session.Classifier);
                    for component=reshape(spec.components,1,[])
                        [at,id] = cellModel.familyIndex(model,component.groundTruth.family);
                        if ~isempty(at) && strcmp(model.families.mask_provider{at},provider), keep=id; break; end
                    end
                end
                if strcmp(newResult,'new')
                    answer = inputdlg('Tracking result name','New Tracking Result',1,{[provider ' tracks']});
                    if isempty(answer), return; end
                    newResult = answer{1}; assert(~isempty(strtrim(newResult)),'detecdivui:AnnotationName','Enter a tracking result name.');
                end
                draft = detecdivui.AnnotationLayerDraft(c.roi,provider,'KeepFamily',keep,'NewResult',newResult);
                dialog = detecdivui.AnnotationLayersDialog(obj,draft); obj.LayerDialog = dialog;
            catch err, obj.widgetEvent('status',err.message);
            end
        end
        function openAnnotations(obj)
            obj.openObjects();
        end
        function openMasksTool(obj)
            obj.openContourTool();
        end
        function openMovieExport(obj)
            try
                assert(obj.Session.Position>0,'detecdivui:ExportSource','Select an image first.');
                if ~obj.ImageRequested, obj.loadCurrentImage(); end
                obj.closeROITool();
                if isempty(obj.MovieExport)||~isvalid(obj.MovieExport)
                    obj.MovieTab=uitab(obj.DisplayTabs,'Title','Export Movie','Tag','movie-tab');
                    obj.MoviePage=obj.toolPage(obj.DisplayRoot,'movie-page');
                    obj.MovieExport=detecdivui.MovieExportWidget(obj.MoviePage,obj);
                    obj.MovieExport.Progress.Route=detecdivui.Callback(obj,'widgetEvent','progressOwner','Display');
                end
                obj.MovieTab.Parent=obj.DisplayTabs; obj.DisplayTabs.SelectedTab=obj.MovieTab;
                obj.MovieExport.setContext(); obj.syncDisplayPages(); obj.Host.focusWidget('Display'); obj.Host.show();
            catch err
                obj.widgetEvent('status',err.message);
            end
        end
        function closeMovieExport(obj)
            if ~isempty(obj.MovieTab)&&isvalid(obj.MovieTab), obj.MovieTab.Parent=[]; end
            obj.syncDisplayPages();
        end
        function progress=movieProgress(obj)
            progress=obj.progressOwner('Display');
        end
        function connectHub(obj)
            obj.Hub.connect(obj.Figure);
        end
        function hubChanged(obj)
            obj.Status.Text=obj.Hub.Message; obj.Status.Tooltip=obj.Hub.Message;
            obj.syncConnectionToolbar();
            if ~isempty(obj.MovieExport)&&isvalid(obj.MovieExport), obj.MovieExport.refreshHub(); end
        end
        function sources=movieSources(obj,scope)
            sources=struct('session',{},'model',{},'position',{},'zone',{},'frame',{},'channel',{},'overlay',{},'outlines',{},'viewport',{});
            if obj.Session.Position==0, return; end
            obj.rememberImageView();
            if strcmp(scope,'current')
                states=struct('project',obj.Session.Project,'position',obj.Session.Position,'zone',obj.Session.Zone, ...
                    'frame',obj.Frame.Value,'channel',obj.Channels.Items{obj.Channels.Value},'overlay',obj.OverlayChannels.Value, ...
                    'xlim',obj.Axes.XLim,'ylim',obj.Axes.YLim);
            elseif strcmp(scope,'open')
                states=obj.ImageViews([obj.ImageViews.zone]>0);
            else
                states=obj.ImageViews([]); [~,indices]=obj.Session.zoneItems();
                for index=indices
                    at=find(arrayfun(@(s)isequal(s.project,obj.Session.Project)&&s.position==obj.Session.Position&&s.zone==index,obj.ImageViews),1);
                    if ~isempty(at)
                        states(end+1)=obj.ImageViews(at); %#ok<AGROW>
                    else
                        states(end+1)=struct('tab',[],'project',obj.Session.Project,'position',obj.Session.Position,'zone',index, ...
                            'frame',1,'channel','','overlay',obj.OverlayChannels.Value,'xlim',[],'ylim',[]); %#ok<AGROW>
                    end
                end
            end
            for state=reshape(states,1,[])
                at=find(cellfun(@(s)isequal(s.Project,state.project),obj.Sessions),1);
                if isempty(at), continue; end
                sources(end+1)=struct('session',obj.Sessions{at},'model',obj.DisplayModels{at}, ...
                    'position',state.position,'zone',state.zone,'frame',state.frame,'channel',state.channel, ...
                    'overlay',state.overlay,'outlines',obj.Overlays.Value,'viewport',[state.xlim state.ylim]); %#ok<AGROW>
            end
        end
        function refreshClassifierAccess(obj)
            if ~isempty(obj.Session.Classifier) && ~obj.annotationEditingAllowed()
                obj.closeContourTool(); obj.closeTracksTool();
            end
            obj.EditContoursMenu.Enable = obj.onOff(obj.Session.Zone > 0 && obj.annotationEditingAllowed());
            obj.EditTracksMenu.Enable = obj.EditContoursMenu.Enable;
            obj.SaveMasksMenu.Enable = obj.onOff(obj.annotationEditingAllowed() && obj.hasMaskWidget() && obj.Masks.dirty());
            obj.updateImageContext(); obj.refreshKeyboard();
            if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.onRender(); end
        end
        function selected = selectDisplayLayer(obj,name)
            index = find(strcmp({obj.DisplayModel.Layers.name},name),1); selected = ~isempty(index);
            if ~selected, return; end
            obj.Channels.Value = index; obj.DisplayModel.setVisible(index,true); obj.render();
        end
        function openAssistant(obj)
            obj.ensureAssistant();
            obj.Host.focusWidget('Assistant');
        end
        function target = assistantTarget(obj)
            session = obj.Session;
            target = [];
            if isempty(session.Project), return; end
            position = session.Position; zone = session.Zone;
            roi = [];
            if zone > 0, roi = session.Project.fov(position).roi(zone); end
            target = struct('session',session,'project',session.Project,'position',position,'zone',zone, ...
                'roi',roi);
        end
        function state = agentState(obj)
            % Snapshot in-memory metadata without requesting image data or contacting Hub.
            projects = struct('index',{},'name',{},'path',{},'fovs',{});
            for k = 1:numel(obj.Sessions)
                session = obj.Sessions{k};
                if ~isempty(session.Classifier) || isempty(session.Project), continue; end
                project = session.Project;
                projects(end+1) = struct('index',k,'name',char(string(project.io.file)), ...
                    'path',fullfile(char(string(project.io.path)),char(string(project.io.file))), ...
                    'fovs',numel(project.fov)); %#ok<AGROW>
            end
            session = obj.Session;
            [fovNames,fovIndices] = session.positionItems();
            [roiNames,roiIndices] = session.zoneItems();
            project = '';
            if ~isempty(session.Project), project = char(string(session.Project.io.file)); end
            classifier = '';
            if ~isempty(session.Classifier), classifier = char(string(session.Classifier.strid)); end
            layers = struct('name',{},'kind',{},'visible',{});
            frame = [];
            if obj.ImageRequested && ~isempty(obj.DisplayModel)
                frame = obj.Frame.Value;
                allLayers = obj.DisplayModel.Layers;
                layers = struct('name',{allLayers.name},'kind',{allLayers.kind},'visible',{allLayers.visible});
            end
            runs = struct('id',{},'pipeline',{},'status',{});
            if isempty(session.Classifier)
                for run = reshape(detecdivui.ProjectRuns.cached(session.Project),1,[])
                    runs(end+1) = struct('id',run.runId,'pipeline',detecdivui.ProjectRuns.pipelineName(run), ...
                        'status',run.status); %#ok<AGROW>
                end
            end
            classifiers = cellfun(@(model)char(string(model.strid)),obj.Classifiers.Classifiers,'UniformOutput',false);
            state = struct('projects',projects,'activeProject',project,'projectIndex',obj.ActiveProject, ...
                'fov',session.Position,'roi',session.Zone,'breadcrumb',session.breadcrumb(), ...
                'fovNames',{fovNames},'fovIndices',fovIndices,'roiNames',{roiNames},'roiIndices',roiIndices, ...
                'frame',frame,'activeLayer',obj.activeLayer(),'layers',{num2cell(layers)}, ...
                'activeClassifier',classifier,'classifiers',{classifiers}, ...
                'pipeline',obj.Pipeline.agentSelection(),'runs',{num2cell(runs)});
        end
        function [result,target] = runAssistantAction(obj,action,target,argument)
            if nargin<3, target = obj.assistantTarget(); end
            if nargin<4, argument = ''; end
            validateattributes(argument,{'char','string'},{'scalartext'});
            argument = strtrim(char(argument));
            result = struct('prepared',false,'validated',false,'report',struct(),'message','');
            if strcmp(action,'unsupported')
                result.message = 'Try listing FOVs, ROIs or channels, opening an image, or preparing segmentation.';
                return;
            end
            definitions = detecdivui.AgentActions.assistant();
            assert(any(strcmp(action,{definitions.id})), ...
                'detecdivui:AssistantDecision','Unknown assistant action.');
            switch action
                case 'list_pipelines'
                    obj.requireAssistantTarget(target);
                    names = obj.Pipeline.assistantPipelines();
                    result.message = strjoin([names {'CellposeSAM (built-in segmentation)'}],newline);
                    return;
                case 'prepare_run'
                    obj.requireAssistantTarget(target);
                    assert(~isempty(target) && isempty(target.session.Classifier),'detecdivui:AssistantProject','Open a project first.');
                    [name,channel,settings] = detecdivui.AssistantRun.parse(argument,target.session);
                    [template,result.validated,result.report] = obj.Pipeline.prepareAssistantRun(target.session,name,channel,settings);
                    obj.requireAssistantTarget(target);
                    obj.Host.focusWidget('Pipeline');
                    result.prepared = true;
                    status = 'Dry run passed. Review the Run and Module tabs, then click Run to confirm launch.';
                    if ~result.validated
                        errors = result.report;
                        status = 'Dry run failed. Review Checks before launching.';
                        if isfield(errors,'errors') && ~isempty(errors.errors), status = [status ' ' errors.errors{1}]; end
                    end
                    result.message = sprintf('%s · FOVs %s · ROIs %s. %s',template.strid,settings.fovs,settings.rois,status);
                    return;
                case 'list_processes'
                    result.message = detecdivui.AgentActions.processes('');
                    return;
                case 'describe_process'
                    assert(~isempty(argument),'detecdivui:AssistantProcess','Provide a workflow or module name.');
                    result.message = detecdivui.AgentActions.processes(argument);
                    return;
                case 'describe_view'
                    obj.requireAssistantTarget(target);
                    frame = 'not loaded';
                    if obj.ImageRequested, frame = num2str(obj.Frame.Value); end
                    result.message = sprintf('FOV %d, ROI %d, frame %s, active channel %s.', ...
                        obj.Session.Position,obj.Session.Zone,frame,obj.activeLayer());
                    return;
                case 'list_channels'
                    obj.requireAssistantTarget(target);
                    if isempty(argument)
                        assert(obj.ImageRequested && strcmp(obj.CopyMenu.Enable,'on') && ...
                            ~isempty(obj.DisplayModel) && ~isempty(obj.DisplayModel.Layers), ...
                            'detecdivui:AssistantImage','Open an image to list its channels, or specify a FOV.');
                        names = string({obj.DisplayModel.Layers.name});
                    else
                        position = obj.assistantFov(argument);
                        names = string(obj.Session.Project.fov(position).channel);
                    end
                    if isempty(names)
                        result.message = 'No channels in this FOV.';
                    else
                        names = reshape(names,1,[]);
                        result.message = char(strjoin(string(1:numel(names)) + ". " + names,newline));
                    end
                    return;
                case {'list_fovs','list_rois','show_fov','show_roi'}
                    obj.requireAssistantTarget(target);
                    [result.message,target] = obj.assistantNavigation(action,target,argument);
                    return;
                case 'show_channel'
                    obj.requireAssistantImage(target);
                    layers = obj.DisplayModel.Layers;
                    index = obj.assistantChannel(argument,layers);
                    obj.Channels.Value = index;
                    obj.soloLayer();
                    obj.requireAssistantTarget(target);
                    assert(strcmp(obj.CopyMenu.Enable,'on'),'detecdivui:AssistantImage','%s',obj.Status.Text);
                    obj.focusImage();
                    result.message = sprintf('Showing only %s.',layers(index).name);
                    return;
            end
            assert(~isempty(target) && target.zone>0 && isempty(target.session.Classifier), ...
                'detecdivui:AssistantTarget','Select a project ROI in Projects first.');
            obj.requireAssistantImage(target);
            layers = obj.DisplayModel.Layers;
            names = lower(strtrim(string({layers.name})));
            intensity = strcmp({layers.kind},'Intensity');
            if ~isempty(argument)
                bf = obj.assistantChannel(argument,layers);
                assert(intensity(bf),'detecdivui:AssistantChannel','Choose an intensity channel.');
            else
                bf = find(intensity & names=="bf");
                if isempty(bf)
                    bf = find(intensity & ismember(names,["brightfield","bright field","bright-field", ...
                        "phase","phase contrast","phase-contrast"]));
                end
                assert(isscalar(bf),'detecdivui:AssistantBF', ...
                    'Specify the intensity channel by name or display row. Ask the assistant to list channels.');
            end
            channel = layers(bf).name;
            messages = {};
            if ~strcmp(action,'prepare_segmentation')
                messages{end+1} = obj.showAssistantContours(bf,layers);
                obj.requireAssistantTarget(target);
            end
            if ~strcmp(action,'show_bf_contours')
                [template,result.validated,result.report] = obj.Pipeline.prepareRoiSegmentation( ...
                    target.session,target.position,target.zone,channel);
                obj.requireAssistantTarget(target);
                result.prepared = true;
                status = 'passed';
                if ~result.validated, status = 'failed'; end
                messages{end+1} = sprintf('%s · FOV %d, ROI %d · %s · Dry run %s.', ...
                    template.strid,target.position,target.zone,channel,status);
                if isfield(result.report,'errors') && ~isempty(result.report.errors)
                    messages{end+1} = result.report.errors{1};
                end
            end
            result.message = strjoin(messages,newline);
        end
        function showDisplayPresets(obj)
            obj.syncPresetControls();
            position = getpixelposition(obj.PresetButton,true);
            obj.PresetMenu.Position = position(1:2);
            obj.PresetMenu.Visible = 'on';
        end
        function result = displayPreset(obj,action,path)
            result = [];
            if ~obj.ImageRequested || isempty(obj.DisplayModel) || isempty(obj.DisplayModel.Layers), return; end
            obj.cancelPreview();
            try
                model = obj.DisplayModel; position = obj.Session.Position; zone = obj.Session.Zone;
                switch action
                    case {'copy','save'}
                        preset = detecdivui.DisplayPreset.capture(model,obj.Channels.Value, ...
                            obj.OverlayChannels.Value,obj.Overlays.Value);
                        if strcmp(action,'copy')
                            obj.PresetClipboard = preset; result = preset;
                            obj.syncPresetControls(); obj.Status.Text = 'Display preset copied'; return;
                        end
                        if nargin<3
                            [file,folder] = uiputfile('*.json','Save Display Preset','display-preset.json');
                            if isequal(file,0), return; end
                            path = fullfile(folder,file);
                        end
                        scope = obj.DisplayProgress.begin('Saving display preset...'); %#ok<NASGU>
                        detecdivui.DisplayPreset.write(path,preset); result = path;
                        obj.Status.Text = 'Display preset saved';
                    case {'paste','load'}
                        if strcmp(action,'paste')
                            preset = obj.PresetClipboard;
                            assert(~isempty(preset),'detecdivui:DisplayPreset','Copy a display preset first.');
                        else
                            if nargin<3
                                [file,folder] = uigetfile('*.json','Load Display Preset');
                                if isequal(file,0), return; end
                                path = fullfile(folder,file);
                            end
                            scope = obj.DisplayProgress.begin('Loading display preset...'); %#ok<NASGU>
                            preset = detecdivui.DisplayPreset.read(path);
                        end
                        assert(isequal(model,obj.DisplayModel)&&position==obj.Session.Position&&zone==obj.Session.Zone, ...
                            'detecdivui:DisplayPresetContext','The image selection changed. Load the preset again.');
                        scope = obj.DisplayProgress.begin('Applying display preset...'); %#ok<NASGU>
                        result = model.applyPreset(preset);
                        selected = find(strcmp({model.Layers.name},preset.active),1);
                        if ~isempty(selected)&&ismember(preset.active,result.matched), obj.Channels.Value = selected; end
                        obj.OverlayChannels.Value = preset.overlay; obj.Overlays.Value = preset.outlines;
                        obj.OverlayMenu.Checked = obj.onOff(preset.outlines);
                        obj.render();
                        skipped = numel(result.missing)+numel(result.incompatible);
                        obj.Status.Text = sprintf('Display preset applied: %d layers; %d skipped',numel(result.matched),skipped);
                        obj.Status.Tooltip = strjoin([result.missing result.incompatible],', ');
                    otherwise, error('detecdivui:DisplayPreset','Unknown display preset action.');
                end
            catch err
                obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
                result = [];
            end
        end
        function showReviewSelection(obj)
            delete(findall(obj.ImageAxes,'Tag','review-selection'));
            if (obj.hasMaskWidget() && obj.Masks.Active) || (obj.hasTracksWidget() && obj.Tracks.Active), return; end
            selection = obj.selectedAnnotation();
            if isempty(selection) || selection.label == 0 || ~strcmp(selection.channel,obj.activeLayer()), return; end
            if ~obj.DisplayModel.Layers(obj.Channels.Value).visible, return; end
            mask = obj.DisplayModel.read(obj.Channels.Value,selection.frame);
            boundaries = bwboundaries(mask == selection.label,'noholes');
            if isempty(boundaries), return; end
            [~,largest] = max(cellfun(@(b)size(b,1),boundaries));
            b = boundaries{largest}; color = [1 .75 0];
            for ax = reshape(obj.ImageAxes,1,[])
                for k = 1:numel(boundaries)
                    edge = boundaries{k};
                    line(ax,edge(:,2),edge(:,1),'Color',color,'LineWidth',2, ...
                        'HitTest','off','PickableParts','none','Tag','review-selection');
                end
                text(ax,mean(b(:,2)),mean(b(:,1)),sprintf('%d',selection.label), ...
                    'Color',color,'FontWeight','bold','HorizontalAlignment','center','VerticalAlignment','middle', ...
                    'Clipping','on','HitTest','off','PickableParts','none','Tag','review-selection');
            end
        end
        function newPipeline(obj)
            obj.Host.focusWidget('Pipeline'); obj.Pipeline.newTemplate(); obj.Pipeline.chooseModule();
        end
        function editPipeline(obj)
            obj.Host.focusWidget('Pipeline'); obj.Pipeline.openSettings('Module');
        end
        function showProjectRuns(obj)
            obj.Host.focusWidget('Pipeline'); obj.Pipeline.showLibrary();
        end
        function ok = saveProject(obj)
            ok = false; if obj.ActiveProject == 0, return; end
            activity = obj.ProjectProgress.begin('Saving project metadata...'); %#ok<NASGU>
            try
                project = obj.Session.Project;
                assert(strlength(string(project.io.path)) > 0 && strlength(string(project.io.file)) > 0, ...
                    'detecdivui:ProjectPath','Set a project name and folder before saving.');
                shallowSave(project,'shallowObj');
                obj.Status.Text = 'Project saved'; ok = true;
                path = fullfile(project.io.path,[project.io.file '.json']);
                obj.ProjectSources{obj.ActiveProject} = path; obj.rememberProject(path);
            catch err
                obj.Status.Text = err.message;
            end
            obj.Status.Tooltip = obj.Status.Text;
        end
        function loadCurrentImage(obj)
            if obj.Session.Position == 0, return; end
            obj.selectCurrentNode();
            obj.DisplayModel.invalidate(); obj.refreshView(true);
        end
        function report = relinkRawData(obj,root)
            report = [];
            if obj.ActiveProject == 0, return; end
            try
                if nargin < 2
                    [root,picked] = detecdiv_paths_prompt_root(string(pwd),"","PROJECT");
                    if ~picked, obj.Status.Text = 'Relink cancelled'; return; end
                end
                retry = obj.ImageRequested && obj.MissingRaw;
                activity = obj.ProjectProgress.begin('Relinking raw data...'); %#ok<NASGU>
                report = detecdiv_paths_relink_project(obj.Session.Project,root);
                obj.DisplayModel.invalidate();
                if isempty(report)
                    obj.Status.Text = 'No raw paths updated';
                elseif ~any([report.ok])
                    obj.Status.Text = 'No matching raw paths found. Choose the dataset or a Pos folder.';
                elseif retry && any([report.ok])
                    obj.refreshView(true);
                else
                    obj.Status.Text = sprintf('Raw data: %d/%d paths linked',sum([report.ok]),numel(report));
                end
                obj.Status.Tooltip = obj.Status.Text;
            catch err
                obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function figure = widgetFigure(obj,name)
            figure = obj.Host.widgetFigure(name);
        end
        function selectAgentLocation(obj,indices)
            obj.selectBrowserLocation(indices(1),indices(2),indices(3));
        end
        function projectBrowserEvent(obj,~,event)
            data = event.Data;
            if ~isstruct(data) || ~isfield(data,'kind'), return; end
            switch data.kind
                case 'project'
                    obj.selectBrowserLocation(data.index,0,0);
                case 'fov'
                    if data.project ~= obj.ActiveProject, return; end
                    obj.selectBrowserLocation(data.project,data.index,0);
                case 'roi'
                    if data.project ~= obj.ActiveProject || data.fov ~= obj.Session.Position, return; end
                    obj.selectBrowserLocation(data.project,data.fov,data.index);
                case 'processor'
                    if data.index >= 1 && data.index <= numel(obj.WorkspaceObjects)
                        obj.showWorkspaceObject(data.index);
                    end
            end
        end
        function name = connectCodex(obj)
            % A shared engine is scoped to this MATLAB session.
            if ~matlab.engine.isEngineShared
                matlab.engine.shareEngine;
            end
            name = matlab.engine.engineName;
            previous = [];
            if isappdata(0,'DetecDivCodexViewer'), previous = getappdata(0,'DetecDivCodexViewer'); end
            setappdata(0,'DetecDivCodexViewer',obj);
            if isa(previous,'detecdivui.Viewer') && isvalid(previous) && ~isequal(previous,obj)
                previous.syncConnectionToolbar();
            end
            obj.syncConnectionToolbar();
            obj.Status.Text = ['Codex connected · ' name];
            obj.Status.Tooltip = ['Shared MATLAB session: ' name];
        end
        function rebindCallbacks(obj)
            % Can repair an already-open viewer without changing project data.
            obj.CodexCommand.MenuSelectedFcn = detecdivui.Callback(obj,'connectCodex');
            obj.HubConnectionCommand.MenuSelectedFcn = detecdivui.Callback(obj,'connectHub');
            refreshHub = obj.Host.findCommand('Refresh Connection');
            refreshHub.MenuSelectedFcn = detecdivui.Callback(obj.Hub,'refresh');
            signOut = obj.Host.findCommand('Sign Out');
            signOut.MenuSelectedFcn = detecdivui.Callback(obj.Hub,'logout');
            for k=1:numel(obj.DisplayModels)
                obj.DisplayModels{k}.AnnotationOverride=detecdivui.Callback(obj,'annotationState');
            end
            obj.Pipeline.OnStatus = detecdivui.Callback(obj,'widgetEvent','status');
            obj.Pipeline.OnChanged = detecdivui.Callback(obj,'widgetEvent','pipelineChanged');
            obj.Pipeline.OnDefineROIs = detecdivui.Callback(obj,'widgetEvent','defineROIs');
            obj.Pipeline.OnTemplateOpened = detecdivui.Callback(obj,'widgetEvent','templateOpened');
            obj.Pipeline.rebindCallbacks();
            obj.ProjectProgress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Projects');
            obj.Pipeline.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Pipeline');
            obj.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Image');
            obj.DisplayProgress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Display');
            obj.Host.OnActivity = detecdivui.Callback(obj.Progress,'begin');
            obj.Host.OnClosed = detecdivui.Callback(obj,'delete');
            obj.Host.OnCanClose = detecdivui.Callback(obj,'canClose');
            obj.Host.OnWidgetVisibility = detecdivui.Callback(obj,'widgetEvent','widgetVisibility');
            if isa(obj.LayerTable,'detecdivui.LayerTable')
                obj.LayerTable.OnEdit = detecdivui.Callback(obj,'widgetEvent','layerEdit');
                obj.Histogram.OnEdit = detecdivui.Callback(obj,'widgetEvent','layerEdit');
            end
            if obj.hasROIWidget()
                obj.ROIs.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Display');
                obj.ROIs.OnDismiss = detecdivui.Callback(obj,'closeROITool');
            end
        end
        function result = widgetEvent(obj,action,varargin)
            result = [];
            if obj.Closing, return; end
            switch action
                case 'status'
                    message = varargin{1}; obj.Status.Text = message; obj.Status.Tooltip = message;
                case 'pipelineChanged', obj.syncPipelineMenu();
                case 'defineROIs', result = obj.openROITool(varargin{:});
                case 'templateOpened', obj.syncPipelineMenu(); obj.Host.focusWidget('Pipeline');
                case 'objectsTab', obj.objectsTabSelected();
                case 'widgetVisibility', obj.widgetVisibility(varargin{:});
                case 'histogramVisibility'
                    obj.HistogramRequested = obj.HistogramButton.Value;
                    if obj.ImageRequested, obj.refreshLayerControls(); else, obj.layoutDisplayTools(); end
                case 'displayResize'
                    obj.layoutDisplayTools();
                    if obj.ImageRequested && ~isempty(obj.DisplayModel) && strcmp(obj.Histogram.View.Visible,'on')
                        obj.Histogram.update(obj.DisplayModel,obj.Frame.Value,obj.Channels.Value, ...
                            {obj.Session.Project,obj.Session.Position,obj.Session.Zone});
                    end
                case 'progressOwner', result = obj.progressOwner(varargin{1});
                case 'layerEdit', obj.editLayerRow(varargin{:});
                case 'preview', obj.flushPreview();
                case 'imageLayer', obj.selectImageLayer(varargin{:});
                case 'zone'
                    if varargin{3} == obj.ImageRevision && ~obj.DrawingROI && ~obj.imageNavigationActive()
                        if varargin{2} > 0, obj.Channels.Value = varargin{2}; end
                        obj.openZone(varargin{1});
                    end
                otherwise, error('detecdivui:WidgetEvent','Unknown viewer widget event.');
            end
        end
        function opened = openROITool(obj,project,node,callback,scope)
            opened = false;
            obj.suspendMeasurements();
            obj.closeMovieExport();
            if ~isempty(obj.Session.Classifier), obj.widgetEvent('status','Select a project FOV to define ROIs'); return; end
            if nargin < 5, scope = struct(); end
            obj.closeTracksTool();
            obj.closeContourTool();
            if nargin >= 2 && ~isempty(project) && ~isequal(project,obj.Session.Project), obj.addProject(project); end
            position = obj.Session.Position;
            if isfield(scope,'position')
                position = scope.position;
            elseif nargin >= 3 && ~isempty(node) && isfield(node.params,'fovIndex') && ~isempty(node.params.fovIndex)
                if ~ismember(position,node.params.fovIndex), position = node.params.fovIndex(1); end
            end
            if position > 0 && (position ~= obj.Session.Position || obj.Session.Zone > 0)
                obj.Session.selectPosition(position); obj.selectCurrentNode(); obj.refreshView(false);
            end
            if obj.Session.Position == 0
                obj.widgetEvent('status','Select a FOV to define ROIs'); return;
            end
            obj.ensureROIWidget();
            if nargin >= 3 && ~isempty(node)
                obj.ROIs.bind(node,callback,scope);
            else
                obj.ROIs.standalone();
            end
            obj.ROIsTab.Parent = obj.DisplayTabs;
            obj.DisplayTabs.SelectedTab = obj.ROIsTab;
            obj.syncDisplayPages();
            obj.ROIs.setActive(true);
            obj.updateImageContext();
            obj.refreshKeyboard();
            obj.Host.focusWidget('Display'); obj.Host.show();
            opened = true;
        end
        function updateImageContext(obj)
            obj.Crumb.Text = obj.Session.breadcrumb();
            if ~isempty(obj.Session.Classifier), obj.Crumb.Text = [obj.Crumb.Text ' | ' obj.Classifiers.Mode]; end
            if obj.hasROIWidget()
                label = obj.ROIs.imageContext();
                if ~isempty(label), obj.Crumb.Text = [obj.Crumb.Text ' | ' label]; end
            end
            obj.Crumb.Tooltip = obj.Crumb.Text;
        end
        function closeROITool(obj)
            if obj.hasROIWidget(), obj.ROIs.setActive(false); end
            if ~isempty(obj.ROIsTab) && isvalid(obj.ROIsTab)
                % Detach rather than delete: retain controls and the pending draft.
                obj.ROIsTab.Parent = [];
            end
            obj.syncDisplayPages();
            obj.refreshKeyboard();
        end
        function ax = roiAxes(obj)
            ax = obj.Axes;
        end
        function active = imageNavigationActive(obj)
            active = ~strcmp(obj.NavigationMode,'none');
        end
        function stopImageNavigation(obj)
            if obj.imageNavigationActive(), obj.navigationButton('none',false); end
        end
        function openContourTool(obj)
            obj.suspendMeasurements();
            try
                assert(obj.annotationEditingAllowed(),'detecdivui:ClassifierReview','Switch the classifier to Edit to modify annotations.');
                obj.prepareAnnotationLayer(true);
                obj.ensureObjectsWidget();
                previousSync = obj.ObjectsSync; obj.ObjectsSync = true;
                sync = onCleanup(@()obj.restoreObjectsSync(previousSync));
                obj.closeTracksTool();
                scope = obj.Objects.Progress.begin('Opening contour editor...'); %#ok<NASGU>
                c = obj.contourContext();
                assert(~isempty(c.roi) && ~isempty(c.masks),'detecdivui:ContourContext', ...
                    'Select an extracted ROI and a label mask layer first.');
                obj.closeROITool();
                obj.ensureAnnotationDrafts();
                obj.ObjectsSync = true;
                obj.MasksTab.Parent = obj.ObjectsTabs; obj.ObjectsTabs.SelectedTab = obj.MasksTab;
                obj.Masks.setActive(true);
                obj.syncObjectsPages(); obj.showReviewSelection(); obj.refreshKeyboard();
                obj.Host.openObjects(); obj.Host.focusWidget('Objects'); obj.Host.show();
            catch err, obj.closeContourTool(); obj.widgetEvent('status',err.message);
            end
        end
        function closeContourTool(obj)
            wasPainting = obj.hasMaskWidget() && obj.Masks.Active;
            if ~wasPainting && (isempty(obj.MasksTab) || ~isvalid(obj.MasksTab) || isempty(obj.MasksTab.Parent)), return; end
            previousSync = obj.ObjectsSync;
            obj.ObjectsSync = true;
            if obj.hasMaskWidget(), obj.Masks.setActive(false); end
            if ~isempty(obj.MasksTab) && isvalid(obj.MasksTab), obj.MasksTab.Parent = []; end
            obj.syncObjectsPages();
            obj.ObjectsSync = previousSync;
            obj.applyNavigation();
            obj.refreshKeyboard();
            if wasPainting && ~obj.Closing, obj.showReviewSelection(); end
        end
        function openTracksTool(obj)
            obj.suspendMeasurements();
            try
                assert(obj.annotationEditingAllowed(),'detecdivui:ClassifierReview','Switch the classifier to Edit to modify tracks.');
                obj.prepareAnnotationLayer();
                target=obj.annotationTarget(obj.activeLayer());
                assert(~target.semantic,'detecdivui:SemanticTracks','Class masks have no track identities. Use Masks to paint classes.');
                obj.ensureObjectsWidget();
                previousSync = obj.ObjectsSync; obj.ObjectsSync = true;
                sync = onCleanup(@()obj.restoreObjectsSync(previousSync));
                scope = obj.Objects.Progress.begin('Opening track editor...'); %#ok<NASGU>
                c = obj.contourContext();
                assert(~isempty(c.roi) && ~isempty(c.masks),'detecdivui:TrackContext', ...
                    'Select an extracted ROI with a loaded annotation mask.');
                obj.closeROITool(); obj.closeContourTool(); obj.ensureAnnotationDrafts();
                if ~obj.hasTracksWidget()
                    obj.TracksTab = uitab(obj.ObjectsTabs,'Title','Tracks','Tag','tracks-tab');
                    obj.TracksPage = obj.toolPage(obj.ObjectsRoot,'tracks-page');
                    obj.TracksPage.Layout.Row = 2;
                    obj.Tracks = detecdivui.TracksWidget(obj.TracksPage,obj);
                    obj.Tracks.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Objects');
                end
                obj.ObjectsSync = true;
                obj.TracksTab.Parent = obj.ObjectsTabs; obj.ObjectsTabs.SelectedTab = obj.TracksTab;
                obj.syncObjectsPages();
                obj.Tracks.setActive(true); obj.showReviewSelection(); obj.refreshKeyboard();
                obj.Host.openObjects(); obj.Host.focusWidget('Objects'); obj.Host.show();
            catch err, obj.closeTracksTool(); obj.widgetEvent('status',err.message);
            end
        end
        function closeTracksTool(obj)
            tracking = obj.hasTracksWidget() && obj.Tracks.Active;
            if ~tracking && (isempty(obj.TracksTab) || ~isvalid(obj.TracksTab) || isempty(obj.TracksTab.Parent)), return; end
            previousSync = obj.ObjectsSync;
            obj.ObjectsSync = true;
            if obj.hasTracksWidget(), obj.Tracks.setActive(false); end
            if ~isempty(obj.TracksTab) && isvalid(obj.TracksTab), obj.TracksTab.Parent = []; end
            obj.syncObjectsPages();
            obj.ObjectsSync = previousSync;
            obj.applyNavigation();
            obj.refreshKeyboard();
        end
        function draft = annotationDraft(obj,channel)
            obj.ensureAnnotationDrafts(); c = obj.contourContext();
            assert(~isempty(c.roi),'detecdivui:AnnotationROI','Select an extracted ROI.');
            draft = obj.Masks.draftFor(c.roi,channel,c.project);
        end
        function rememberAnnotation(obj,source,channel,frame,label,tool,family)
            if ~strcmp(tool,'image'), obj.MaskPickPoint = []; end
            previous = obj.AnnotationSelection;
            obj.AnnotationSelection = struct('roi',source,'project',obj.Session.Project, ...
                'channel',channel,'frame',frame,'label',label,'tool',tool);
            if nargin >= 7, obj.AnnotationSelection.family = family; end
            if nargin < 7 && isstruct(previous) && isfield(previous,'family') && ...
                    isequal(previous.roi,source) && strcmp(previous.channel,channel)
                obj.AnnotationSelection.family = previous.family;
            end
            if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.onRender(); end
        end
        function selection = selectedAnnotation(obj)
            selection = obj.AnnotationSelection; c = obj.contourContext();
            if isempty(selection) || ~isequal(selection.roi,c.roi) || selection.frame ~= c.frame, selection = []; end
        end
        function name = activeLayer(obj)
            name = '';
            if ~obj.ImageRequested || isempty(obj.DisplayModel), return; end
            index = obj.Channels.Value; layers = obj.DisplayModel.Layers;
            if index >= 1 && index <= numel(layers), name = layers(index).name; end
        end
        function yes = objectsBrowserActive(obj)
            yes = ~obj.measurementActive() && ~obj.ObjectsSync && ~isempty(obj.ObjectsBrowserTab) && isvalid(obj.ObjectsBrowserTab) && ...
                isequal(obj.ObjectsTabs.SelectedTab,obj.ObjectsBrowserTab) && obj.Host.isWidgetVisible('Objects');
        end
        function context = contourContext(obj)
            context = struct('roi',[],'frame',obj.Frame.Value,'project',obj.Session.Project,'masks',{{}});
            if obj.Session.Zone == 0 || ~obj.ImageRequested, return; end
            context.roi = obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone);
            if isempty(context.roi.image), context.roi = []; return; end
            layers = obj.DisplayModel.Layers;
            context.masks = {layers(strcmp({layers.kind},'Labels')).name};
            context.masks = context.masks(cellfun(@(name)detecdivui.MaskDraft.isLabel(context.roi,name),context.masks));
        end
        function openData(obj)
            obj.Host.openData(); obj.ensureDataWidget(); obj.Data.open();
        end
        function openMeasurements(obj)
            if obj.DrawingROI, return; end
            obj.closeROITool(); obj.closeTracksTool(); obj.closeContourTool();
            % Place the document before graphics creation can reveal its
            % native figure in an automatically chosen tile.
            obj.Host.openMeasurements(); obj.ensureMeasurements();
            obj.Measurements.setActive(true); obj.Host.show();
        end
        function active=measurementActive(obj)
            active=~isempty(obj.Measurements)&&isvalid(obj.Measurements)&&obj.Measurements.Active&& ...
                obj.Host.isWidgetVisible('Measurements');
        end
        function context=measurementContext(obj)
            context=struct('ready',false,'project',obj.Session.Project,'position',obj.Session.Position, ...
                'zone',obj.Session.Zone,'frame',obj.Frame.Value,'name','','shortName','','source',[],'channels',struct([]));
            if obj.Closing||~obj.ImageRequested||isempty(obj.DisplayModel)||isempty(obj.DisplayModel.Layers)|| ...
                    isempty(findall(obj.Axes,'Type','image')), return; end
            context.ready=true; context.name=obj.Session.breadcrumb();
            context.shortName=obj.Session.Project.fov(obj.Session.Position).id;
            [~,~,context.channels]=obj.Session.dimensions();
            if obj.Session.Zone>0
                context.source=obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone);
                context.shortName=context.source.id;
            end
        end
        function openObjects(obj)
            obj.ensureObjectsWidget(); obj.Host.openObjects(); obj.Objects.setContext();
            obj.ObjectsTabs.SelectedTab = obj.ObjectsBrowserTab;
            obj.syncObjectsPages();
            obj.Objects.loadObjects();
        end
        function arrangeAnalysisWorkspace(obj)
            obj.ensureObjectsWidget(); obj.ensureDataWidget(); obj.Host.arrangeAnalysis();
            obj.Objects.setContext(); obj.Data.open();
        end
        function toggleObjects(obj)
            if obj.Host.isWidgetVisible('Objects'), obj.Host.setWidgetVisible('Objects',false);
            else, obj.openObjects(); end
        end
        function selectObjectFamily(obj,provider,family,label)
            if nargin < 4, label = 0; end
            obj.suspendMeasurements();
            c = obj.contourContext();
            assert(~isempty(c.roi),'detecdivui:ObjectsROI','Select and load a ROI first.');
            obj.closeROITool(); obj.closeTracksTool(); obj.closeContourTool();
            index = find(strcmp({obj.DisplayModel.Layers.name},provider),1);
            assert(~isempty(index),'detecdivui:ObjectsProvider','The mask layer is unavailable.');
            changingLayer = obj.Channels.Value ~= index;
            obj.Channels.Value = index;
            if ~strcmp(obj.DisplayModel.Layers(index).kind,'Labels'), obj.DisplayModel.setKind(index,'Labels'); end
            if changingLayer
                obj.DisplayModel.setColor(index,'Labels'); obj.DisplayModel.setVisible(index,true);
            end
            obj.rememberAnnotation(c.roi,provider,c.frame,label,'objects',family);
            obj.render(); obj.refreshKeyboard();
        end
        function planWorkflow(obj,intent)
            if nargin<2, intent = ''; end
            obj.Host.focusWidget('Pipeline'); obj.Pipeline.openPlanner(intent);
        end
        function toggleData(obj)
            if obj.Host.Widgets.data.Showing
                obj.Host.setWidgetVisible('Data',false);
            else
                obj.openData();
            end
        end
        function toggleMeasurements(obj)
            if obj.Host.isWidgetVisible('Measurements'), obj.Host.setWidgetVisible('Measurements',false);
            else, obj.openMeasurements(); end
        end
        function frame = annotationFrame(obj)
            frame = obj.Frame.Value;
        end
        function count = annotationFrameCount(obj)
            count = 0;
            if obj.Session.Zone > 0 && obj.ImageRequested
                source = obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone);
                if ~isempty(source.image), count = size(source.image,4); end
            end
        end
        function navigateDataFrame(obj,source,frame)
            if obj.DrawingROI || obj.annotationFrameCount() == 0, return; end
            current = obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone);
            if isequal(source,current) && isscalar(frame) && isfinite(frame), obj.setFrame(frame); end
        end
        function yes = contourGestureActive(obj)
            yes = obj.DrawingROI;
        end
        function contourChanged(obj)
            for k = 1:numel(obj.DisplayModels), obj.DisplayModels{k}.invalidate(); end
            obj.SaveMasksMenu.Enable = obj.onOff(obj.annotationEditingAllowed() && obj.hasMaskWidget() && obj.Masks.dirty());
            obj.render(); obj.refreshKeyboard();
        end
        function contourOpacity(obj,delta,channel)
            c = obj.contourContext(); if isempty(c.masks), return; end
            index = find(strcmp({obj.DisplayModel.Layers.name},channel),1);
            if isempty(index), return; end
            value = obj.DisplayModel.Layers(index).opacity;
            obj.DisplayModel.setOpacity(index,min(1,max(0,value+delta))); obj.render();
        end
        function plane = maskPlane(obj,session,index,frame,plane)
            if obj.hasMaskWidget(), plane = obj.Masks.override(session,index,frame,plane); end
        end
        function [model,masks,plane] = annotationState(obj,source,provider,model,masks,plane)
            if ~obj.hasMaskWidget(), return; end
            for k=1:numel(obj.Masks.Drafts)
                draft=obj.Masks.Drafts{k};
                if isequal(draft.Source,source)&&strcmp(draft.Channel,provider)
                    model=draft.previewModel(); masks=draft.Masks; plane=1; return;
                end
            end
        end
        function setParentLinks(obj,visible)
            if ~obj.ImageRequested||isempty(obj.DisplayModel)||isempty(obj.activeLayer()), return; end
            if ~strcmp(obj.DisplayModel.Layers(obj.Channels.Value).kind,'Labels'), return; end
            obj.DisplayModel.setParentLinks(obj.Channels.Value,logical(visible)); obj.render();
        end
        function yes = canClose(obj)
            yes = true;
            if ~isempty(obj.MovieExport)&&isvalid(obj.MovieExport)&&obj.MovieExport.Busy
                obj.MovieExport.cancel(); yes=false; return;
            end
            if ~isempty(obj.LayerDialog) && isvalid(obj.LayerDialog) && obj.LayerDialog.Draft.SaveFailed
                obj.LayerDialog.Figure.Visible='on'; obj.LayerDialog.close(); yes=false; return;
            end
            if obj.hasMaskWidget() && obj.Masks.dirty()
                yes = obj.Masks.resolve([],detecdivui.Callback(obj,'close'));
            end
        end
        function closeProjectHandle(obj,project)
            index = find(cellfun(@(session)isequal(session.Project,project),obj.Sessions),1);
            if ~isempty(index), obj.closeProject(index); end
        end
        function close(obj)
            if obj.canClose(), delete(obj); end
        end
        function scope = beginROIGesture(obj)
            obj.navigationButton('none',false);
            obj.GestureFrame=obj.Frame.Value;
            obj.DrawingROI = true;
            obj.applyNavigation();
            obj.refreshKeyboard();
            scope = onCleanup(@()obj.finishROIGesture());
        end
        function ax = prepareROIView(obj)
            assert(obj.Session.Position > 0,'detecdivui:ROIFov','Select a FOV first.');
            if obj.Session.Zone > 0, obj.openZone(0);
            elseif ~obj.ImageRequested, obj.loadCurrentImage(); end
            assert(~isempty(findall(obj.Axes,'Type','image')),'detecdivui:RawImage','Load the raw image or relink its source first.');
            if obj.isSeparated() && isstruct(obj.Axes.UserData) && obj.Axes.UserData.layer > 0 && ...
                    obj.Channels.Value ~= obj.Axes.UserData.layer
                obj.Channels.Value = obj.Axes.UserData.layer; obj.render();
            end
            ax = obj.Axes;
        end
        function [plane,frame,channel] = roiSource(obj)
            obj.prepareROIView(); frame = obj.Frame.Value; channel = obj.Channels.Value;
            plane = obj.DisplayModel.read(channel,frame);
        end
        function roisChanged(obj)
            obj.selectCurrentNode(); obj.refreshProjectInfo(); obj.render();
        end
        function showRoiPreview(obj,detections)
            delete(findall(obj.Axes,'Tag','roi-preview'));
            hold(obj.Axes,'on');
            for k = 1:numel(detections)
                if ~isfield(detections(k),'scaled'), continue; end
                rects = detections(k).scaled;
                for j = 1:size(rects,1)
                    rectangle(obj.Axes,'Position',rects(j,1:4),'EdgeColor',[.7 .3 1],'LineWidth',1.2,'Tag','roi-preview');
                end
            end
            hold(obj.Axes,'off');
        end
        function refreshWorkspace(obj)
            % Import live handles; never load files or alter workspace variables.
            activity = obj.ProjectProgress.begin('Scanning workspace...'); %#ok<NASGU>
            entries = detecdivui.workspaceObjects();
            active = obj.Session.Project;
            obj.WorkspaceObjects = obj.mergeLoadedObjects(entries(~strcmp({entries.kind},'shallow')));
            obj.Pipeline.importWorkspace(entries);
            obj.Classifiers.importWorkspace(entries);
            if any(strcmp({entries.kind},'classi')), obj.Host.setWidgetVisible('Classifier',true); end
            projects = find(strcmp({entries.kind},'shallow')); count = 0;
            index = obj.ActiveProject;
            for k = projects
                count = count+1;
                obj.ProjectProgress.update(sprintf('Opening project %d / %d',count,numel(projects)),(count-1)/numel(projects));
                index = obj.addProject(entries(k).object,false,true);
            end
            if ~isempty(active)
                activeIndex = obj.findProject(active);
                if activeIndex > 0, index = activeIndex; end
            end
            if index > 0, obj.activate(index); end
            obj.selectProjectNode(); obj.refreshView(false);
            obj.Status.Text = 'Workspace refreshed';
        end
        function noteSessionContent(obj)
            obj.SessionParticipates = true;
        end
        function publishWorkspaceObject(~,object)
            detecdivui.WorkspaceExposure.publish(object);
        end
        function setWorkspaceVisibility(obj,value)
            detecdivui.WorkspaceExposure.setEnabled(value);
            if value
                for k = 1:numel(obj.Sessions)
                    session = obj.Sessions{k};
                    if isempty(session.Classifier) && ~isempty(session.Project)
                        detecdivui.WorkspaceExposure.publish(session.Project);
                    end
                end
                for k = 1:numel(obj.Classifiers.Classifiers)
                    detecdivui.WorkspaceExposure.publish(obj.Classifiers.Classifiers{k});
                end
            end
        end
        function showSettings(obj)
            if ~isempty(obj.SettingsWindow) && isvalid(obj.SettingsWindow)
                figure(obj.SettingsWindow); return;
            end
            obj.SettingsWindow = uifigure('Name','Detective Settings','Position',[200 200 510 180], ...
                'Tag','detective-settings');
            outer = uigridlayout(obj.SettingsWindow,[1 1]);
            panel = uipanel(outer,'Title','Advanced users','Tag','settings-advanced');
            grid = uigridlayout(panel,[2 1]);
            grid.RowHeight = {32,'1x'};
            uicheckbox(grid,'Text','Show open projects and classifiers in MATLAB Workspace', ...
                'Value',detecdivui.WorkspaceExposure.enabled(),'Tag','settings-workspace-objects', ...
                'ValueChangedFcn',@(src,~)obj.setWorkspaceVisibility(src.Value));
            uilabel(grid,'Text',{'Edits in MATLAB affect the live objects used by Detective.', ...
                'Turning this off removes only variables created by Detective.'}, ...
                'WordWrap','on');
        end
        function discardSessionCapture(obj)
            obj.SessionParticipates = false;
        end
        function restoreSession(obj,refresh)
            if nargin < 2, refresh = true; end
            key = 'DetecDivUISession';
            if ~isappdata(0,key), return; end
            state = getappdata(0,key);
            if ~isstruct(state) || ~isfield(state,'projects') || ~isfield(state,'classifiers'), return; end
            obj.SessionParticipates = true;
            index = obj.ActiveProject;
            for k = 1:numel(state.projects)
                project = state.projects{k};
                if ~isa(project,'shallow') || ~isscalar(project) || ~isvalid(project), continue; end
                index = obj.addProject(project,false,true);
                if isfield(state,'projectSources') && numel(state.projectSources) >= k
                    obj.ProjectSources{index} = state.projectSources{k};
                end
            end
            for k = 1:numel(state.classifiers)
                classifier = state.classifiers{k};
                if isa(classifier,'classi') && isscalar(classifier) && isvalid(classifier)
                    obj.Classifiers.add(classifier,false);
                end
            end
            if ~isempty(obj.Classifiers.Classifiers), obj.Host.setWidgetVisible('Classifier',true); end
            if isfield(state,'activeProject') && ~isempty(state.activeProject) && isvalid(state.activeProject)
                activeIndex = obj.findProject(state.activeProject);
                if activeIndex > 0, index = activeIndex; end
            end
            if index > 0, obj.activate(index); end
            if refresh && index > 0
                obj.selectProjectNode(); obj.refreshView(false);
            end
        end
        function saveSession(obj)
            projects = {}; sources = {}; active = [];
            for k = 1:numel(obj.Sessions)
                session = obj.Sessions{k};
                if ~isempty(session.Classifier) || isempty(session.Project) || ~isvalid(session.Project), continue; end
                projects{end+1} = session.Project; %#ok<AGROW>
                source = ''; if numel(obj.ProjectSources) >= k, source = obj.ProjectSources{k}; end
                sources{end+1} = source; %#ok<AGROW>
                if k == obj.ActiveProject, active = session.Project; end
            end
            classifiers = {};
            if ~isempty(obj.Classifiers) && isvalid(obj.Classifiers)
                classifiers = obj.Classifiers.Classifiers;
                classifiers = classifiers(cellfun(@isvalid,classifiers));
            end
            state = struct('projects',{projects},'projectSources',{sources}, ...
                'classifiers',{classifiers},'activeProject',active);
            setappdata(0,'DetecDivUISession',state);
        end
        function delete(obj)
            if obj.Closing, return; end
            if isappdata(0,'DetecDivCodexViewer') && ...
                    isequal(getappdata(0,'DetecDivCodexViewer'),obj)
                rmappdata(0,'DetecDivCodexViewer');
            end
            if obj.ConstructionComplete && obj.SessionParticipates
                obj.saveSession();
            end
            if ~obj.ConstructionComplete && ~isempty(obj.Host) && isvalid(obj.Host), obj.Host.abortStartup(); end
            if obj.hasMaskWidget() && obj.Masks.dirty(), obj.Masks.recover(); end
            obj.Closing = true;
            if ~isempty(obj.Assistant) && isvalid(obj.Assistant), delete(obj.Assistant); end
            if ~isempty(obj.SettingsWindow) && isvalid(obj.SettingsWindow), delete(obj.SettingsWindow); end
            if ~isempty(obj.MovieExport)&&isvalid(obj.MovieExport), delete(obj.MovieExport); end
            if ~isempty(obj.MovieTab)&&isvalid(obj.MovieTab), delete(obj.MovieTab); end
            if ~isempty(obj.LayerDialog) && isvalid(obj.LayerDialog), delete(obj.LayerDialog); end
            obj.cancelPreview();
            if ~isempty(obj.PreviewTimer) && isvalid(obj.PreviewTimer), delete(obj.PreviewTimer); end
            if ~isempty(obj.Data) && isvalid(obj.Data), delete(obj.Data); end
            if ~isempty(obj.Measurements)&&isvalid(obj.Measurements), delete(obj.Measurements); end
            if ~isempty(obj.Objects) && isvalid(obj.Objects), delete(obj.Objects); end
            if ~isempty(obj.Classifiers) && isvalid(obj.Classifiers), delete(obj.Classifiers); end
            if obj.hasTracksWidget(), delete(obj.Tracks); end
            if ~isempty(obj.TracksTab) && isvalid(obj.TracksTab), delete(obj.TracksTab); end
            if obj.hasMaskWidget(), delete(obj.Masks); end
            if ~isempty(obj.MasksTab) && isvalid(obj.MasksTab), delete(obj.MasksTab); end
            if obj.hasROIWidget(), delete(obj.ROIs); end
            if ~isempty(obj.ShortcutFigure) && isvalid(obj.ShortcutFigure), delete(obj.ShortcutFigure); end
            if ~isempty(obj.ROIsTab) && isvalid(obj.ROIsTab), delete(obj.ROIsTab); end
            if ~isempty(obj.Pipeline) && isvalid(obj.Pipeline), delete(obj.Pipeline); end
            if ~isempty(obj.Host) && isvalid(obj.Host), obj.Host.OnActivity = []; end
            if ~isempty(obj.Host) && isvalid(obj.Host), delete(obj.Host); end
        end
    end
    methods (Access = private)
        function syncConnectionToolbar(obj)
            codex = struct('id',obj.CodexCommand.Id,'label','Connect to Codex', ...
                'detail','Share this MATLAB session with local Codex','connected',false);
            if isappdata(0,'DetecDivCodexViewer') && isequal(getappdata(0,'DetecDivCodexViewer'),obj)
                codex.connected = true;
                codex.label = ['Codex · ' matlab.engine.engineName];
                codex.detail = 'Local MATLAB session shared for this viewer';
            end
            hub = struct('id',obj.HubConnectionCommand.Id,'label','Connect to Detective Hub', ...
                'detail',obj.Hub.Message,'connected',obj.Hub.Connected);
            if hub.connected
                hub.label = 'Detective Hub connected';
                for field = {'display_name','user_key'}
                    if isfield(obj.Hub.User,field{1}) && ~isempty(obj.Hub.User.(field{1}))
                        hub.label = ['Detective Hub · ' char(string(obj.Hub.User.(field{1})))];
                        break;
                    end
                end
            end
            obj.Host.setToolbar([codex hub]);
        end
        function ensureAssistant(obj)
            if isempty(obj.Assistant) || ~isvalid(obj.Assistant)
                obj.Assistant = detecdivui.AssistantWidget(obj.Host.widgetFigure('Assistant'), ...
                    obj,obj.AssistantProvider,obj.AssistantBudget);
            end
        end
        function toggleAssistant(obj)
            if obj.Host.isWidgetVisible('Assistant'), obj.Host.closeWidget('Assistant');
            else, obj.openAssistant(); end
        end
        function prepareActiveROISegmentation(obj)
            try
                result = obj.runAssistantAction('prepare_segmentation');
                obj.Host.focusWidget('Pipeline');
                obj.widgetEvent('status',result.message);
            catch err
                obj.widgetEvent('status',err.message);
            end
        end
        function requireAssistantTarget(obj,target)
            assert(~obj.Closing && isequal(target,obj.assistantTarget()), ...
                'detecdivui:AssistantTargetChanged','The active image changed. Send the request again.');
        end
        function requireAssistantImage(obj,target)
            obj.requireAssistantTarget(target);
            assert(~isempty(target) && target.position>0,'detecdivui:AssistantImage','Open a FOV or ROI first.');
            if ~obj.ImageRequested || strcmp(obj.CopyMenu.Enable,'off'), obj.loadCurrentImage(); end
            obj.requireAssistantTarget(target);
            assert(strcmp(obj.CopyMenu.Enable,'on'),'detecdivui:AssistantImage','%s',obj.Status.Text);
        end
        function [message,target] = assistantNavigation(obj,action,target,argument)
            session = obj.Session;
            assert(~isempty(session.Project) && isempty(session.Classifier), ...
                'detecdivui:AssistantProject','Open a project first.');
            switch action
                case 'list_fovs'
                    [labels,~] = session.positionItems();
                    message = strjoin(labels,newline);
                    if isempty(labels), message = 'No FOVs in this project.'; end
                    return;
                case 'list_rois'
                    position = obj.assistantFov(argument);
                    [labels,~] = session.zoneItems(position);
                    message = strjoin(labels,newline);
                    if isempty(labels), message = sprintf('No ROIs in FOV %d.',position); end
                    return;
                case 'show_fov'
                    assert(~isempty(argument),'detecdivui:AssistantFOV','Specify the FOV to open.');
                    position = obj.assistantFov(argument);
                    zone = 0;
                case 'show_roi'
                    [position,zone] = obj.assistantRoi(argument);
            end
            assert(~obj.DrawingROI,'detecdivui:AssistantImage','Finish the current ROI drawing before changing images.');
            obj.selectBrowserLocation(obj.ActiveProject,position,zone);
            assert(~obj.Closing && isequal(obj.Session,session) && ...
                session.Position==position && session.Zone==zone, ...
                'detecdivui:AssistantTargetChanged','The active image changed. Send the request again.');
            target = obj.assistantTarget();
            obj.focusImage();
            if strcmp(obj.CopyMenu.Enable,'on')
                message = ['Showing ' session.breadcrumb() '.'];
            else
                message = sprintf('Selected %s. Image unavailable. %s',session.breadcrumb(),obj.Status.Text);
            end
        end
        function position = assistantFov(obj,argument)
            session = obj.Session;
            assert(~isempty(session.Project) && isempty(session.Classifier), ...
                'detecdivui:AssistantProject','Open a project first.');
            if isempty(argument)
                position = session.Position;
                assert(position>0,'detecdivui:AssistantFOV','Specify a FOV by name or index.');
                return;
            end
            [labels,indices] = session.positionItems();
            ids = arrayfun(@(k)char(string(session.Project.fov(k).id)),indices,'UniformOutput',false);
            position = obj.assistantMatches(argument,labels,indices,ids);
            assert(isscalar(position),'detecdivui:AssistantFOV', ...
                'Choose one FOV by name or index. Use List FOVs to see the available positions.');
        end
        function [position,zone] = assistantRoi(obj,argument)
            parts = split(string(argument)," / ");
            assert(numel(parts)<=2 && all(strlength(strtrim(parts))>0), ...
                'detecdivui:AssistantROI','Specify a ROI name or index, or use "FOV / ROI".');
            session = obj.Session;
            position = session.Position;
            query = char(strtrim(parts(end)));
            if numel(parts)==2
                position = obj.assistantFov(char(strtrim(parts(1))));
            end
            zone = [];
            if position>0, zone = obj.assistantRoiMatches(position,query); end
            if isempty(zone) && numel(parts)==1 && isempty(regexp(query,'^[0-9]+$','once'))
                [~,positions] = session.positionItems();
                for other = positions(positions~=position)
                    matches = obj.assistantRoiMatches(other,query);
                    if isempty(matches), continue; end
                    assert(isempty(zone) && isscalar(matches),'detecdivui:AssistantROI', ...
                        'This ROI name matches more than one ROI. Specify "FOV / ROI".');
                    zone = matches;
                    foundPosition = other;
                end
                if ~isempty(zone), position = foundPosition; end
            end
            assert(isscalar(zone),'detecdivui:AssistantROI', ...
                'Choose one ROI by name or index. Use List ROIs or specify "FOV / ROI".');
        end
        function indices = assistantRoiMatches(obj,position,query)
            [labels,indices] = obj.Session.zoneItems(position);
            rois = obj.Session.Project.fov(position).roi;
            ids = arrayfun(@(k)char(string(rois(k).id)),indices,'UniformOutput',false);
            indices = obj.assistantMatches(query,labels,indices,ids);
        end
        function matches = assistantMatches(~,query,labels,indices,ids)
            query = regexprep(query,'^(FOV|ROI)\s+(\d+)$','$2','ignorecase');
            if ~isempty(regexp(query,'^[0-9]+$','once'))
                matches = indices(indices==str2double(query));
                return;
            end
            matches = indices(strcmp(labels,query) | strcmp(ids,query));
            if isempty(matches)
                matches = indices(strcmpi(labels,query) | strcmpi(ids,query));
            end
        end
        function index = assistantChannel(~,argument,layers)
            index = find(strcmp({layers.name},argument));
            if isempty(index), index = find(strcmpi({layers.name},argument)); end
            if isempty(index) && ~isempty(regexp(argument,'^[1-9][0-9]*$','once'))
                row = str2double(argument);
                if row<=numel(layers), index = row; end
            end
            assert(isscalar(index),'detecdivui:AssistantChannel', ...
                'Choose one channel by name or display row. Ask the assistant to list channels.');
        end
        function message = showAssistantContours(obj,bf,layers)
            obj.cancelPreview();
            masks = find(strcmp({layers.kind},'Labels'));
            visible = masks([layers(masks).visible]);
            if isempty(visible) && isscalar(masks), visible = masks; end
            show = [bf visible];
            for k = 1:numel(layers), obj.DisplayModel.setVisible(k,ismember(k,show)); end
            for k = visible
                style = obj.DisplayModel.labelStyle(k);
                obj.DisplayModel.setLabelStyle(k,'Contours',style.width);
            end
            obj.Channels.Value = bf; obj.OverlayChannels.Value = true; obj.render();
            assert(strcmp(obj.CopyMenu.Enable,'on'),'detecdivui:AssistantImage','%s',obj.Status.Text);
            message = sprintf('Showing %s.',layers(bf).name);
            if ~isempty(visible)
                message = sprintf('Showing %s with contours from %s.',layers(bf).name,strjoin({layers(visible).name},', '));
            elseif isempty(masks)
                message = [message ' This ROI has no label layer.'];
            else
                message = [message ' Select a label layer in Display to choose the contours.'];
            end
        end
        function ensureMeasurements(obj)
            if ~isempty(obj.Measurements)&&isvalid(obj.Measurements), return; end
            obj.Measurements=detecdivui.MeasurementsWidget(obj.Host.widgetFigure('Measurements'),obj);
            obj.Measurements.Progress.Route=detecdivui.Callback(obj,'widgetEvent','progressOwner','Measurements');
        end
        function suspendMeasurements(obj)
            if ~isempty(obj.Measurements)&&isvalid(obj.Measurements), obj.Measurements.setActive(false); end
        end
        function finishConstruction(obj,~)
            % The retained startup scope also covers disposal of a failed
            % constructor, including errors before Host.start was reached.
            if ~isvalid(obj) || obj.ConstructionComplete, return; end
            if ~isempty(obj.Host) && isvalid(obj.Host), obj.Host.abortStartup(); end
            delete(obj);
        end
        function ensureDataWidget(obj)
            if ~isempty(obj.Data) && isvalid(obj.Data), return; end
            obj.Data = detecdivui.DataWidget(obj.Host.widgetFigure('Data'),obj);
            obj.Data.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Data');
            if obj.ConstructionComplete, obj.Data.initializeAxes(); end
        end
        function ensureAnnotationDrafts(obj)
            if obj.hasMaskWidget(), return; end
            obj.ensureObjectsWidget();
            obj.MasksTab = uitab(obj.ObjectsTabs,'Title','Masks','Tag','mask-tab');
            obj.MasksPage = obj.toolPage(obj.ObjectsRoot,'mask-page');
            obj.MasksPage.Layout.Row = 2;
            obj.Masks = detecdivui.MaskWidget(obj.MasksPage,obj,obj.MaskBar);
            obj.Masks.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Objects');
            obj.MasksTab.Parent = [];
        end
        function ensureObjectsWidget(obj)
            if ~isempty(obj.Objects) && isvalid(obj.Objects), return; end
            grid = uigridlayout(obj.Host.widgetFigure('Objects'),[2 1],'Padding',[0 0 0 0]);
            grid.RowHeight = {30,'1x'};
            grid.RowSpacing = 0;
            toolbar = uigridlayout(grid,[1 2],'Padding',[6 0 6 4],'ColumnWidth',{78,'1x'});
            obj.ObjectsRoot = grid;
            obj.ObjectsTabs = uitabgroup(obj.Host.widgetFigure('Objects'),'Tag','objects-tools','Visible','off', ...
                'SelectionChangedFcn',{@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','objectsTab')});
            obj.ObjectsBrowserTab = uitab(obj.ObjectsTabs,'Title','Annotations','Tag','objects-browser-tab');
            obj.ObjectsPage = obj.toolPage(grid,'objects-page'); obj.ObjectsPage.Visible = 'on';
            obj.ObjectsPage.Layout.Row = 2;
            obj.Objects = detecdivui.ObjectsWidget(obj.ObjectsPage,obj,toolbar);
            obj.Objects.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Objects');
        end
        function objectsTabSelected(obj)
            if obj.ObjectsSync || isempty(obj.Objects) || ~isvalid(obj.Objects), return; end
            if ~obj.annotationEditingAllowed()
                obj.closeContourTool(); obj.closeTracksTool(); return;
            end
            obj.ObjectsSync = true;
            sync = onCleanup(@()obj.restoreObjectsSync(false));
            tab = obj.ObjectsTabs.SelectedTab;
            if isequal(tab,obj.MasksTab)
                obj.closeTracksTool(); obj.Masks.setActive(true);
            elseif isequal(tab,obj.TracksTab)
                obj.closeContourTool(); obj.Tracks.setActive(true);
            else
                obj.closeTracksTool(); obj.closeContourTool(); obj.Objects.setContext();
            end
            obj.syncObjectsPages();
            obj.refreshKeyboard();
        end
        function restoreObjectsSync(obj,value)
            if isvalid(obj), obj.ObjectsSync = value; end
        end
        function widgetVisibility(obj,name,visible)
            if strcmpi(name,'Assistant')
                if visible, obj.ensureAssistant(); end
                return;
            end
            if strcmpi(name,'Measurements')
                revealed=visible&&~obj.MeasurementsVisible; obj.MeasurementsVisible=visible;
                if visible&&obj.ConstructionComplete
                    obj.ensureMeasurements();
                    if revealed
                        obj.closeROITool(); obj.closeTracksTool(); obj.closeContourTool(); obj.Measurements.setActive(true);
                    elseif obj.Measurements.Active
                        obj.Measurements.onRender();
                    end
                elseif ~visible
                    obj.suspendMeasurements();
                end
                return;
            end
            if ~strcmpi(name,'Objects'), return; end
            if ~visible
                obj.closeTracksTool(); obj.closeContourTool();
            elseif ~isempty(obj.Objects) && isvalid(obj.Objects)
                obj.Objects.setContext();
            elseif obj.ConstructionComplete
                obj.ensureObjectsWidget(); obj.Objects.setContext();
            end
        end
        function yes = hasTracksWidget(obj)
            yes = isa(obj.Tracks,'detecdivui.TracksWidget') && isscalar(obj.Tracks) && isvalid(obj.Tracks);
        end
        function yes = hasMaskWidget(obj)
            yes = isa(obj.Masks,'detecdivui.MaskWidget') && isscalar(obj.Masks) && isvalid(obj.Masks);
        end
        function registerLoadedObject(obj,item,kind)
            if strcmp(kind,'classi'), obj.Classifiers.add(item); return; end
            if strcmp(kind,'pipeline')
                obj.Pipeline.addTemplate(item); obj.Pipeline.selectDraft(); obj.Host.focusWidget('Pipeline'); return;
            end
            entry = struct('object',item,'variables',{{}},'kind',kind);
            keep = true(1,numel(obj.LoadedObjects));
            for k = 1:numel(obj.LoadedObjects)
                keep(k) = isvalid(obj.LoadedObjects(k).object) && ...
                    ~obj.sameTool(obj.LoadedObjects(k).object,item);
            end
            obj.LoadedObjects = [obj.LoadedObjects(keep) entry];
            obj.WorkspaceObjects = obj.mergeLoadedObjects(obj.WorkspaceObjects);

            index = find(arrayfun(@(e)isequal(e.object,item),obj.WorkspaceObjects),1);
            if ~isempty(index), obj.showWorkspaceObject(index); end
        end
        function entries = mergeLoadedObjects(obj,entries)
            obj.LoadedObjects = obj.LoadedObjects(arrayfun(@(e)isvalid(e.object) && ~strcmp(e.kind,'pipeline'),obj.LoadedObjects));
            entries = entries(arrayfun(@(e)isvalid(e.object) && ~strcmp(e.kind,'pipeline'),entries));
            for loaded = obj.LoadedObjects
                keep = ~arrayfun(@(e)obj.sameTool(e.object,loaded.object),entries);
                entries = [entries(keep) loaded];
            end
        end
        function same = sameTool(~,a,b)
            same = isequal(a,b);
            if same || ~strcmp(class(a),class(b)) || isempty(a.path) || isempty(b.path), return; end
            pathA = regexprep(strrep(char(a.path),'\','/'),'/+$','');
            pathB = regexprep(strrep(char(b.path),'\','/'),'/+$','');
            same = strcmpi(pathA,pathB);
            if ~isa(a,'pipeline'), same = same && strcmp(a.strid,b.strid); end
        end
        function rememberProject(obj,path)
            try
                if isempty(obj.RecentProjects), obj.RecentProjects = detecdivui.RecentProjects(); end
                obj.RecentProjects.remember(path); obj.refreshRecentMenu();
            catch err
                obj.Status.Text = ['Project opened/saved; recent history was not saved: ' err.message];
                obj.Status.Tooltip = obj.Status.Text;
            end
        end
        function openRecentProject(obj,path)
            % Focus an open project without reloading over unsaved data.
            for k = 1:numel(obj.Sessions)
                project = obj.Sessions{k}.Project; source = '';
                if numel(obj.ProjectSources) >= k, source = obj.ProjectSources{k}; end
                if isempty(source) && ~isempty(project.io.path) && ~isempty(project.io.file)
                    source = fullfile(project.io.path,[project.io.file '.json']);
                end
                if ~isempty(source) && detecdivui.RecentProjects.samePath(source,path)
                    if obj.ActiveProject ~= k, obj.activate(k); obj.refreshView(false); end
                    obj.selectCurrentNode(); obj.refreshProjectInfo(); obj.rememberProject(path); return;
                end
            end
            obj.openProject(path);
        end
        function clearRecentProjects(obj)
            try
                obj.RecentProjects.clear(); obj.refreshRecentMenu();
                obj.Status.Text = 'Recent projects cleared';
            catch err
                obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function refreshRecentMenu(obj)
            if isempty(obj.RecentMenu), return; end
            paths = obj.RecentProjects.Paths;
            for k = 1:numel(obj.RecentCommands)
                command = obj.RecentCommands{k}; command.Enable = 'off'; command.MenuSelectedFcn = [];
                if k <= numel(paths)
                    path = char(paths(k)); [folder,name,extension] = fileparts(path);
                    command.Text = sprintf('%d %s%s — %s',k,name,extension,folder);
                    command.Enable = 'on'; command.MenuSelectedFcn = @(~,~)obj.openRecentProject(path);
                end
            end
            obj.RecentMenu.Children = [obj.RecentCommands(1:numel(paths)) {obj.ClearRecentCommand}];
            obj.RecentMenu.Enable = obj.onOff(~isempty(paths)); obj.Host.syncMenus();
        end
        function clearRecentClassifiers(obj)
            try
                obj.RecentClassifiers.clear(); obj.refreshRecentClassifiersMenu();
                obj.Status.Text = 'Recent classifiers cleared';
            catch err, obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function refreshRecentClassifiersMenu(obj)
            if isempty(obj.RecentClassifiersMenu), return; end
            paths = obj.RecentClassifiers.Paths;
            for k = 1:numel(obj.RecentClassifierCommands)
                command = obj.RecentClassifierCommands{k}; command.Enable = 'off'; command.MenuSelectedFcn = [];
                if k <= numel(paths)
                    path = char(paths(k)); [folder,name,extension] = fileparts(path);
                    if strcmpi(extension,'.json')
                        [~,name] = fileparts(folder); extension = '';
                    end
                    command.Text = sprintf('%d %s%s — %s',k,name,extension,folder);
                    command.Enable = 'on'; command.MenuSelectedFcn = @(~,~)obj.openRecentClassifier(path);
                end
            end
            obj.RecentClassifiersMenu.Children = [obj.RecentClassifierCommands(1:numel(paths)) {obj.ClearRecentClassifiersCommand}];
            obj.RecentClassifiersMenu.Enable = obj.onOff(~isempty(paths)); obj.Host.syncMenus();
        end
        function yes = hasROIWidget(obj)
            yes = isa(obj.ROIs,'detecdivui.ROIWidget') && isscalar(obj.ROIs) && isvalid(obj.ROIs);
        end
        function ensureROIWidget(obj)
            if obj.hasROIWidget(), return; end
            if isempty(obj.ROIsTab) || ~isvalid(obj.ROIsTab)
                obj.ROIsTab = uitab(obj.DisplayTabs,'Title','Define ROIs','Tag','roi-tab');
            end
            if isempty(obj.ROIsPage) || ~isvalid(obj.ROIsPage)
                obj.ROIsPage = obj.toolPage(obj.DisplayRoot,'roi-page');
            end
            % Keep each assistant's controls in the flat document layout.
            delete(obj.ROIsPage.Children);
            obj.ROIs = detecdivui.ROIWidget(obj.ROIsPage,obj);
            obj.ROIs.Progress.Route = detecdivui.Callback(obj,'widgetEvent','progressOwner','Display');
            obj.ROIs.OnDismiss = detecdivui.Callback(obj,'closeROITool');
            obj.ROIs.setContext(obj.Session); obj.ROIs.onRender();
        end
        function displayTabSelected(obj)
            if obj.Closing, return; end
            if isequal(obj.DisplayTabs.SelectedTab,obj.ROIsTab)
                obj.ensureROIWidget();
            end
            if obj.hasROIWidget()
                obj.ROIs.setActive(isequal(obj.DisplayTabs.SelectedTab,obj.ROIsTab));
            end
            obj.syncDisplayPages();
            obj.refreshKeyboard();
        end
        function page = toolPage(~,root,tag)
            page = uipanel(root,'BorderType','none','Tag',tag,'Visible','off');
            page.Layout.Row = 1; page.Layout.Column = 1;
        end
        function syncDisplayPages(obj)
            if isempty(obj.DisplayPage) || ~isgraphics(obj.DisplayPage), return; end
            assistant = obj.hasROIWidget() && ~isempty(obj.ROIsTab) && isvalid(obj.ROIsTab) && ...
                isequal(obj.DisplayTabs.SelectedTab,obj.ROIsTab) && ~isempty(obj.ROIsTab.Parent);
            movie=~isempty(obj.MovieTab)&&isvalid(obj.MovieTab)&&~isempty(obj.MovieTab.Parent)&&isequal(obj.DisplayTabs.SelectedTab,obj.MovieTab);
            obj.DisplayPage.Visible = obj.onOff(~assistant && ~movie);
            if ~isempty(obj.ROIsPage) && isgraphics(obj.ROIsPage), obj.ROIsPage.Visible = obj.onOff(assistant); end
            if ~isempty(obj.MoviePage)&&isgraphics(obj.MoviePage), obj.MoviePage.Visible=obj.onOff(movie); end
        end
        function syncObjectsPages(obj)
            if isempty(obj.ObjectsPage) || ~isgraphics(obj.ObjectsPage), return; end
            mask = obj.hasMaskWidget() && ~isempty(obj.MasksTab) && isvalid(obj.MasksTab) && ...
                isequal(obj.ObjectsTabs.SelectedTab,obj.MasksTab) && ~isempty(obj.MasksTab.Parent);
            tracks = obj.hasTracksWidget() && ~isempty(obj.TracksTab) && isvalid(obj.TracksTab) && ...
                isequal(obj.ObjectsTabs.SelectedTab,obj.TracksTab) && ~isempty(obj.TracksTab.Parent);
            obj.ObjectsPage.Visible = obj.onOff(~mask && ~tracks);
            if ~isempty(obj.MasksPage) && isgraphics(obj.MasksPage), obj.MasksPage.Visible = obj.onOff(mask); end
            if ~isempty(obj.TracksPage) && isgraphics(obj.TracksPage), obj.TracksPage.Visible = obj.onOff(tracks); end
            obj.AnnotationBar.Visible = obj.onOff(mask || tracks);
            obj.AnnotationBar.Parent.RowHeight = {32*double(mask || tracks),'1x',60};
            obj.MaskBar.Visible = obj.onOff(mask);
            obj.MaskModeButton.Enable = obj.onOff(~mask);
            obj.TrackModeButton.Enable = obj.onOff(~tracks);
            if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.syncPaint(); end
        end
        function finishROIGesture(obj)
            if isvalid(obj), obj.DrawingROI = false; obj.GestureFrame=[]; obj.applyNavigation(); obj.refreshKeyboard(); end
        end
        function progress = progressOwner(obj,widget)
            progress = obj.Progress;
            if obj.Closing, return; end
            owners = struct('Image',obj.Progress,'Projects',obj.ProjectProgress, ...
                'Pipeline',obj.Pipeline.Progress,'Display',obj.DisplayProgress);
            owners.Data = obj.Progress;
            if ~isempty(obj.Data) && isvalid(obj.Data), owners.Data = obj.Data.Progress; end
            owners.Objects = obj.Progress;
            owners.Measurements = obj.Progress;
            if ~isempty(obj.Measurements)&&isvalid(obj.Measurements), owners.Measurements=obj.Measurements.Progress; end
            owners.Classifier = obj.Classifiers.Progress;
            if ~isempty(obj.Objects) && isvalid(obj.Objects), owners.Objects = obj.Objects.Progress; end
            if obj.hasROIWidget() && isequal(obj.DisplayTabs.SelectedTab,obj.ROIsTab)
                owners.Display = obj.ROIs.Progress;
            end
            if ~isempty(obj.MovieExport)&&isvalid(obj.MovieExport)&&isequal(obj.DisplayTabs.SelectedTab,obj.MovieTab)
                owners.Display=obj.MovieExport.Progress;
            end
            if obj.hasMaskWidget() && obj.Masks.Active, owners.Objects = obj.Masks.Progress; end
            if obj.hasTracksWidget() && obj.Tracks.Active, owners.Objects = obj.Tracks.Progress; end
            visible = obj.Host.isWidgetVisible(widget);
            % A document can be visible but covered by another tab. Use the
            % main view unless Pipeline/Display actually owns the focus.
            if ismember(widget,{'Pipeline','Display','Data','Objects','Classifier','Measurements'})
                selected = obj.Host.App.SelectedChild;
                visible = visible && isstruct(selected) && isscalar(selected) && ...
                    isfield(selected,'tag') && strcmpi(selected.tag,widget);
            end
            if visible
                progress = owners.(widget); return;
            end
            if obj.Host.isWidgetVisible('Image'), return; end
            selected = obj.Host.App.SelectedChild;
            if isstruct(selected) && isscalar(selected) && isfield(selected,'tag')
                names = fieldnames(owners); index = find(strcmpi(names,selected.tag),1);
                if ~isempty(index) && obj.Host.isWidgetVisible(names{index})
                    progress = owners.(names{index}); return;
                end
            end
            for name = {'Image','Projects','Pipeline','Display','Objects','Data'}
                if obj.Host.isWidgetVisible(name{1})
                    progress = owners.(name{1}); return;
                end
            end
        end
        function createMenus(obj)
            file = obj.Host.menu([],'File');
            obj.Host.menu(file,'Settings...','MenuSelectedFcn',@(~,~)obj.showSettings());
            obj.CodexCommand = obj.Host.menu(file,'Connect to Codex', ...
                'MenuSelectedFcn',detecdivui.Callback(obj,'connectCodex'));
            obj.Host.menu(file,'Open Project...','Accelerator','O', ...
                'MenuSelectedFcn',@(~,~)obj.openProject());
            obj.RecentMenu = obj.Host.menu(file,'Recent Projects','Enable','off');
            for k = 1:10
                obj.RecentCommands{k} = obj.Host.menu(obj.RecentMenu,'','Enable','off');
            end
            obj.ClearRecentCommand = obj.Host.menu(obj.RecentMenu,'Clear Recent Projects', ...
                'Separator','on','MenuSelectedFcn',@(~,~)obj.clearRecentProjects());
            obj.refreshRecentMenu();
            obj.Host.menu(file,'Open Classifier...','MenuSelectedFcn',@(~,~)obj.openClassifier());
            obj.Host.menu(file,'Export Movie...','MenuSelectedFcn',@(~,~)obj.openMovieExport());
            obj.RecentClassifiersMenu = obj.Host.menu(file,'Recent Classifiers','Enable','off');
            for k = 1:10
                obj.RecentClassifierCommands{k} = obj.Host.menu(obj.RecentClassifiersMenu,'','Enable','off');
            end
            obj.ClearRecentClassifiersCommand = obj.Host.menu(obj.RecentClassifiersMenu,'Clear Recent Classifiers', ...
                'Separator','on','MenuSelectedFcn',@(~,~)obj.clearRecentClassifiers());
            obj.refreshRecentClassifiersMenu();
            obj.SaveProjectMenu = obj.Host.menu(file,'Save Project','Accelerator','S','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.saveProject());
            obj.SaveMasksMenu = obj.Host.menu(file,'Save Annotations','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.Masks.saveAll());
            obj.OpenPipelineMenu = obj.Host.menu(file,'Open Pipeline...','MenuSelectedFcn',@(~,~)obj.openPipeline());
            obj.NewPipelineMenu = obj.Host.menu(file,'New Pipeline...','MenuSelectedFcn',@(~,~)obj.newPipeline());
            obj.SavePipelineMenu = obj.Host.menu(file,'Save Pipeline','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.Pipeline.saveTemplate());
            obj.Host.menu(file,'Export Run Draft...','MenuSelectedFcn',@(~,~)obj.Pipeline.exportPortableDraft());
            obj.CloseMenu = obj.Host.menu(file,'Close Project','Accelerator','W', ...
                'Enable','off','MenuSelectedFcn',@(~,~)obj.closeProject());
            obj.RelinkMenu = obj.Host.menu(file,'Relink Raw Data...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.relinkRawData());
            obj.Host.menu(file,'Exit','Separator','on', ...
                'MenuSelectedFcn',@(~,~)obj.close());
            edit = obj.Host.menu([],'Edit');
            obj.CopyMenu = obj.Host.menu(edit,'Copy Image','Accelerator','C', ...
                'Enable','off','MenuSelectedFcn',@(~,~)obj.copyImage());
            obj.DefineROIMenu = obj.Host.menu(edit,'Define ROIs...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.openROITool());
            obj.EditContoursMenu = obj.Host.menu(edit,'Edit Masks...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.openContourTool());
            obj.EditTracksMenu = obj.Host.menu(edit,'Edit Tracks...','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.openTracksTool());
            obj.Host.menu(edit,'Measure Intensity...','MenuSelectedFcn',@(~,~)obj.openMeasurements());
            presets = obj.Host.menu(edit,'Display Presets');
            actions = {'copy','paste','save','load'};
            labels = {'Copy Display Preset','Paste Display Preset','Save Display Preset...','Load Display Preset...'};
            for k = 1:numel(actions)
                action = actions{k};
                obj.PresetCommands{k} = obj.Host.menu(presets,labels{k},'Enable','off', ...
                    'MenuSelectedFcn',@(~,~)obj.displayPreset(action));
            end
            obj.PlanWorkflowMenu = obj.Host.menu(edit,'Plan Workflow...','Enable','off','Separator','on', ...
                'MenuSelectedFcn',@(~,~)obj.planWorkflow());
            process = obj.Host.menu([],'Process');
            process.Children{end+1} = obj.DefineROIMenu; obj.ProcessCommands{end+1} = obj.DefineROIMenu;
            profiles = detecdivui.IntentProfile.all();
            for k = 1:numel(profiles)
                if strcmp(profiles(k).id,'define_rois'), continue; end
                intent = profiles(k).id;
                obj.ProcessCommands{end+1} = obj.Host.menu(process,[profiles(k).label '...'],'Enable','off', ...
                    'MenuSelectedFcn',@(~,~)obj.planWorkflow(intent));
            end
            obj.AssistantSegmentationMenu = obj.Host.menu(process,'Prepare Active ROI Segmentation','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.prepareActiveROISegmentation());
            process.Children{end+1} = obj.PlanWorkflowMenu; obj.ProcessCommands{end+1} = obj.PlanWorkflowMenu;
            pipelines = obj.Host.menu([],'Pipeline');
            pipelines.Children{end+1} = obj.NewPipelineMenu;
            pipelines.Children{end+1} = obj.OpenPipelineMenu;
            obj.Host.menu(pipelines,'Edit Pipeline...','MenuSelectedFcn',@(~,~)obj.editPipeline());
            obj.ProjectRunsMenu = obj.Host.menu(pipelines,'Project Runs','Separator','on','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.showProjectRuns());
            obj.Host.menu(pipelines,'Refresh Project Runs','MenuSelectedFcn',@(~,~)obj.Pipeline.refreshProjectRuns());
            hub=obj.Host.menu([],'Hub');
            obj.HubConnectionCommand = obj.Host.menu(hub,'Connection...', ...
                'MenuSelectedFcn',detecdivui.Callback(obj,'connectHub'));
            obj.syncConnectionToolbar();
            obj.Host.menu(hub,'Refresh Connection','MenuSelectedFcn',detecdivui.Callback(obj.Hub,'refresh'));
            obj.Host.menu(hub,'Sign Out','MenuSelectedFcn',detecdivui.Callback(obj.Hub,'logout'));
            view = obj.Host.menu([],'View');
            obj.BrowserMenu = obj.Host.widgetMenu(view,'Projects');
            obj.Host.widgetMenu(view,'Image');
            obj.ToolsMenu = obj.Host.widgetMenu(view,'Display');
            obj.Host.widgetMenu(view,'Pipeline');
            obj.Host.widgetMenu(view,'Classifier');
            assistantMenu = obj.Host.widgetMenu(view,'Assistant');
            assistantMenu.MenuSelectedFcn = @(~,~)obj.toggleAssistant();
            objectsMenu = obj.Host.widgetMenu(view,'Objects');
            objectsMenu.MenuSelectedFcn = @(~,~)obj.toggleObjects();
            dataMenu = obj.Host.widgetMenu(view,'Data');
            dataMenu.MenuSelectedFcn = detecdivui.Callback(obj,'toggleData');
            measurementsMenu=obj.Host.widgetMenu(view,'Measurements');
            measurementsMenu.MenuSelectedFcn=@(~,~)obj.toggleMeasurements();
            obj.Host.menu(view,'Arrange Analysis Workspace', ...
                'MenuSelectedFcn',@(~,~)obj.arrangeAnalysisWorkspace());
            obj.OverlayMenu = obj.Host.menu(view,'ROI Outlines','Checked','on','Separator','on', ...
                'MenuSelectedFcn',@(~,~)obj.setOutlines(~obj.Overlays.Value));
            obj.Host.menu(view,'Fit Image','Shortcut','0','MenuSelectedFcn',@(~,~)obj.resetView());
            obj.Host.menu(view,'Zoom Image','MenuSelectedFcn',@(~,~)obj.navigationButton('zoom',~obj.ZoomButton.Value));
            obj.Host.menu(view,'Pan Image','MenuSelectedFcn',@(~,~)obj.navigationButton('pan',~obj.PanButton.Value));
            obj.Host.menu(view,'Reload Image','Accelerator','R', ...
                'MenuSelectedFcn',@(~,~)obj.reloadImage());
            obj.Host.menu(view,'Refresh Workspace', ...
                'MenuSelectedFcn',@(~,~)obj.refreshWorkspace());
            obj.Host.addDockMenus(view);
            navigate = obj.Host.menu([],'Navigate');
            obj.ParentMenu = obj.Host.menu(navigate,'Parent FOV','Enable','off', ...
                'MenuSelectedFcn',@(~,~)obj.returnToPosition());
            obj.PreviousMenu = obj.Host.menu(navigate,'Previous Frame','Enable','off', ...
                'Shortcut','Left Arrow', ...
                'MenuSelectedFcn',@(~,~)obj.stepFrame(-1));
            obj.NextMenu = obj.Host.menu(navigate,'Next Frame','Enable','off', ...
                'Shortcut','Right Arrow', ...
                'MenuSelectedFcn',@(~,~)obj.stepFrame(1));
            obj.JumpBackMenu = obj.Host.menu(navigate,'Back 10 Frames','Enable','off', ...
                'Shortcut',upper(obj.JumpKeys{1}),'MenuSelectedFcn',@(~,~)obj.stepFrame(-10));
            obj.JumpForwardMenu = obj.Host.menu(navigate,'Forward 10 Frames','Enable','off', ...
                'Shortcut',upper(obj.JumpKeys{2}),'MenuSelectedFcn',@(~,~)obj.stepFrame(10));
            helpMenu = obj.Host.menu([],'Help');
            obj.Host.menu(helpMenu,'Keyboard Shortcuts...', ...
                'MenuSelectedFcn',@(~,~)obj.showShortcuts());
            obj.Host.menu(helpMenu,'About DetecDiv', ...
                'MenuSelectedFcn',@(~,~)uialert(obj.Figure, ...
                    'DetecDiv — microscopy image analysis','About DetecDiv','Icon','info'));
        end
        function syncPipelineMenu(obj)
            template = obj.Pipeline.Template;
            obj.SavePipelineMenu.Enable = obj.onOff(~isempty(template) && isvalid(template));
            obj.ProjectRunsMenu.Enable = obj.onOff(~isempty(obj.Session.Project) && isempty(obj.Session.Classifier));
            obj.Host.syncMenus();
        end
        function index = findProject(obj,project)
            index = 0;
            for k = 1:numel(obj.Sessions)
                other = obj.Sessions{k}.Project;
                sameId = strlength(string(project.projectId)) > 0 && strcmp(project.projectId,other.projectId);
                samePath = strlength(string(project.io.path)) > 0 && strlength(string(project.io.file)) > 0 && ...
                    strcmpi(fullfile(project.io.path,project.io.file),fullfile(other.io.path,other.io.file));
                if isequal(project,other) || sameId || samePath, index = k; return; end
            end
        end
        function refreshProjectBrowser(obj)
            if isempty(obj.ProjectBrowser) || ~isvalid(obj.ProjectBrowser), return; end
            projects = struct('index',{},'name',{},'path',{});
            for k = 1:numel(obj.Sessions)
                session = obj.Sessions{k};
                if ~isempty(session.Classifier), continue; end
                p = session.Project;
                projects(end+1) = struct('index',k,'name',obj.projectName(p), ...
                    'path',fullfile(char(string(p.io.path)),char(string(p.io.file)))); %#ok<AGROW>
            end
            fovs = {}; fovIndices = []; rois = {}; roiIndices = [];
            project = obj.ActiveProject; fov = 0; roi = 0;
            openFovs = []; openROIs = [];
            session = obj.Session;
            if isempty(session.Classifier) && ~isempty(session.Project)
                [fovs,fovIndices] = session.positionItems();
                if ~strcmp(obj.BrowserLevel,'project')
                    fov = session.Position;
                    [rois,roiIndices] = session.zoneItems();
                    if strcmp(obj.BrowserLevel,'roi'), roi = session.Zone; end
                end
                views = obj.ImageViews(arrayfun(@(view)isequal(view.project,session.Project),obj.ImageViews));
                openFovs = [views([views.zone]==0).position];
                openROIs = [views([views.position]==fov & [views.zone]>0).zone];
            else
                project = 0;
            end
            processors = struct('index',{},'name',{});
            for k = find(strcmp({obj.WorkspaceObjects.kind},'process'))
                entry = obj.WorkspaceObjects(k);
                name = char(string(entry.object.strid));
                if isempty(name), name = 'Untitled Processor'; end
                processors(end+1) = struct('index',k,'name',name); %#ok<AGROW>
            end
            data = struct('projects',{num2cell(projects)},'project',project, ...
                'fovs',{fovs},'fovIndices',{num2cell(fovIndices)},'fov',fov, ...
                'rois',{rois},'roiIndices',{num2cell(roiIndices)},'roi',roi, ...
                'openFovs',{num2cell(openFovs)},'openROIs',{num2cell(openROIs)}, ...
                'processors',{num2cell(processors)},'processor',obj.BrowserProcessor);
            if ~isequal(obj.ProjectBrowser.Data,data), obj.ProjectBrowser.Data = data; end
        end
        function selectBrowserLocation(obj,project,fov,roi)
            if obj.DrawingROI, return; end
            assert(project >= 1 && project <= numel(obj.Sessions) && ...
                isempty(obj.Sessions{project}.Classifier), ...
                'Detective:BridgeSelection','Project is unavailable.');
            session = obj.Sessions{project};
            if fov > 0
                [~,indices] = session.positionItems();
                assert(ismember(fov,indices),'detecdivui:Position','FOV unavailable.');
                if roi > 0
                    [~,zones] = session.zoneItems(fov);
                    assert(ismember(roi,zones),'detecdivui:Zone','ROI unavailable.');
                end
            end
            obj.activate(project);
            obj.BrowserProcessor = 0;
            obj.BrowserLevel = 'project';
            if fov > 0
                if session.Position ~= fov || roi == 0, session.selectPosition(fov); end
                session.selectZone(roi);
                obj.selectCurrentNode();
                if roi > 0, obj.SelectedZone = roi; end
            end
            obj.refreshView(fov > 0);
        end
        function refreshProjectInfo(obj)
            obj.refreshProjectBrowser();
            if ~isempty(obj.Session.Classifier), return; end
            if obj.BrowserProcessor > 0 && obj.BrowserProcessor <= numel(obj.WorkspaceObjects)
                obj.showWorkspaceObject(obj.BrowserProcessor); return;
            end
            obj.setProjectDetailsMode(true);
            obj.DetailsPanel.Title = 'Project';
            obj.CopyPath.Tooltip = 'Copy the project folder path';
            obj.ProjectName.Text = '—'; obj.ProjectPath.Value = {'—'};
            obj.ProjectPath.Tooltip = 'Project folder'; obj.CopyPath.UserData = '';
            obj.CopyPath.Enable = 'off'; obj.ProjectInfo.Data = cell(0,2);
            if obj.ActiveProject == 0, return; end
            project = obj.Session.Project;
            if ~strcmp(obj.BrowserLevel,'project') && obj.Session.Position > 0
                position = project.fov(obj.Session.Position);
                obj.setProjectDetailsMode(false);
                obj.DetailsPanel.Title = 'FOV';
                obj.ProjectName.Text = char(string(position.id));
                if obj.Session.Zone > 0 && strcmp(obj.BrowserLevel,'roi')
                    region = position.roi(obj.Session.Zone);
                    obj.DetailsPanel.Title = 'ROI';
                    obj.ProjectName.Text = char(string(region.id));
                    obj.ProjectName.Tooltip = obj.ProjectName.Text;
                    obj.ProjectInfo.Data = {'FOV',char(string(position.id)); ...
                        'Channels',strjoin(cellstr(string(region.display.channel)),', '); ...
                        'Extraction',region.getExtractionStatus(); ...
                        'Bounds',mat2str(region.value)};
                    return;
                end
                [~,indices] = obj.Session.zoneItems();
                obj.ProjectName.Tooltip = obj.ProjectName.Text;
                obj.ProjectInfo.Data = {'Position',obj.Session.Position; ...
                    'ROIs',numel(indices); ...
                    'Channels',strjoin(cellstr(string(position.channel)),', '); ...
                    'Frames',max([0; double(position.frames(:))])};
                return;
            end
            obj.ProjectName.Text = obj.projectName(project);
            obj.ProjectName.Tooltip = obj.ProjectName.Text;
            folder = char(string(project.io.path)); name = char(string(project.io.file));
            if ~isempty(folder) && ~isempty(name)
                file = fullfile(folder,name);
                obj.ProjectPath.Value = {file}; obj.ProjectPath.Tooltip = file;
                obj.CopyPath.UserData = file; obj.CopyPath.Enable = 'on';
            end
        end
        function setProjectDetailsMode(obj,isProject)
            obj.ProjectDetailsIsProject = isProject;
            obj.ProjectInfo.Visible = obj.onOff(~isProject);
            obj.ProjectPipelinesButton.Visible = obj.onOff(isProject);
            obj.ProjectPipelinesButton.Enable = obj.onOff(isProject && obj.ActiveProject > 0);
            info = obj.ProjectPipelinesButton.Parent;
            if isProject
                info.RowHeight = {22,54,26};
            else
                info.RowHeight = {22,0,'1x'};
            end
        end
        function showWorkspaceObject(obj,index)
            entry = obj.WorkspaceObjects(index); item = entry.object;
            if ~isvalid(item), obj.refreshWorkspace(); return; end
            obj.BrowserProcessor = index;
            labels = struct('classi','Classifier','process','Processor','pipeline','Pipeline');
            obj.setProjectDetailsMode(false);
            obj.ProjectPipelinesButton.Parent.RowHeight = {22,54,'1x'};
            obj.refreshProjectBrowser();
            obj.DetailsPanel.Title = labels.(entry.kind);
            obj.CopyPath.Tooltip = 'Copy the object folder path';
            name = char(string(item.strid));
            if isempty(name)
                if isempty(entry.variables), name = ['Untitled ' labels.(entry.kind)];
                else, name = entry.variables{1}; end
            end
            obj.ProjectName.Text = name; obj.ProjectName.Tooltip = name;
            obj.ProjectPath.Value = {'—'}; obj.ProjectPath.Tooltip = 'Object folder';
            obj.CopyPath.UserData = ''; obj.CopyPath.Enable = 'off';
            folder = char(string(item.path));
            if ~isempty(folder)
                obj.ProjectPath.Value = {folder}; obj.ProjectPath.Tooltip = folder;
                obj.CopyPath.UserData = folder; obj.CopyPath.Enable = 'on';
            end
            source = 'Workspace'; origin = strjoin(entry.variables,', ');
            if isempty(entry.variables), source = 'Source'; origin = 'File'; end
            obj.ProjectInfo.Data = {'Type',labels.(entry.kind); ...
                source,origin; 'Description',char(string(item.description))};
            obj.Status.Text = sprintf('%s selected',labels.(entry.kind));
            if strcmp(entry.kind,'pipeline')
                obj.Pipeline.addTemplate(item); obj.Pipeline.selectDraft(); obj.Host.focusWidget('Pipeline');
            end
        end
        function copyProjectPath(obj)
            if isempty(obj.CopyPath.UserData), return; end
            try
                clipboard('copy',obj.CopyPath.UserData);
                obj.Status.Text = 'Path copied';
            catch err
                obj.Status.Text = err.message;
            end
        end
        function activate(obj,index)
            if obj.ActiveProject == index, return; end
            obj.rememberImageView();
            obj.storeView();
            obj.ImageRequested = false;
            obj.ActiveProject = index; obj.Session = obj.Sessions{index};
            obj.DisplayModel = obj.DisplayModels{index};
            state = obj.ViewStates{index};
            obj.Frame.Value = state.frame; obj.PreferredChannel = state.channel;
            obj.SelectedZone = state.selectedROI; obj.RenderKey = '';
        end
        function storeView(obj)
            if obj.ActiveProject == 0 || ~obj.ImageRequested, return; end
            name = obj.Channels.Items{obj.Channels.Value};
            obj.ViewStates{obj.ActiveProject} = struct('frame',obj.Frame.Value, ...
                'channel',name,'selectedROI',obj.SelectedZone);
        end
        function selectCurrentNode(obj)
            obj.BrowserProcessor = 0;
            if ~isempty(obj.Session.Classifier)
                obj.Classifiers.selectROI(obj.Session.Classifier,obj.Session.Zone);
            end
            if obj.Session.Zone > 0, obj.BrowserLevel = 'roi';
            elseif obj.Session.Position > 0, obj.BrowserLevel = 'fov';
            else, obj.BrowserLevel = 'project'; end
        end
        function selectProjectNode(obj)
            obj.BrowserProcessor = 0;
            obj.BrowserLevel = 'project';
        end
        function openZone(obj,index)
            if obj.DrawingROI, return; end
            obj.Session.selectZone(index);
            if index > 0, obj.SelectedZone = index; end
            obj.selectCurrentNode(); obj.refreshView();
        end
        function rememberImageView(obj)
            k = obj.ActiveImageView;
            if k == 0 || ~obj.ImageRequested || isempty(obj.Frame), return; end
            state = obj.ImageViews(k);
            % activate() saves before replacing the project's controls.
            if ~isequal(state.project,obj.Session.Project), return; end
            % A queued callback may refresh the new tab before its pixels
            % replace the outgoing image. Only snapshot a rendered context.
            key = sprintf('%d:%d:%d',obj.ActiveProject,state.position,state.zone);
            if ~strcmp(obj.RenderKey,key), return; end
            state.frame = obj.Frame.Value;
            state.channel = obj.Channels.Items{obj.Channels.Value};
            state.overlay = obj.OverlayChannels.Value;
            state.xlim = obj.Axes.XLim; state.ylim = obj.Axes.YLim;
            obj.ImageViews(k) = state;
        end
        function syncImageView(obj)
            if obj.SwitchingImageView, return; end
            obj.rememberImageView();
            if obj.Session.Position == 0, return; end
            obj.SwitchingImageView = true;
            guard = onCleanup(@()obj.endImageSwitch());
            k = find(arrayfun(@(view)isequal(view.project,obj.Session.Project) && ...
                view.position == obj.Session.Position && view.zone == obj.Session.Zone,obj.ImageViews),1);
            if isempty(k)
                tab = uitab(obj.ImageTabs,'Tag','image-context-tab');
                obj.NextImageTabId = obj.NextImageTabId+1;
                tab.UserData = sprintf('image-%d',obj.NextImageTabId);
                menu = uicontextmenu(obj.Figure);
                uimenu(menu,'Text','Close','MenuSelectedFcn',@(~,~)obj.closeImageView(tab));
                tab.ContextMenu = menu;
                obj.ImageViews(end+1) = struct('tab',tab,'project',obj.Session.Project, ...
                    'position',obj.Session.Position,'zone',obj.Session.Zone, ...
                    'frame',obj.Frame.Value,'channel','','overlay',obj.OverlayChannels.Value, ...
                    'xlim',[],'ylim',[]);
                k = numel(obj.ImageViews);
            end
            state = obj.ImageViews(k);
            if state.zone == 0 && ~isempty(obj.Session.Classifier)
                state.tab.Title = ['Classifier: ' char(string(obj.Session.Classifier.strid))];
            elseif state.zone == 0
                state.tab.Title = ['Image: FOV ' char(string(state.project.fov(state.position).id))];
            else
                state.tab.Title = sprintf('ROI %d',state.zone);
            end
            state.tab.Tooltip = obj.Session.breadcrumb();
            if k ~= obj.ActiveImageView
                obj.Frame.Value = state.frame; obj.PreferredChannel = state.channel;
                obj.OverlayChannels.Value = state.overlay; obj.RenderKey = '';
                obj.ActiveImageView = k;
            end
            obj.ImageTabs.SelectedTab = state.tab;
            empty = findall(obj.ImageTabs,'Tag','empty-image-tab');
            delete(empty);
            obj.syncImageTabStrip();
        end
        function syncImageTabStrip(obj)
            if isempty(obj.ImageTabStrip) || ~isvalid(obj.ImageTabStrip), return; end
            tabs = struct('id',{},'title',{},'tooltip',{}); selected = '';
            for k = 1:numel(obj.ImageViews)
                tab = obj.ImageViews(k).tab;
                tabs(end+1) = struct('id',tab.UserData,'title',tab.Title,'tooltip',tab.Tooltip); %#ok<AGROW>
                if k == obj.ActiveImageView, selected = tab.UserData; end
            end
            obj.ImageTabRevision = obj.ImageTabRevision+1;
            obj.ImageTabStrip.Data = struct('revision',obj.ImageTabRevision,'tabs',tabs,'selected',selected);
        end
        function imageTabEvent(obj,event)
            if obj.Closing || obj.SwitchingImageView || obj.DrawingROI || ~isstruct(event) || ...
                    ~all(isfield(event,{'action','id'})), return; end
            k = find(arrayfun(@(view)strcmp(view.tab.UserData,event.id),obj.ImageViews),1);
            if isempty(k), return; end % Closed IDs are never reused.
            tab = obj.ImageViews(k).tab;
            switch char(event.action)
                case 'close', obj.closeImageView(tab);
                case 'select'
                    obj.ImageTabs.SelectedTab = tab; obj.imageTabSelected();
            end
            if obj.ImageRequested, obj.focusImage(); end
        end
        function imageTabSelected(obj)
            if obj.SwitchingImageView || obj.Closing, return; end
            if obj.DrawingROI
                if obj.ActiveImageView > 0, obj.ImageTabs.SelectedTab = obj.ImageViews(obj.ActiveImageView).tab; end
                return;
            end
            k = find(arrayfun(@(view)isequal(view.tab,obj.ImageTabs.SelectedTab),obj.ImageViews),1);
            if isempty(k) || k == obj.ActiveImageView, return; end
            obj.cancelPreview(); obj.rememberImageView();
            state = obj.ImageViews(k);
            project = obj.findProject(state.project);
            if project == 0, obj.closeImageView(state.tab); return; end
            obj.activate(project);
            obj.Session.selectPosition(state.position); obj.Session.selectZone(state.zone);
            if state.zone > 0, obj.SelectedZone = state.zone; end
            % syncImageView must not save the outgoing controls a second time.
            obj.ActiveImageView = 0;
            obj.selectCurrentNode(); obj.refreshView(true);
        end
        function closeImageView(obj,tab)
            if obj.DrawingROI, return; end
            k = find(arrayfun(@(view)isequal(view.tab,tab),obj.ImageViews),1);
            if isempty(k), return; end
            if k == obj.ActiveImageView
                other = setdiff(1:numel(obj.ImageViews),k,'stable');
                if ~isempty(other)
                    obj.ImageTabs.SelectedTab = obj.ImageViews(other(1)).tab;
                    obj.imageTabSelected();
                else
                    uitab(obj.ImageTabs,'Title','Image','Tag','empty-image-tab');
                    obj.cancelPreview(); obj.closeROITool(); obj.closeContourTool(); obj.closeTracksTool();
                    obj.ImageRequested = false; obj.clearImagePanels();
                    obj.RenderKey = ''; obj.setControls({},1); obj.FrameCount.Text = '';
                    obj.CopyMenu.Enable = 'off';
                    obj.LoadImage.Text = 'Load Image'; obj.Status.Text = 'Ready'; obj.Status.Tooltip = 'Ready';
                    obj.ActiveImageView = 0;
                    if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.onRender(); end
                    if ~isempty(obj.Data) && isvalid(obj.Data), obj.Data.onFrame(); end
                end
            end
            menu = tab.ContextMenu;
            obj.ImageViews(k) = [];
            if obj.ActiveImageView > k, obj.ActiveImageView = obj.ActiveImageView-1; end
            delete(tab); delete(menu);
            obj.syncImageTabStrip();
            obj.refreshProjectBrowser();
        end
        function forgetImageViews(obj,project)
            obj.SwitchingImageView = true;
            guard = onCleanup(@()obj.endImageSwitch());
            indices = find(arrayfun(@(view)isequal(view.project,project),obj.ImageViews));
            if any(indices == obj.ActiveImageView)
                uitab(obj.ImageTabs,'Title','Image','Tag','empty-image-tab');
                obj.ActiveImageView = 0;
            else
                obj.ActiveImageView = obj.ActiveImageView-sum(indices < obj.ActiveImageView);
            end
            for k = indices
                menu = obj.ImageViews(k).tab.ContextMenu;
                delete(obj.ImageViews(k).tab); delete(menu);
            end
            obj.ImageViews(indices) = [];
            obj.syncImageTabStrip();
        end
        function endImageSwitch(obj)
            obj.SwitchingImageView = false;
        end
        function returnToPosition(obj)
            if obj.Session.Position == 0, return; end
            obj.openZone(0);
        end
        function refreshView(obj,loadImage)
            obj.cancelPreview();
            if nargin < 2, loadImage = true; end
            if loadImage
                if strcmp(obj.BrowserLevel,'project'), obj.selectCurrentNode(); end
                obj.syncImageView();
            end
            if ~isa(obj.Pipeline.OnStatus,'detecdivui.Callback'), obj.rebindCallbacks(); end
            obj.refreshProjectInfo();
            if ~isempty(obj.Data) && isvalid(obj.Data), obj.Data.setContext(); end
            if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.setContext(); end
            if obj.hasROIWidget() && obj.ROIs.setContext(obj.Session), obj.closeROITool(); end
            if obj.Session.Position == 0 || obj.Session.Zone > 0, obj.closeROITool(); end
            if obj.Session.Zone == 0 || ~obj.annotationEditingAllowed(), obj.closeContourTool(); obj.closeTracksTool(); end
            obj.EditContoursMenu.Enable = obj.onOff(obj.Session.Zone > 0 && obj.annotationEditingAllowed());
            obj.EditTracksMenu.Enable = obj.EditContoursMenu.Enable;
            isClassifier = ~isempty(obj.Session.Classifier);
            roiEnabled = obj.onOff(obj.Session.Position > 0 && ~isClassifier);
            for k = 1:numel(obj.ProcessCommands), obj.ProcessCommands{k}.Enable = roiEnabled; end
            obj.AssistantSegmentationMenu.Enable = obj.onOff(obj.Session.Zone>0 && ~isClassifier);
            obj.ProjectRunsMenu.Enable = obj.onOff(~isempty(obj.Session.Project) && ~isClassifier);
            obj.DefineROIMenu.Enable = roiEnabled;
            obj.ImageROIMenu.Enable = roiEnabled; obj.BrowserROIMenu.Enable = roiEnabled;
            if isClassifier, obj.Pipeline.setContext(detecdivui.Session());
            else, obj.Pipeline.setContext(obj.Session); end
            obj.updateImageContext();
            obj.CloseMenu.Enable = obj.onOff(obj.ActiveProject > 0 && ~isClassifier);
            obj.SaveProjectMenu.Enable = obj.onOff(obj.ActiveProject > 0 && ...
                strlength(string(obj.Session.Project.io.path)) > 0 && strlength(string(obj.Session.Project.io.file)) > 0);
            obj.RelinkMenu.Enable = obj.onOff(obj.Session.Position > 0 && ~isClassifier);
            obj.LoadImage.Enable = obj.onOff(obj.Session.Position > 0);
            obj.RelinkImage.Visible = 'off'; obj.MissingRaw = false;
            obj.Back.Enable = obj.onOff(obj.Session.Zone > 0 && ~isClassifier);
            obj.ParentMenu.Enable = obj.Back.Enable;
            obj.Overlays.Enable = obj.onOff(obj.Session.Position > 0 && obj.Session.Zone == 0);
            obj.OverlayMenu.Enable = obj.Overlays.Enable;
            if obj.Session.Position == 0
                obj.setControls({},1);
                obj.clearImagePanels(); obj.RenderKey = '';
                obj.CopyMenu.Enable = 'off';
                obj.ImageRequested = false;
                if ~isempty(obj.Data) && isvalid(obj.Data), obj.Data.onFrame(); end
                obj.LoadImage.Text = 'Load Image';
                obj.Status.Text = 'Ready';
                if obj.ActiveProject > 0, obj.Status.Text = 'No FOVs'; end
                return;
            end
            if ~loadImage
                obj.storeView(); obj.ImageRequested = false;
                if ~isempty(obj.Data) && isvalid(obj.Data), obj.Data.onFrame(); end
                preferred = obj.ViewStates{obj.ActiveProject}.channel;
                obj.setControls({},max(1,obj.Frame.Value));
                obj.PreferredChannel = preferred;
                obj.FrameCount.Text = '';
                obj.clearImagePanels(); obj.RenderKey = '';
                obj.CopyMenu.Enable = 'off'; obj.LoadImage.Text = 'Load Image';
                obj.Status.Text = 'Select a FOV or ROI, or load the current image';
                obj.Status.Tooltip = obj.Status.Text;
                return;
            end
            obj.ImageRequested = true; obj.LoadImage.Text = 'Reload Image';
            activity = obj.Progress.begin('Loading image...'); %#ok<NASGU>
            try
                [names, frames] = obj.Session.dimensions();
                obj.setControls(names,frames);
                obj.DisplayModel.configure(obj.Session,obj.Channels.Value);
                obj.render();
            catch err
                obj.setControls({},1); obj.showError(err);
            end
        end
        function setControls(obj,names,frames)
            oldName = obj.Channels.Items{obj.Channels.Value};
            if ~isempty(obj.PreferredChannel)
                oldName = obj.PreferredChannel; obj.PreferredChannel = '';
            end
            available = ~isempty(names);
            if ~available, names = {'—'}; end
            names = matlab.lang.makeUniqueStrings(names);
            obj.Channels.ItemsData = [];
            obj.Channels.Items = names;
            obj.Channels.ItemsData = 1:numel(names);
            chosen = find(strcmp(names,oldName),1);
            if isempty(chosen), chosen = 1; end
            obj.Channels.Value = chosen;
            obj.Channels.Enable = obj.onOff(available);
            if ~available, obj.clearLayerControls(); end
            obj.MaxFrame = frames;
            obj.Frame.Value = min(obj.Frame.Value,frames);
            obj.Frame.Enable = obj.onOff(available && frames > 1);
            obj.FrameCount.Text = sprintf('/ %d',frames);
            obj.TimeSlider.Value = 1;
            obj.TimeSlider.Limits = [1 max(2,frames)];
            obj.TimeSlider.Value = obj.Frame.Value;
            obj.TimeSlider.Enable = obj.onOff(available && frames > 1);
            obj.updateFrameActions(available);
            obj.applyNavigation(); obj.refreshKeyboard();
        end
        function updateFrameActions(obj,available)
            obj.Previous.Enable = obj.onOff(available && obj.Frame.Value > 1);
            obj.Next.Enable = obj.onOff(available && obj.Frame.Value < obj.MaxFrame);
            obj.PreviousMenu.Enable = obj.Previous.Enable;
            obj.NextMenu.Enable = obj.Next.Enable;
            obj.JumpBackMenu.Enable = obj.Previous.Enable;
            obj.JumpForwardMenu.Enable = obj.Next.Enable;
        end
        function refreshKeyboard(obj)
            if isempty(obj.KeyboardView) || ~isvalid(obj.KeyboardView) || obj.Closing, return; end
            toolActive = obj.hasROIWidget() && isequal(obj.DisplayTabs.SelectedTab,obj.ROIsTab);
            editing = obj.hasMaskWidget() && obj.Masks.Active;
            tracking = obj.hasTracksWidget() && obj.Tracks.Active;
            enabled = obj.ImageRequested && obj.Session.Position > 0 && ...
                ~isempty(findall(obj.Axes,'Type','image')) && ~obj.DrawingROI;
            selection = {obj.Session.Project,obj.Session.Position,obj.Session.Zone,enabled,editing,tracking,toolActive};
            if ~isequal(selection,obj.KeyboardSelection)
                obj.KeyboardSelection = selection; obj.KeyboardGeneration = obj.KeyboardGeneration+1;
            end
            zoomKeys={'0','1','2','3','4','5','6','7','8','9'};
            state = struct('context',sprintf('%d',obj.KeyboardGeneration),'enabled',enabled, ...
                'keys',{[obj.frameBindings() zoomKeys]},'ctrlKeys',{{}}, ...
                'focusRequest',obj.KeyboardFocusRequest);
            if toolActive, state.keys=zoomKeys; end
            if editing, state.keys = [state.keys obj.Masks.shortcuts()]; state.ctrlKeys = {'z','y'}; end
            if tracking, state.keys = [state.keys {'escape','delete'}]; state.ctrlKeys = {'z','y'}; end
            if isequal(state,obj.KeyboardState), return; end
            obj.KeyboardState = state; obj.KeyboardView.Data = state;
        end
        function imageKey(obj,event)
            if obj.Closing || ~isstruct(event) || ~all(isfield(event,{'action','context','key'})) || ...
                    ~strcmp(event.action,'key'), return; end
            obj.refreshKeyboard();
            state = obj.KeyboardState;
            if ~state.enabled || ~strcmp(event.context,state.context), return; end
            ctrl = isfield(event,'ctrl') && event.ctrl;
            key = lower(char(event.key));
            if ~ctrl && ~any(strcmp(key,state.keys)), return; end
            [frameKeys,offsets]=obj.frameBindings();
            navigationKeys = [frameKeys {'0','1','2','3','4','5','6','7','8','9'}];
            if ~ctrl && any(strcmp(key,{'0','1','2','3','4','5','6','7','8','9'}))
                obj.zoomRegion(str2double(key)); return;
            end
            if obj.hasTracksWidget() && obj.Tracks.Active && (ctrl || ~any(strcmpi(key,navigationKeys)))
                obj.Tracks.key(char(event.key),ctrl); return;
            end
            if obj.hasMaskWidget() && obj.Masks.Active && (ctrl || ~any(strcmpi(key,navigationKeys)))
                obj.Masks.key(char(event.key),ctrl); return;
            end
            index = find(strcmpi(key,frameKeys),1);
            if ctrl, return; end
            if strcmp(key,'l'), index=5; elseif strcmp(key,'m'), index=6; end
            if isempty(index), return; end
            frame = min(obj.MaxFrame,max(1,obj.Frame.Value+offsets(index)));
            if frame ~= obj.Frame.Value, obj.setFrame(frame); end
        end
        function [keys,offsets]=frameBindings(obj)
            keys={'leftarrow','rightarrow',obj.JumpKeys{1},obj.JumpKeys{2},'l','m'};
            offsets=[-1 1 -10 10 -10 10];
        end
        function showShortcuts(obj)
            if ~isempty(obj.ShortcutFigure) && isvalid(obj.ShortcutFigure)
                figure(obj.ShortcutFigure); delete(obj.ShortcutFigure.Children);
            else
                obj.ShortcutFigure = uifigure('Name','Keyboard Shortcuts','Tag','keyboard-shortcuts', ...
                    'Position',[200 200 580 360]);
            end
            grid = uigridlayout(obj.ShortcutFigure,[2 1]); grid.RowHeight = {'1x',28};
            rows = {'Left Arrow','Previous frame','Image browsing'; ...
                'Right Arrow','Next frame','Image browsing'; ...
                upper(obj.JumpKeys{1}),'Back 10 frames','Image browsing'; ...
                upper(obj.JumpKeys{2}),'Forward 10 frames','Image browsing'; ...
                'L / M','Back / forward 10 frames','Image browsing'; ...
                'Numpad 1–9','Zoom to one third: 7–9 top, 1–3 bottom','Image browsing'; ...
                '0','Fit the complete image','Image browsing'; ...
                'Zoom / Pan','Rectangle zoom / drag image','Image buttons'; ...
                'Ctrl+O','Open project','Main window'; 'Ctrl+S','Save project','Main window'; ...
                'Ctrl+W','Close project','Main window'; 'Ctrl+C','Copy image','Main window'; ...
                'Ctrl+R','Reload image','Main window'};
            if obj.hasMaskWidget()
                keys = obj.Masks.shortcuts();
                rows = [rows; {'Delete','Delete selected label on this frame','Masks'; ...
                    upper(keys{5}),'Fill selected label holes','Masks'; ...
                    [upper(keys{6}) ' / ' upper(keys{7})],'Decrease / increase mask opacity','Masks'; ...
                    'Up / Down Arrow','Increase / decrease mask opacity','Masks'; ...
                    'Ctrl+Z / Ctrl+Y','Undo / redo annotation edit','Masks'; ...
                    'Escape','Cancel stroke / return to Select','Masks'; ...
                    '[ / ]','Decrease / increase brush radius','Masks'; ...
                    'Shift or Ctrl + drag','Erase with the brush','Masks'; ...
                    'Click','Select mask','Masks'; ...
                    'Double-click','Follow mask and fill holes in Brush / select assigned track in Select','Masks'}];
            end
            if obj.hasTracksWidget()
                rows = [rows; {'Delete','Delete selected contour on this frame','Tracks'; ...
                    'Ctrl+Z / Ctrl+Y','Undo / redo shared annotation edit','Tracks'; ...
                    'Escape','Cancel pending link selection','Tracks'}];
            end
            uitable(grid,'Data',rows,'ColumnName',{'Shortcut','Action','Context'}, ...
                'ColumnWidth',{110,'auto',140},'RowName',{},'ColumnEditable',false, ...
                'Tag','keyboard-shortcuts-table');
            uibutton(grid,'Text','Close','ButtonPushedFcn',@(~,~)delete(obj.ShortcutFigure));
        end
        function setFrame(obj,frame)
            if obj.Closing, return; end
            if obj.DrawingROI
                if ~isempty(obj.GestureFrame), obj.Frame.Value=obj.GestureFrame; obj.TimeSlider.Value=obj.GestureFrame; end
                return;
            end
            obj.cancelPreview();
            obj.Frame.Value = min(max(1,frame),obj.MaxFrame); obj.render('',true);
        end
        function queuePreview(obj,kind,value,index)
            if obj.Closing || ~obj.ImageRequested || obj.DrawingROI || isempty(obj.DisplayModel), return; end
            if nargin < 4, index = obj.Channels.Value; end
            obj.PendingPreview = struct('kind',kind,'value',value,'index',index, ...
                'context',{{obj.Session.Project,obj.Session.Position,obj.Session.Zone,obj.DisplayModel}}, ...
                'frame',obj.Frame.Value,'selected',obj.Channels.Value);
            if isempty(obj.PreviewTimer) || ~isvalid(obj.PreviewTimer)
                obj.PreviewTimer = timer('ExecutionMode','singleShot','StartDelay',.06, ...
                    'Tag','DetecDivLiveDisplay','TimerFcn', ...
                    {@detecdivui.Callback.event,detecdivui.Callback(obj,'widgetEvent','preview')});
            end
            if strcmp(obj.PreviewTimer.Running,'off'), start(obj.PreviewTimer); end
        end
        function cancelPreview(obj)
            obj.PendingPreview = [];
            if ~isempty(obj.PreviewTimer) && isvalid(obj.PreviewTimer) && strcmp(obj.PreviewTimer.Running,'on')
                stop(obj.PreviewTimer);
            end
        end
        function flushPreview(obj)
            pending = obj.PendingPreview; obj.PendingPreview = [];
            if isempty(pending) || obj.Closing || ~obj.ImageRequested || obj.DrawingROI || ...
                    ~isequal(pending.context,{obj.Session.Project,obj.Session.Position,obj.Session.Zone,obj.DisplayModel})
                return;
            end
            try
                if strcmp(pending.kind,'frame')
                    value = min(obj.MaxFrame,max(1,round(pending.value)));
                    if value == obj.Frame.Value, return; end
                    obj.Frame.Value = value;
                else
                    if pending.frame ~= obj.Frame.Value || pending.selected ~= obj.Channels.Value, return; end
                    obj.DisplayModel.setLimits(pending.index,pending.value);
                end
                obj.render(pending.kind);
                drawnow limitrate nocallbacks;
            catch err
                obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            end
        end
        function stepFrame(obj,delta)
            if obj.DrawingROI, return; end
            frame = min(obj.MaxFrame,max(1,obj.Frame.Value+delta));
            if frame ~= obj.Frame.Value, obj.setFrame(frame); end
            obj.focusImage();
        end
        function focusImage(obj)
            % Selecting a document does not move focus off its native buttons.
            selected = obj.Host.App.SelectedChild;
            if ~isstruct(selected) || ~isscalar(selected) || ~isfield(selected,'tag') || ~strcmpi(selected.tag,'image') || ...
                    ~obj.Host.Widgets.image.Showing
                obj.Host.focusWidget('Image');
            end
            obj.KeyboardFocusRequest = obj.KeyboardFocusRequest+1;
            obj.refreshKeyboard();
        end
        function render(obj,preview,frameOnly)
            if nargin < 2, preview = ''; end
            if nargin < 3, frameOnly = strcmp(preview,'frame'); end
            if obj.Session.Position == 0 || ~obj.ImageRequested, return; end
            if ~frameOnly
                activity = obj.Progress.begin('Reading image and rendering layers...'); %#ok<NASGU>
            end
            try
                obj.Frame.Value = min(obj.Frame.Value,obj.MaxFrame);
                if ~strcmp(preview,'frame'), obj.TimeSlider.Value = obj.Frame.Value; end
                obj.updateFrameActions(true);
                separated = obj.isSeparated();
                if separated
                    views = obj.DisplayModel.separate(obj.Frame.Value,obj.Channels.Value);
                else
                    view = obj.DisplayModel.compose(obj.Frame.Value,obj.Channels.Value);
                    view.layer = obj.Channels.Value; view.title = ''; views = {view};
                end
                key = sprintf('%d:%d:%d',obj.ActiveProject,obj.Session.Position,obj.Session.Zone);
                keepView = strcmp(key,obj.RenderKey);
                reused = frameOnly && keepView && obj.updateImagePanels(views);
                obj.refreshLayerControls(strcmp(preview,'contrast'),reused);
                if ~reused
                    xl = obj.Axes.XLim; yl = obj.Axes.YLim;
                    obj.suspendNavigation();
                    navigation = onCleanup(@()obj.applyNavigation());
                    obj.renderImagePanels(views,separated,keepView,xl,yl);
                    if ~keepView && obj.ActiveImageView > 0
                        state = obj.ImageViews(obj.ActiveImageView);
                        if ~isempty(state.xlim)
                            for ax = reshape(obj.ImageAxes,1,[])
                                ax.XLim = state.xlim; ax.YLim = state.ylim;
                            end
                        end
                    end
                end
                if obj.hasROIWidget(), obj.ROIs.onRender(); end
                if obj.hasMaskWidget(), obj.Masks.onRender(); end
                if obj.hasTracksWidget(), obj.Tracks.onRender(); end
                if ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.onRender(); end
                obj.showReviewSelection();
                if ~isempty(obj.Data) && isvalid(obj.Data), obj.Data.onFrame(); end
                if ~isempty(obj.Classifiers) && isvalid(obj.Classifiers), obj.Classifiers.onImageFrame(); end
                if ~isempty(obj.MovieExport)&&isvalid(obj.MovieExport), obj.MovieExport.setContext(); end
                if obj.measurementActive(), obj.Measurements.onRender(); end
                if ~reused, clear navigation; end
                obj.refreshKeyboard();
                obj.RenderKey = key; obj.CopyMenu.Enable = 'on';
                source = 'Raw';
                if obj.Session.Zone > 0, source = 'ROI'; end
                names = {obj.DisplayModel.Layers([obj.DisplayModel.Layers.visible]).name};
                separator = ' + '; if separated, separator = ' | '; end
                obj.Status.Text = sprintf('%s | Frame %d / %d | %s',source, ...
                    obj.Frame.Value,obj.MaxFrame,strjoin(names,separator));
                if obj.Session.Zone > 0 && obj.hasMaskWidget() && ...
                        obj.Masks.dirty(obj.Session.Project.fov(obj.Session.Position).roi(obj.Session.Zone))
                    obj.Status.Text = [obj.Status.Text ' | Unsaved annotations'];
                end
                obj.Status.Tooltip = obj.Status.Text;
            catch err
                obj.showError(err);
            end
        end
        function yes = isSeparated(obj)
            yes = ~isempty(obj.OverlayChannels) && isvalid(obj.OverlayChannels) && ~obj.OverlayChannels.Value;
        end
        function ensureImagePanels(obj,count)
            if ~isempty(obj.ImageLink), delete(obj.ImageLink); obj.ImageLink = []; end
            if isempty(obj.ImageAxes), obj.ImageAxes = obj.Axes; end
            if numel(obj.ImageAxes) > count
                delete(obj.ImageAxes(count+1:end)); obj.ImageAxes = obj.ImageAxes(1:count);
            end
            for k = numel(obj.ImageAxes)+1:count
                ax = uiaxes(obj.ImageGrid,'Color',[.07 .09 .11],'Tag','channel-view','Toolbar',[]);
                obj.ImageAxes(k) = detecdivui.ImageAxes.initialize(ax);
            end
            if ~isempty(obj.ImageGrid)
                obj.ImageGrid.ColumnWidth = repmat({'1x'},1,count);
                for k = 1:count, obj.ImageAxes(k).Layout.Row = 1; obj.ImageAxes(k).Layout.Column = k; end
                obj.ImageGrid.RowHeight = {'1x'};
            end
        end
        function clearImagePanels(obj)
            obj.suspendNavigation();
            obj.ensureImagePanels(1); obj.Axes = obj.ImageAxes(1);
            cla(obj.Axes); title(obj.Axes,''); obj.Axes.Tag = 'image-view';
            obj.ImageHandles = gobjects(0); obj.ImageVectors = gobjects(0,1);
            obj.ImageRevision = obj.ImageRevision+1;
            obj.applyNavigation();
            obj.refreshKeyboard();
            if obj.measurementActive(), obj.Measurements.onRender(); end
        end
        function reused = updateImagePanels(obj,views)
            % Frame changes leave the layout, ROI outlines and image callbacks intact.
            reused = false;
            if numel(views) ~= numel(obj.ImageHandles) || ~all(isgraphics(obj.ImageHandles,'image')), return; end
            for k = 1:numel(views)
                h = obj.ImageHandles(k); view = views{k};
                if h.Parent.UserData.layer ~= view.layer || ~isequal(size(h.CData),size(view.pixels)) || ...
                        view.native ~= strcmp(h.CDataMapping,'scaled')
                    return;
                end
            end
            delete(obj.ImageVectors(isgraphics(obj.ImageVectors)));
            obj.ImageVectors = gobjects(0,1);
            for k = 1:numel(views)
                h = obj.ImageHandles(k); view = views{k};
                h.CData = view.pixels;
                if view.native && ~isequal(h.Parent.CLim,view.limits), h.Parent.CLim = view.limits; end
                obj.drawImageVectors(h.Parent,view);
            end
            reused = true;
        end
        function renderImagePanels(obj,views,separated,keepView,xl,yl)
            obj.ensureImagePanels(numel(views)); obj.ImageRevision = obj.ImageRevision+1;
            obj.ImageHandles = gobjects(1,numel(views)); obj.ImageVectors = gobjects(0,1);
            selected = find(cellfun(@(v)v.layer == obj.Channels.Value,views),1);
            matched = ~isempty(selected);
            if isempty(selected), selected = 1; end
            obj.Axes = obj.ImageAxes(selected);
            for k = 1:numel(views)
                ax = obj.ImageAxes(k); view = views{k}; plane = view.pixels; cla(ax);
                ax.Tag = 'channel-view'; if k == selected, ax.Tag = 'image-view'; end
                if view.native
                    imageHandle = imagesc(ax,plane); colormap(ax,gray(256)); ax.CLim = view.limits;
                else
                    imageHandle = image(ax,plane);
                end
                obj.ImageHandles(k) = imageHandle;
                axis(ax,'image'); ax.XTick = []; ax.YTick = []; ax.YDir = 'reverse';
                ax.ContextMenu = obj.ImageMenu; ax.UserData = struct('layer',view.layer);
                callback = detecdivui.Callback(obj,'widgetEvent','imageLayer',view.layer,obj.ImageRevision);
                ax.ButtonDownFcn = {@detecdivui.Callback.eventWithSource,callback};
                set(imageHandle,'ContextMenu',obj.ImageMenu,'ButtonDownFcn',{@detecdivui.Callback.eventWithSource,callback});
                label = ''; if separated, label = view.title; end
                color = [.25 .3 .35]; if matched && k == selected, color = [0 .4 .65]; end
                title(ax,label,'Interpreter','none','FontSize',11,'Color',color);
                if obj.Session.Zone == 0 && obj.Overlays.Value, obj.drawRegions(ax,view.layer); end
                if keepView, ax.XLim = xl; ax.YLim = yl;
                else, ax.XLim = [.5 size(plane,2)+.5]; ax.YLim = [.5 size(plane,1)+.5]; end
                obj.drawImageVectors(ax,view);
            end
            if numel(obj.ImageAxes) > 1, obj.ImageLink = linkprop(obj.ImageAxes,{'XLim','YLim'}); end
        end
        function drawImageVectors(obj,ax,view)
            if isempty(view.vectors), return; end
            options = score_collectDisplayOptions('mode','display','frames',1,'hideStamp',true);
            [~,contours] = score_displayVectorGraphics(ax,1,1,view.vectors,options);
            set(contours,'Tag','mask-contour','HitTest','off','PickableParts','none');
            if view.parentLinkCount > 0
                set(contours(end-view.parentLinkCount+1:end),'Tag','track-link');
            end
            obj.ImageVectors = [obj.ImageVectors; contours(:)];
        end
        function selectImageLayer(obj,index,revision,source,event)
            if nargin < 5, event = []; end
            if revision ~= obj.ImageRevision || obj.DrawingROI || obj.imageNavigationActive(), return; end
            if (obj.hasMaskWidget() && obj.Masks.Active) || (obj.hasTracksWidget() && obj.Tracks.Active), return; end
            if ~any(strcmp(obj.Figure.SelectionType,{'normal','open'})), return; end
            context = obj.contourContext(); label = 0;
            canPick = ~isempty(event) && ~isempty(context.masks) && ~obj.measurementActive();
            if canPick
                ax = ancestor(source,'axes');
                if isempty(ax), return; end
                point = ax.CurrentPoint(1,1:2);
                if (isobject(event) && isprop(event,'IntersectionPoint')) || ...
                        (isstruct(event) && isfield(event,'IntersectionPoint'))
                    point = event.IntersectionPoint(1:2);
                end
                % Keep the hit tolerance fixed in screen pixels when zooming.
                scale = min(ax.InnerPosition(3:4) ./ [diff(ax.XLim) diff(ax.YLim)]);
                radius = 0;
                if isfinite(scale) && scale > 0, radius = 5 / scale; end
                point = reshape(point,1,2);
                [hit,label,position,count] = obj.maskAtPoint(context,point,radius);
                obj.MaskPickPoint = point;
                if hit > 0, index = hit; end
            end
            layers = obj.DisplayModel.Layers;
            if index < 1 || index > numel(layers) || ~layers(index).visible, return; end
            if obj.Channels.Value ~= index
                obj.Channels.Value = index;
                for ax = obj.ImageAxes
                    ax.Tag = 'channel-view'; ax.Title.Color = [.25 .3 .35];
                    if ax.UserData.layer == index
                        obj.Axes = ax; ax.Tag = 'image-view'; ax.Title.Color = [0 .4 .65];
                    end
                end
                obj.refreshLayerControls();
                if obj.hasROIWidget(), obj.ROIs.onRender(); end
                if obj.hasTracksWidget(), obj.Tracks.onRender(); end
                if ~canPick && ~isempty(obj.Objects) && isvalid(obj.Objects), obj.Objects.onRender(); end
                if obj.measurementActive(), obj.Measurements.onRender(); end
            end
            if canPick
                obj.rememberAnnotation(context.roi,layers(index).name,context.frame,label,'image');
                obj.showReviewSelection();
                if label > 0 && ~obj.Host.isWidgetVisible('Objects')
                    obj.Host.openObjects(false);
                end
                if count > 1
                    obj.widgetEvent('status',sprintf('%s · Mask %d (%d/%d) · Click again to cycle', ...
                        layers(index).name,label,position,count));
                end
            end
        end
        function [index,label,position,count] = maskAtPoint(obj,context,point,radius)
            index = 0; label = 0; position = 0; count = 0;
            if any(~isfinite(point)), return; end
            layers = obj.DisplayModel.Layers;
            candidates = find([layers.visible] & ismember({layers.name},context.masks));
            hits = zeros(numel(candidates),4);
            % Break ties in the same order as the image composite.
            for k = fliplr(candidates)
                hasContours = ~strcmp(obj.DisplayModel.labelStyle(k).mode,'Fill');
                if layers(k).opacity == 0 && ~hasContours, continue; end
                mask = obj.DisplayModel.read(k,context.frame);
                extent = [size(mask,2) size(mask,1)];
                first = max(1,ceil(point-radius-.5));
                last = min(extent,floor(point+radius+.5));
                [rows,cols] = find(mask(first(2):last(2),first(1):last(1)) > 0);
                if isempty(rows), continue; end
                cols = cols + first(1) - 1;
                rows = rows + first(2) - 1;
                distances = hypot(max(0,abs(cols-point(1))-.5),max(0,abs(rows-point(2))-.5));
                [distance,at] = min(distances);
                priority = 2;
                if hasContours
                    pixels = mask(sub2ind(size(mask),rows,cols));
                    edge = rows == 1 | rows == extent(2) | cols == 1 | cols == extent(1) | ...
                        pixels ~= mask(sub2ind(size(mask),max(1,rows-1),cols)) | ...
                        pixels ~= mask(sub2ind(size(mask),min(extent(2),rows+1),cols)) | ...
                        pixels ~= mask(sub2ind(size(mask),rows,max(1,cols-1))) | ...
                        pixels ~= mask(sub2ind(size(mask),rows,min(extent(1),cols+1)));
                    edgeDistances = hypot(cols-point(1),rows-point(2));
                    edgeDistances(~edge) = inf;
                    [edgeDistance,edgeAt] = min(edgeDistances);
                    if edgeDistance <= radius
                        distance = edgeDistance; at = edgeAt; priority = 1;
                    end
                end
                if distance > radius, continue; end
                count = count + 1;
                hits(count,:) = [k,double(mask(rows(at),cols(at))),priority,distance];
            end
            if count == 0, return; end
            hits = sortrows(hits(1:count,:),[3 4]);
            position = 1;
            previous = obj.selectedAnnotation();
            if count > 1 && ~isempty(previous) && strcmp(previous.tool,'image') && ...
                    strcmp(previous.channel,obj.activeLayer()) && ...
                    ~isempty(obj.MaskPickPoint) && norm(point-obj.MaskPickPoint) <= radius
                at = find(strcmp({layers(hits(:,1)).name},previous.channel).' & hits(:,2) == previous.label,1);
                if ~isempty(at), position = mod(at,count)+1; end
            end
            index = hits(position,1); label = hits(position,2);
        end
        function drawRegions(obj,ax,layer)
            regions = obj.Session.referenceRegions();
            hold(ax,'on');
            for k = 1:numel(regions)
                r = regions(k); p = r.position; color = [0.25 0.9 0.85];
                if r.index == obj.SelectedZone, color = [1 0.8 0.25]; end
                h = patch(ax,p(1)+[0 p(3) p(3) 0],p(2)+[0 0 p(4) p(4)],color, ...
                    'FaceAlpha',0.025,'EdgeColor',color,'LineWidth',1.5, ...
                    'Tag','zone-overlay','UserData',r.index);
                callback = detecdivui.Callback(obj,'widgetEvent','zone',r.index,layer,obj.ImageRevision);
                h.ButtonDownFcn = {@detecdivui.Callback.event,callback};
                t = text(ax,p(1),p(2),sprintf(' ROI %d',r.index),'Color',color, ...
                    'VerticalAlignment','bottom','FontWeight','bold','Interpreter','none');
                t.ButtonDownFcn = {@detecdivui.Callback.event,callback};
            end
            hold(ax,'off');
        end
        function setOutlines(obj,visible)
            obj.Overlays.Value = visible; obj.OverlayMenu.Checked = obj.onOff(visible); obj.render();
        end
        function resetView(obj)
            if obj.DrawingROI, return; end
            if obj.ActiveImageView > 0
                obj.ImageViews(obj.ActiveImageView).xlim = [];
                obj.ImageViews(obj.ActiveImageView).ylim = [];
            end
            obj.zoomRegion(0);
        end
        function navigationButton(obj,mode,enabled)
            if obj.DrawingROI, return; end
            obj.suspendNavigation();
            if ~enabled, mode='none'; end
            obj.NavigationMode=mode;
            obj.ZoomButton.Value=strcmp(mode,'zoom'); obj.PanButton.Value=strcmp(mode,'pan');
            if obj.hasMaskWidget(), obj.Masks.onRender(); end % Cancel an unfinished brush stroke before navigation.
            if obj.measurementActive(), obj.Measurements.updateNavigation(); end
            obj.applyNavigation(); obj.focusImage();
        end
        function suspendNavigation(obj)
            for ax=reshape(obj.ImageAxes,1,[])
                if ~isgraphics(ax), continue; end
                mode=getappdata(ax,'DetecDivNavigationMode');
                if ~isempty(mode)&&~strcmp(mode,'none')
                    zoom(ax,'off'); pan(ax,'off');
                    setappdata(ax,'DetecDivNavigationMode','none');
                end
            end
        end
        function applyNavigation(obj)
            if ~isvalid(obj)||obj.Closing, return; end
            if isempty(obj.ZoomButton) || ~isgraphics(obj.ZoomButton) || isempty(obj.Axes) || ~isgraphics(obj.Axes), return; end
            loaded=obj.ImageRequested && ~isempty(findall(obj.Axes,'Type','image')) && ~obj.DrawingROI;
            obj.ZoomButton.Enable=obj.onOff(loaded); obj.PanButton.Enable=obj.onOff(loaded); obj.ResetButton.Enable=obj.onOff(loaded);
            editing=(obj.hasMaskWidget()&&obj.Masks.Active)||(obj.hasTracksWidget()&&obj.Tracks.Active);
            for ax=reshape(obj.ImageAxes,1,[])
                if obj.DrawingROI, continue; end
                switch obj.NavigationMode
                    case 'zoom', ax.Interactions=[regionZoomInteraction zoomInteraction];
                    case 'pan', ax.Interactions=[panInteraction zoomInteraction];
                    otherwise
                        if editing, ax.Interactions=[];
                        else, ax.Interactions=zoomInteraction; end
                end
                % Assigning Interactions can auto-disable the container when
                % image/editor callbacks exist. Explicitly enable it last.
                if loaded && (~editing || obj.imageNavigationActive())
                    enableDefaultInteractivity(ax);
                else
                    disableDefaultInteractivity(ax);
                end
                % Explicit web modes survive callback-driven suppression of
                % built-in gestures in an AppContainer FigureDocument.
                mode='none'; if loaded, mode=obj.NavigationMode; end
                if ~isequal(getappdata(ax,'DetecDivNavigationMode'),mode)
                    switch mode
                        case 'zoom', zoom(ax,'on');
                        case 'pan', pan(ax,'on');
                        otherwise, zoom(ax,'off'); pan(ax,'off');
                    end
                    setappdata(ax,'DetecDivNavigationMode',mode);
                end
            end
        end
        function zoomRegion(obj,key)
            if ~obj.ImageRequested || obj.DrawingROI, return; end
            h=findall(obj.Axes,'Type','image'); if isempty(h), return; end
            if obj.hasMaskWidget(), obj.Masks.onRender(); end
            height=size(h(1).CData,1); width=size(h(1).CData,2);
            xl=[.5 width+.5]; yl=[.5 height+.5];
            if key>0
                column=mod(key-1,3); row=2-floor((key-1)/3);
                xl=.5+(column+[0 1])*width/3; yl=.5+(row+[0 1])*height/3;
            end
            for ax=reshape(obj.ImageAxes,1,[]), ax.XLim=xl; ax.YLim=yl; end
            obj.rememberImageView(); obj.applyNavigation(); obj.focusImage();
        end
        function reloadImage(obj)
            obj.loadCurrentImage();
        end
        function soloLayer(obj)
            if ~obj.ImageRequested || isempty(obj.DisplayModel) || isempty(obj.DisplayModel.Layers), return; end
            obj.cancelPreview();
            obj.DisplayModel.solo(obj.Channels.Value); obj.render();
        end
        function editLayer(obj,action)
            if ~obj.ImageRequested || isempty(obj.DisplayModel), return; end
            obj.cancelPreview();
            activity = obj.DisplayProgress.begin('Updating display...'); %#ok<NASGU>
            index = obj.Channels.Value;
            try
                switch action
                    case 'limits', obj.DisplayModel.setLimits(index,[obj.MinField.Value obj.MaxField.Value]);
                    case 'range', obj.DisplayModel.setLimits(index,obj.ContrastSlider.Value);
                    case 'auto', obj.DisplayModel.autoContrast(index,obj.Frame.Value);
                    case 'opacity', obj.DisplayModel.setOpacity(index,obj.OpacitySlider.Value);
                    case 'color', obj.DisplayModel.setColor(index,obj.ColorField.Value);
                    case 'picker', obj.DisplayModel.setColor(index,sprintf('%.8g %.8g %.8g',obj.ColorPicker.Value));
                    case 'kind', obj.DisplayModel.setKind(index,obj.LayerKind.Value);
                    case 'mask-style', obj.DisplayModel.setLabelStyle(index,obj.MaskStyle.Value,obj.MaskWidth.Value);
                    case 'presentation'
                end
                obj.render();
                if strcmp(action,'presentation'), obj.focusImage(); end
            catch err
                obj.refreshLayerControls(); obj.Status.Text = err.message;
            end
        end
        function refreshLayerControls(obj,previewContrast,frameOnly)
            if nargin < 2, previewContrast = false; end
            if nargin < 3, frameOnly = false; end
            layers = obj.DisplayModel.Layers;
            if isempty(layers), obj.clearLayerControls(); return; end
            obj.syncPresetControls();
            index = obj.Channels.Value;
            overlay = ~obj.isSeparated();
            previous = obj.LayerTable.State;
            if ~frameOnly || ~isequaln(previous.layers,layers) || previous.selected ~= index || previous.overlay ~= overlay
                obj.LayerTable.update(layers,index,overlay);
            end
            if ~isempty(obj.OverlayChannels), obj.OverlayChannels.Enable = 'on'; end
            layer = obj.DisplayModel.Layers(index);
            isLabel = strcmp(layer.kind,'Labels'); isRGB = strcmp(layer.kind,'RGB');
            if ~isempty(obj.MaskOptions) && isvalid(obj.MaskOptions)
                rows = obj.MaskOptions.Parent.RowHeight; rows{5} = 0; rows{6} = 150;
                rows(7:9) = {0,28,28}; rows{10} = 0;
                obj.MaskOptions.Visible = obj.onOff(isLabel);
                obj.Histogram.View.Visible = obj.onOff(~isLabel);
                obj.ContrastSlider.Visible = obj.onOff(~isLabel); obj.AutoButton.Visible = obj.onOff(~isLabel);
                if isLabel
                    rows{5} = 28; rows{6} = 0;
                    rows(7:9) = {0,0,0};
                    style = obj.DisplayModel.labelStyle(index);
                    obj.MaskStyle.Value = style.mode; obj.MaskWidth.Value = style.width;
                    obj.MaskWidth.Enable = obj.onOff(~strcmp(style.mode,'Fill'));
                end
                obj.MaskOptions.Parent.RowHeight = rows;
            end
            if ~isLabel
                plane = obj.DisplayModel.read(index,obj.Frame.Value);
                layer = obj.DisplayModel.Layers(index);
            end
            if isRGB, obj.LayerKind.Items = {'RGB'};
            else, obj.LayerKind.Items = {'Intensity','Labels'}; end
            obj.LayerKind.Value = layer.kind; obj.LayerKind.Enable = obj.onOff(~isRGB);
            if ~any(strcmp(obj.ColorField.Items,layer.color)), obj.ColorField.Items{end+1} = layer.color; end
            obj.ColorField.Value = layer.color; obj.ColorField.Enable = obj.onOff(~isRGB);
            rgb = sscanf(strrep(layer.color,',',' '),'%f');
            if numel(rgb) ~= 3 || any(~isfinite(rgb) | rgb < 0 | rgb > 1), rgb = [1 1 1]; end
            obj.ColorPicker.Value = reshape(rgb,1,3); obj.ColorPicker.Enable = obj.onOff(~isRGB);
            obj.OpacitySlider.Value = layer.opacity; obj.OpacitySlider.Enable = obj.onOff(isLabel || ~obj.isSeparated());
            for control = {obj.MinField,obj.MaxField,obj.ContrastSlider,obj.AutoButton}
                item = control{1}; item.Enable = obj.onOff(~isLabel);
            end
            if ~isLabel
                obj.MinField.Value = layer.limits(1); obj.MaxField.Value = layer.limits(2);
                values = double(plane(isfinite(plane)));
                bounds = layer.limits;
                if ~isempty(values), bounds = [min(min(values(:)),bounds(1)),max(max(values(:)),bounds(2))]; end
                if ~previewContrast
                    obj.ContrastSlider.Limits = [min(bounds(1),obj.ContrastSlider.Limits(1)), ...
                        max(bounds(2),obj.ContrastSlider.Limits(2))];
                    obj.ContrastSlider.Value = layer.limits;
                    obj.ContrastSlider.Limits = bounds;
                end
            end
            obj.layoutDisplayTools();
            obj.Histogram.update(obj.DisplayModel,obj.Frame.Value,index, ...
                {obj.Session.Project,obj.Session.Position,obj.Session.Zone});
        end
        function layoutDisplayTools(obj)
            if ~isgraphics(obj.DisplayTools) || isempty(obj.Histogram) || ~isgraphics(obj.HistogramButton), return; end
            compact = obj.DisplayTools.Parent.InnerPosition(4) < 650;
            rows = obj.DisplayTools.RowHeight;
            spacing = 6;
            rows{2} = '1x';
            if compact, spacing = 4; end
            show = ~compact;
            if ~isempty(obj.HistogramRequested), show = obj.HistogramRequested; end
            isLabel = strcmp(obj.MaskOptions.Visible,'on');
            obj.HistogramButton.Value = show; obj.HistogramButton.Enable = obj.onOff(~isLabel && obj.ImageRequested);
            show = show && ~isLabel;
            rows{6} = 0; if show, rows{6} = 150; end
            obj.Histogram.View.Visible = obj.onOff(show);
            if obj.DisplayTools.RowSpacing ~= spacing, obj.DisplayTools.RowSpacing = spacing; end
            if ~isequal(obj.DisplayTools.RowHeight,rows), obj.DisplayTools.RowHeight = rows; end
        end
        function clearLayerControls(obj)
            obj.syncPresetControls(false);
            if ~isempty(obj.OverlayChannels), obj.OverlayChannels.Enable = 'off'; end
            obj.LayerTable.update(struct([]),0); obj.Histogram.clear();
            if ~isempty(obj.MaskOptions) && isvalid(obj.MaskOptions)
                obj.MaskOptions.Visible = 'off'; obj.Histogram.View.Visible = 'on';
                obj.ContrastSlider.Visible = 'on'; obj.AutoButton.Visible = 'on';
                rows = obj.MaskOptions.Parent.RowHeight; rows{5} = 0; rows{6} = 150;
                rows(7:9) = {0,28,28}; rows{10} = 0;
                obj.MaskOptions.Parent.RowHeight = rows;
            end
            for control = {obj.LayerKind,obj.ColorField,obj.ColorPicker,obj.MinField,obj.MaxField, ...
                    obj.ContrastSlider,obj.AutoButton,obj.OpacitySlider}
                item = control{1}; item.Enable = 'off';
            end
            obj.layoutDisplayTools();
        end
        function syncPresetControls(obj,enabled)
            if nargin<2, enabled = obj.ImageRequested && ~isempty(obj.DisplayModel) && ~isempty(obj.DisplayModel.Layers); end
            if isgraphics(obj.PresetButton), obj.PresetButton.Enable = obj.onOff(enabled); end
            for k = 1:4
                available = enabled && (k~=2 || ~isempty(obj.PresetClipboard));
                if numel(obj.PresetCommands)>=k, obj.PresetCommands{k}.Enable = obj.onOff(available); end
                if numel(obj.PresetItems)>=k && isgraphics(obj.PresetItems(k))
                    obj.PresetItems(k).Enable = obj.onOff(available);
                end
            end
        end
        function editLayerRow(obj,action,index,value)
            if ~obj.ImageRequested || isempty(obj.DisplayModel), return; end
            if strcmp(action,'limits-preview')
                obj.queuePreview('contrast',value,index); return;
            end
            obj.cancelPreview();
            activity = obj.DisplayProgress.begin('Updating display...'); %#ok<NASGU>
            try
                validateattributes(index,{'numeric'},{'scalar','integer','positive','<=',numel(obj.DisplayModel.Layers)});
                switch action
                    case 'select', obj.Channels.Value = index;
                    case 'visible'
                        validateattributes(value,{'logical'},{'scalar'});
                        obj.DisplayModel.setVisible(index,value);
                        if value, obj.Channels.Value = index; end
                    case 'limits', obj.DisplayModel.setLimits(index,value); obj.Channels.Value = index;
                    case 'opacity', obj.DisplayModel.setOpacity(index,value);
                    case 'color'
                        validateattributes(value,{'numeric'},{'vector','numel',3,'finite','>=',0,'<=',1});
                        obj.DisplayModel.setColor(index,sprintf('%.8g %.8g %.8g',value));
                    case 'histogram'
                    otherwise, return;
                end
                obj.render();
                if strcmp(action,'visible') && value && strcmp(obj.DisplayModel.Layers(index).kind,'Labels')
                    obj.Host.openObjects(false);
                    if ~isempty(obj.Objects)&&isvalid(obj.Objects), obj.Objects.onRender(); end
                end
            catch err
                obj.refreshLayerControls(); obj.Status.Text = err.message;
            end
        end
        function copyImage(obj)
            activity = obj.Progress.begin('Copying image...'); %#ok<NASGU>
            try
                copygraphics(obj.Axes);
            catch err
                obj.Status.Text = err.message;
            end
        end
        function showError(obj,err)
            obj.clearImagePanels(); obj.RenderKey = ''; obj.CopyMenu.Enable = 'off';
            obj.clearLayerControls();
            obj.MissingRaw = strcmp(err.identifier,'detecdivui:RawSourceMissing');
            obj.RelinkImage.Visible = obj.onOff(obj.MissingRaw);
            obj.Status.Text = err.message; obj.Status.Tooltip = err.message;
            title(obj.Axes,'Image unavailable');
        end
    end
    methods (Static, Access = private)
        function name = projectName(project)
            name = char(string(project.io.file));
            if isempty(name), name = 'Untitled Project'; end
        end
        function value = onOff(condition)
            if condition, value = 'on'; else, value = 'off'; end
        end
    end
end
