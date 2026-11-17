function newRunTest(previewPath)
%NEWRUNTEST Native run configuration, graph selection and real JSON round-trip.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); cleanup = onCleanup(@()rmdir(folder,'s'));
project = shallow(); project.io.path = folder; project.io.file = 'Graph experiment';
mkdir(fullfile(folder,project.io.file));
project.fov(1).id = 'PosA'; project.fov(1).frames = 5;
project.fov(2) = fov(); project.fov(2).id = 'PosB'; project.fov(2).frames = 5;
for k = 1:2
    project.fov(k).roi(1) = roi('trap_a',[1 1 8 8]);
    project.fov(k).roi(2) = roi('trap_b',[9 1 8 8]);
end
template = pipelineConstruct(folder,'Cell analysis',1);
p = roiGrid.setparam(); p.mode = 'grid'; p.gridCount = 2; p.referenceFrame = 1;
node = struct('id','grid_1','name','Find traps','type','roiGrid','pkg','roiGrid', ...
    'func','roiGrid.process','params',p,'enabled',true);
template.nodes = [node node]; template.nodes(2).id = 'grid_2'; template.nodes(2).name = 'Refine traps';
template.edges = struct('from','grid_1','to','grid_2'); original = template.nodes;
viewer = detecdiv_ui(project,'Visible','off','LayoutFile','','AutoSaveLayout',false,'RecentPipelinesFile','');
closeViewer = onCleanup(@()delete(viewer)); viewer.Pipeline.addTemplate(template);
widget = viewer.Pipeline; figure = widget.SettingsFigure;
details = findall(figure,'Tag','pipeline-detail-tabs');
assert(isequal({details.Children.Title},{'Module'}) && isempty(widget.CompactGraph.OnToggle));
new = findall(viewer.widgetFigure('Pipeline'),'Tag','pipeline-new-run'); new.ButtonPushedFcn(new,[]);
assert(isempty(project.processing.pipelineRun) && ~isfolder(fullfile(folder,project.io.file,'pipeline')));
assert(isequal({details.Children.Title},{'Run','Module','Checks','Monitor'}) && strcmp(details.SelectedTab.Title,'Run'));
fields = widget.Setup.Controls;
title = findall(figure,'Tag','pipeline-view-name');
assert(strcmp(title.Text,'Cell analysis - CellAnalysis_1'));
setField(fields.runId,'analysis_1'); setField(fields.fovs,'PosB'); setField(fields.rois,'trap_b');
setField(fields.frames,'1:2:5'); setField(fields.runPolicy,'restart'); setField(fields.outputPolicy,'replace');
setField(fields.gpuPolicy,'cpu'); setField(fields.executionTarget,'local_wsl');
setField(fields.description,'Run setup fixture');
assert(strcmp(title.Text,'Cell analysis - analysis_1'));
library = findall(figure,'Tag','pipeline-library');
detecdivui.Callback.call(library.CellSelectionCallback,library,struct('Indices',1));
assert(isequal({details.Children.Title},{'Module'}) && strcmp(title.Text,'Cell analysis'));
widget.openSettings('Run');
assert(strcmp(details.SelectedTab.Title,'Run') && strcmp(fields.frames.Value,'1:2:5'));
assert(strcmp(title.Text,'Cell analysis - analysis_1'));
toggles = findall(widget.CompactGraph.Axes,'Tag','pipeline-graph-toggle');
toggle = toggles(find(arrayfun(@(h)h.UserData == 1,toggles),1)); toggle.ButtonDownFcn(toggle,[]);
assert(isequal(widget.CompactGraph.Model.included,[false true]));
blocks = findall(widget.CompactGraph.Axes,'Tag','pipeline-graph-node');
block = blocks(find(arrayfun(@(h)h.UserData == 2,blocks),1)); block.ButtonDownFcn(block,[]);
assert(widget.CompactGraph.Model.selected == 2);
moduleTab = findall(figure,'Type','uitab','Title','Module');
assert(isequal(moduleTab.Parent.SelectedTab,moduleTab));
widget.Draft.set('grid_2','referenceFrame',3);
ctx = widget.context();
assert(isequal(ctx.sel.fovs,2) && isequal(ctx.sel.rois,2) && isequal(ctx.sel.frames,[1 3 5]));
assert(isequal(ctx.run.selectedNodes,{'grid_2'}) && strcmp(ctx.run.runPolicy,'restart'));
assert(strcmp(ctx.io.existingPolicy,'replace') && strcmp(ctx.run.gpuPolicy,'cpu'));
assert(strcmp(ctx.exec.python.backend,'wsl'));
assert(isequal(ctx.roiList,project.fov(2).roi(2)) && isempty(ctx.roiList.image));
[~,report] = widget.check('validate');
assert(isscalar(report.nodes) && strcmp(report.nodes.id,'grid_2'));
% Invalid selectors must never broaden to all data or evaluate MATLAB code.
setField(fields.frames,'1+2'); failed = false;
try
    widget.context();
catch
    failed = true;
end
assert(failed); setField(fields.frames,'1:2:5');
saved = widget.saveRun(); assert(~isempty(saved));
assert(strcmp(saved.status,'new') && isfile(fullfile(saved.path,'run.json')));
[loaded,message] = pipelineRunLoad(saved.path); assert(~isempty(loaded),message);
assert(isequal(loaded.ctx.run.selectedNodes,{'grid_2'}) && strcmp(loaded.ctx.io.existingPolicy,'replace'));
assert(isequal(loaded.ctx.sel.frames(:)',[1 3 5]) && loaded.ctx.run.nodeParams(1).params.referenceFrame == 3);
assert(isequal(template.nodes,original) && ~isfield(loaded.ctx,'images'));
launch = findall(figure,'Tag','pipeline-launch');
summary = findall(figure,'Tag','pipeline-run-summary');
assert(strcmp(title.Text,'Cell analysis - analysis_1') && strcmp(fields.runId.Editable,'off'));
assert(strcmp(launch.Enable,'on') && strcmp(summary.Parent.Visible,'off'));
assert(isequal({details.Children.Title},{'Run','Module','Checks','Monitor'}));
assert(strcmp(fields.executionTarget.Value,'local_wsl') && strcmp(fields.fovs.Value,'PosB'));
setField(fields.description,'Edited after save'); setField(fields.frames,'2:2:4');
detecdivui.Callback.call(widget.CompactGraph.OnToggle,1);
assert(isequal(widget.CompactGraph.Model.included,[true true]));
assert(isscalar(project.processing.pipelineRun) && isequal(saved,widget.saveRun()));
[loaded,message] = pipelineRunLoad(saved.path); assert(~isempty(loaded),message);
assert(strcmp(loaded.description,'Edited after save') && isequal(loaded.ctx.sel.frames(:)',[2 4]));
assert(isequal(loaded.ctx.run.selectedNodes(:)',{'grid_1','grid_2'}));
% Historic graph uses the saved snapshot, never an edited current template.
template.nodes(2).name = 'Changed after save'; widget.refresh();
runs = findall(figure,'Tag','pipeline-runs'); runs.CellSelectionCallback(runs,struct('Indices',[1 1]));
assert(strcmp(widget.RunGraph.Model.nodes(2).name,'Refine traps'));
assert(isequal(widget.RunGraph.Model.included,[true true]));
assert(strcmp(widget.CompactGraph.Model.nodes(2).name,'Refine traps'));
other = shallow(); other.io.file = 'Other'; viewer.addProject(other);
assert(isempty(fieldnames(widget.Draft.Settings)));
viewer.addProject(project); assert(widget.selectProjectRun(saved.runId,project));
assert(strcmp(fields.runId.Value,'analysis_1') && strcmp(fields.description.Value,'Edited after save'));
saved.status = 'queued'; widget.widgetEvent('follow');
assert(strcmp(launch.Enable,'off') && strcmp(summary.Parent.Visible,'on') && isempty(widget.CompactGraph.OnToggle));
assert(isequal({details.Children.Title},{'Run','Monitor'}));
widget.openSettings('Monitor'); assert(strcmp(details.SelectedTab.Title,'Monitor'));
saved.status = 'done'; widget.widgetEvent('follow');
assert(isequal({details.Children.Title},{'Run'}) && strcmp(details.SelectedTab.Title,'Run'));
saved.status = 'new'; assert(widget.selectProjectRun(saved.runId,project));
assert(strcmp(launch.Enable,'on') && ~isempty(widget.CompactGraph.OnToggle));
if ~isempty(previewPath)
    viewer.Host.resetLayout(); viewer.Host.show(); viewer.Host.snapshot(); viewer.Host.focusWidget('Pipeline');
    tabs = findall(figure,'Type','uitab','Title','Run'); tabs.Parent.SelectedTab = tabs;
    drawnow; pause(.3); viewer.Host.capture(previewPath);
    tabs = findall(figure,'Type','uitab','Title','Module');
    tabs.Parent.SelectedTab = tabs;
    [parent,name,extension] = fileparts(previewPath); drawnow; pause(.3);
    viewer.Host.capture(fullfile(parent,[name '_graph' extension]));
    % Inspect a longer branched graph at the actual default widget width.
    preview = repmat(node,1,8);
    names = {'Load images','Find traps','Extract ROIs','Combine channels', ...
        'Segment cells','Classify states','Measure fluorescence','Compute lineages'};
    types = {'dataLoader','roiPattern','roiExtract','processor','classifier','classifier','processor','processor'};
    edges = struct('from',{},'to',{});
    for k = 1:8
        preview(k).id = sprintf('step_%d',k); preview(k).name = names{k}; preview(k).type = types{k};
        if k > 1, edges(end+1) = struct('from',sprintf('step_%d',k-1),'to',preview(k).id); end %#ok<AGROW>
    end
    edges(end+1) = struct('from','step_3','to','step_7');
    widget.CompactGraph.show(preview,edges,5,true(1,8)); drawnow; pause(.3);
    assert(widget.CompactGraph.Axes.Parent.Position(4) >= 8*60);
    viewer.Host.capture(fullfile(parent,[name '_long_graph' extension]));
    widget.refresh();
end
widget.selectDraft();
widget.newRun(); assert(isempty(widget.Draft.Overrides) && ~isfield(widget.Draft.Settings,'selectedNodes'));
assert(strcmp(widget.Setup.Controls.runId.Value,'') && isscalar(project.processing.pipelineRun));
assert(isequal(detecdivui.RunSetup.selection('2,1:2'),[2 1]));
assert(isequal(detecdivui.RunSetup.selection('FOV B,FOV A',{'FOV A','FOV B'}),[2 1]));
% Empty module selection is an error, never the backend's shorthand for all.
detecdivui.Callback.call(widget.Graph.OnToggle,1); detecdivui.Callback.call(widget.Graph.OnToggle,2); failed = false;
try
    widget.context();
catch
    failed = true;
end
assert(failed); detecdivui.Callback.call(widget.Graph.OnToggle,2);
% Raw-source settings do not inspect/restrict source positions to the current project.
template.nodes(1).type = 'dataLoader';
setField(fields.inputSourceMode,'raw_dataloader'); setField(fields.rawDataPath,fullfile(folder,'missing raw'));
setField(fields.fovs,'3'); setField(fields.rois,'all');
ctx = widget.context(); assert(~isfield(ctx,'images') && isequal(ctx.sel.fovs,3));
index = find(strcmp({ctx.run.nodeParams.id},'grid_1'));
assert(strcmp(ctx.run.nodeParams(index).params.path,fullfile(folder,'missing raw')));
assert(~ctx.run.nodeParams(index).params.useExistingProjectSources);
disp('New run test passed: graph callbacks, selection, settings, save/load, isolation and historic snapshot.');
end
function setField(control,value)
control.Value = value; control.ValueChangedFcn(control,[]);
end
