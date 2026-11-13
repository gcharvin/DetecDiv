function viewer = detecdiv_ui(project, varargin)
%DETECDIV_UI Launch the isolated unified-viewer prototype.
%   viewer = detecdiv_ui() restores the last viewer session and discovers
%   live DetecDiv objects in the base workspace.
%   viewer = detecdiv_ui([]) opens an empty viewer without discovery.
%   viewer = detecdiv_ui(shallowObj) explores an existing project.
%   viewer = detecdiv_ui({projectA,projectB}) opens multiple projects.
%   viewer.addProject(projectC) adds another project to the same tree.
% Configure this worktree with detecdiv_setup_path before calling.
discover = nargin < 1;
if discover, project = []; end
p = inputParser;
p.addParameter('Visible','on',@(x)any(strcmp(x,{'on','off'})));
p.addParameter('LayoutFile',fullfile(prefdir,'DetecDiv','ui-layout-r2026a.json'), ...
    @(x)ischar(x)||(isstring(x)&&isscalar(x)));
p.addParameter('AutoSaveLayout',true,@(x)islogical(x)&&isscalar(x));
p.addParameter('DiscoverWorkspace',discover,@(x)islogical(x)&&isscalar(x));
p.addParameter('RecentProjectsFile',fullfile(prefdir,'recentProjects.mat'),@(x)ischar(x)||(isstring(x)&&isscalar(x)));
p.addParameter('RecentPipelinesFile',fullfile(prefdir,'recentPipelines.mat'),@(x)ischar(x)||(isstring(x)&&isscalar(x)));
p.addParameter('RecentClassifiersFile',fullfile(prefdir,'recentClassifiers.mat'),@(x)ischar(x)||(isstring(x)&&isscalar(x)));
p.addParameter('AssistantProvider',@detecdivui.AssistantIntent.mock,@(x)isa(x,'function_handle'));
p.addParameter('AssistantBudget',detecdivui.AssistantIntent.defaultBudget(),@detecdivui.AssistantIntent.validBudget);
p.parse(varargin{:});
startup = detecdivui.startupGuard('begin'); %#ok<NASGU>
viewer = detecdivui.Viewer(project,p.Results.Visible,p.Results.LayoutFile,p.Results.AutoSaveLayout, ...
    p.Results.RecentProjectsFile,p.Results.RecentPipelinesFile,p.Results.RecentClassifiersFile, ...
    p.Results.AssistantProvider,p.Results.AssistantBudget);
try
    if discover, viewer.restoreSession(~p.Results.DiscoverWorkspace); end
    if p.Results.DiscoverWorkspace, viewer.refreshWorkspace(); end
catch err
    viewer.Host.abortStartup();
    viewer.discardSessionCapture();
    delete(viewer); % Do not leave an orphaned window/menu timer after import fails.
    rethrow(err);
end
end
