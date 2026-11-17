function pipelineLibraryTest(previewPath)
%PIPELINELIBRARYTEST Open and recent pipelines belong to Pipeline, not Projects.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); cleanFolder = onCleanup(@()rmdir(folder,'s'));
recentFile = fullfile(folder,'recentPipelines.mat');
firstSource = makeSource('A'); secondSource = makeSource('B');
firstFile = fullfile(firstSource.path,'pipeline.json'); secondFile = fullfile(secondSource.path,'pipeline.json');
firstBytes = readBytes(firstFile); secondBytes = readBytes(secondFile);
project = shallow(); project.io.file = 'Pipeline library project';
project.fov.id = 'Position'; project.fov.srcpath = {'Z:\unavailable-source'};
project.fov.roi = roi('Existing',[1 1 3 3]); project.fov.roi.image = uint16(ones(3));
originalROI = project.fov.roi;
v = launch(project,false); cleanViewer = onCleanup(@()deleteIfValid(v));
w = v.Pipeline;
assert(isempty(w.Templates) && isempty(w.RecentPipelines.Paths));
first = v.openPipeline(firstFile);
assert(isa(first,'pipeline') && w.Template == first);
assert(isscalar(w.RecentPipelines.Paths) && samePath(w.RecentPipelines.Paths(1),firstFile));
assertNoProjectPipelines(v);
settings = w.Setup.values(); settings.runId = 'Retained run draft'; settings.frames = '1:2';
w.Draft.configure(settings); w.Draft.set('grid','referenceFrame',2); w.refresh();
first.nodes(1).name = 'Unsaved module label';
savedSettings = w.Draft.Settings; savedOverrides = w.Draft.Overrides;

second = v.openPipeline(secondFile);
assert(isa(second,'pipeline') && first ~= second && strcmp(first.strid,second.strid));
assert(numel(w.Templates) == 2 && numel(w.RecentPipelines.Paths) == 2);
assert(samePath(w.RecentPipelines.Paths(1),secondFile));
w.showLibrary(); tree = libraryTree(v); opened = libraryNodes(tree,'open');
assert(numel(opened) == 2,'Pipelines with equal names but different folders were merged.');
selectOpen(v,first);
assert(w.Template == first && isequaln(w.Draft.Settings,savedSettings) && isequaln(w.Draft.Overrides,savedOverrides));
assert(strcmp(w.Template.nodes(1).name,'Unsaved module label'));
w.openRecent(firstFile);
assert(w.Template == first && numel(w.Templates) == 2);
assert(isequaln(w.Draft.Settings,savedSettings) && isequaln(w.Draft.Overrides,savedOverrides));
assert(samePath(w.RecentPipelines.Paths(1),firstFile));
assertNoProjectPipelines(v);

% An unavailable recent entry stays in history and cannot replace the live
% definition or its pending configuration when an explicit open fails.
missing = fullfile(folder,'not-mounted','pipeline.json');
w.RecentPipelines.remember(missing); savedPaths = w.RecentPipelines.Paths;
w.openRecent(missing);
assert(w.Template == first && isequal(w.RecentPipelines.Paths,savedPaths));
assert(isequaln(w.Draft.Settings,savedSettings) && isequaln(w.Draft.Overrides,savedOverrides));
assert(isequal(readBytes(firstFile),firstBytes) && isequal(readBytes(secondFile),secondBytes));

% Switching projects restores each project's own open pipelines and draft.
other = shallow(); other.io.file = 'Other library project'; other.fov.id = 'Other position';
v.addProject(other);
assert(isempty(w.Templates) && isempty(w.Template) && isempty(libraryTree(v).Data));
v.addProject(project);
assert(w.Template == first && numel(libraryNodes(libraryTree(v),'open')) == 2);
assert(isequaln(w.Draft.Settings,savedSettings) && isequaln(w.Draft.Overrides,savedOverrides));

% Recent files are listed only after pressing Open, even if their source is unavailable.
again = launch(project,false); cleanAgain = onCleanup(@()deleteIfValid(again));
assert(isempty(again.Pipeline.Templates) && isempty(again.Pipeline.Template));
assert(isequal(again.Pipeline.RecentPipelines.Paths,savedPaths));
assert(isempty(libraryTree(again).Data));
openButton = findall(again.widgetFigure('Pipeline'),'Tag','pipeline-library-file');
openButton.ButtonPushedFcn(openButton,[]);
dialog = findall(groot,'Tag','pipeline-open-dialog'); assert(isscalar(dialog));
recent = findall(dialog,'Tag','pipeline-open-recent-table');
assert(isequal(recent.Data(:,2),cellstr(savedPaths)));
assert(isscalar(findall(dialog,'Tag','pipeline-open-browse')));
assert(isempty(libraryTree(again).Data) && isempty(again.Pipeline.Template));
selectRecent(dialog,missing);
status = findall(dialog,'Tag','pipeline-open-status');
assert(isgraphics(dialog) && ~isempty(status.Text) && isempty(again.Pipeline.Template));
selectRecent(dialog,firstFile);
assert(~isgraphics(dialog));
reopened = again.Pipeline.Template;
assert(isa(reopened,'pipeline') && reopened ~= first);
assert(strcmp(reopened.nodes(1).name,firstSource.nodes(1).name));
assert(isempty(again.Pipeline.Draft.Overrides));
assertNoProjectPipelines(again);
opened = libraryNodes(libraryTree(again),'open');
assert(isscalar(opened) && samePath(opened.path,firstFile), ...
    'Selecting a recent pipeline did not add it to the current project.');
assert(size(libraryTree(again).Data,1)==1);

% Saving a new independent definition makes it available in the same recent
% store; no project/ROI data or run is created by these file operations.
fresh = again.Pipeline.newTemplate('Saved from widget'); fresh.nodes = firstSource.nodes;
again.Pipeline.saveTemplate(folder); savedFile = fullfile(fresh.path,'pipeline.json');
assert(isfile(savedFile) && samePath(again.Pipeline.RecentPipelines.Paths(1),savedFile));
assertNoProjectPipelines(again);

% Workspace discovery contributes live handles only to the opened list. It
% must not manufacture recent-file records or write the persistent history.
workspace = pipeline(); workspace.strid = 'Workspace only'; workspace.path = fullfile(folder,'missing-workspace-folder');
workspace.nodes = firstSource.nodes; workspaceNodes = workspace.nodes;
variable = matlab.lang.makeUniqueStrings('ddUiLibraryPipeline',evalin('base','who'),namelengthmax);
assignin('base',variable,workspace); cleanPublished = onCleanup(@()evalin('base',['clear ' variable]));
beforeHistory = readBytes(recentFile);
discovered = launch([],true); cleanDiscovered = onCleanup(@()deleteIfValid(discovered));
assert(any(cellfun(@(p)isequal(p,workspace),discovered.Pipeline.Templates)));
assert(~any(strcmp({discovered.WorkspaceObjects.kind},'pipeline')));
assert(isequal(readBytes(recentFile),beforeHistory));
assert(isequaln(workspace.nodes,workspaceNodes));
assertNoProjectPipelines(discovered);
assert(isequal(project.fov.roi,originalROI) && isequal(project.fov.roi.image,uint16(ones(3))));
assert(isempty(project.processing.pipelineRun) && isempty(dir(fullfile(folder,'**','*.h5'))));
assert(isequal(readBytes(firstFile),firstBytes) && isequal(readBytes(secondFile),secondBytes));
if ~isempty(previewPath)
    again.Pipeline.showLibrary(); again.Host.show(); again.Host.focusWidget('Pipeline'); drawnow; pause(.3);
    again.Host.capture(previewPath);
end
disp('Pipeline library test passed: project-scoped lists, retained drafts, recent chooser, missing-file recovery and unchanged project/source data.');

    function template = makeSource(name)
        parent = fullfile(folder,name); mkdir(parent);
        template = pipelineConstruct(parent,'Shared name',1);
        template.nodes = struct('id','grid','name',['Grid ' name],'type','roiGrid','pkg','roiGrid', ...
            'func','roiGrid.process','enabled',true,'params',roiGrid.setparam());
        pipelineSave(template,'Artifacts',false);
    end
    function viewer = launch(target,discover)
        % Native menu polling is irrelevant to direct library callbacks and
        % can reenter CEF while several hidden test viewers are constructed.
        menuTimers = timerfindall('Tag','DetecDivDockMenu');
        if ~isempty(menuTimers), stop(menuTimers); end
        viewer = detecdiv_ui(target,'Visible','off','DiscoverWorkspace',discover,'LayoutFile','', ...
            'AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile',recentFile);
        menuTimers = timerfindall('Tag','DetecDivDockMenu');
        if ~isempty(menuTimers), stop(menuTimers); end
    end
end

function tree = libraryTree(viewer)
tree = findall(viewer.widgetFigure('Pipeline'),'Tag','pipeline-library');
assert(isscalar(tree),'The Pipeline library is unavailable.');
end

function [nodes,indices] = libraryNodes(table,kind)
indices = find(cellfun(@(row)strcmp(row.kind,kind),table.UserData));
nodes = [table.UserData{indices}];
end

function selectOpen(viewer,template)
table = libraryTree(viewer); [nodes,indices] = libraryNodes(table,'open');
match = find(arrayfun(@(node)isequal(node.template,template),nodes),1);
selectRow(table,indices(match));
end

function selectRecent(dialog,path)
table = findall(dialog,'Tag','pipeline-open-recent-table');
row = find(cellfun(@(file)samePath(file,path),table.Data(:,2)),1);
selectRow(table,row);
open = findall(dialog,'Tag','pipeline-open-selected');
assert(strcmp(open.Enable,'on'));
open.ButtonPushedFcn(open,[]);
end

function selectRow(table,row)
assert(~isempty(row),'The pipeline library entry is missing.');
table.Selection = row;
detecdivui.Callback.call(table.CellSelectionCallback,table,struct('Indices',row));
end

function assertNoProjectPipelines(viewer)
assert(~any(strcmp({viewer.WorkspaceObjects.kind},'pipeline')));
browser = findall(viewer.widgetFigure('Projects'),'Tag','projects-browser');
assert(all(cellfun(@(entry)~isa(viewer.Sessions{entry.index}.Project,'pipeline'),browser.Data.projects)));
end

function yes = samePath(a,b)
yes = detecdivui.RecentPipelines.samePath(a,b);
end

function bytes = readBytes(file)
fid = fopen(file,'rb'); assert(fid >= 0,'Cannot read fixture file.'); clean = onCleanup(@()fclose(fid));
bytes = fread(fid,Inf,'*uint8');
end

function deleteIfValid(object)
if ~isempty(object) && isvalid(object), delete(object); end
end
