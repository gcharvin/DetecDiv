function moduleEditingTest(previewPath)
%MODULEEDITINGTEST Targeted module editing, replacement and protected drafts.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); cleanFolder = onCleanup(@()rmdir(folder,'s'));
project = shallow(); project.io.path = folder; project.io.file = 'Module editing';
project.fov.id = 'Position'; project.fov.srcpath = {'Z:\missing-raw'};
template = pipeline(); template.strid = 'Editable';
params = roiGrid.setparam(); params.mode = 'grid'; params.gridCount = 4;
node = struct('id','grid_a','name','First grid','type','roiGrid','pkg','roiGrid', ...
    'func','roiGrid.process','params',params,'enabled',true);
template.nodes = repmat(node,1,3);
template.nodes(2).id = 'grid_b'; template.nodes(2).name = 'Second grid';
template.nodes(3).id = 'grid_c'; template.nodes(3).name = 'Third grid';
template.edges = [edge('grid_a','grid_b'),edge('grid_a','grid_c'),edge('grid_b','grid_c')];
originalNodes = template.nodes; originalEdges = template.edges;
v = detecdiv_ui(project,'Visible','off','DiscoverWorkspace',false,'LayoutFile','', ...
    'AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','');
cleanup = onCleanup(@()delete(v)); stop(timerfindall('Tag','DetecDivDockMenu'));
w = v.Pipeline; w.addTemplate(template); w.openSettings('Steps');
settings = w.Setup.values(); settings.runId = 'My draft'; settings.frames = '2:5';
settings.selectedNodes = {'grid_a','grid_b','grid_c'};
overrides = [struct('id','grid_a','params',struct('referenceFrame',2)), ...
    struct('id','grid_b','params',struct('referenceFrame',3))];
w.Draft.import(settings,overrides); w.refresh();
figure = v.widgetFigure('Pipeline');
overview = findall(figure,'Tag','pipeline-overview');
details = findall(figure,'Tag','pipeline-detail-tabs');
assert(details.Layout.Row == 2 && isequal(details.Parent,overview.Parent));
assert(ancestor(w.CompactGraph.Axes,'uipanel').Parent.Parent.Parent.Layout.Column == 2);
assert(isempty(findall(figure,'Tag','pipeline-edit-module')) && isempty(findall(figure,'Tag','pipeline-editor')));
invoke(findall(blockMenu('grid_b'),'Tag','pipeline-module-select'));
label = findall(figure,'Tag','pipeline-selected-module');
assert(startsWith(label.Text,'grid_b') && strcmp(details.SelectedTab.Title,'Module'));
invoke(findall(blockMenu('grid_a'),'Tag','pipeline-module-replace'));
picker = findall(groot,'Tag','pipeline-module-picker');
status = findall(figure,'Tag','pipeline-status');
assert(isscalar(picker),'%s',status.Text); delete(picker);
assert(isequaln(template.nodes,originalNodes) && w.Template == template);
invoke(findall(blockMenu('grid_a'),'Tag','pipeline-module-replace'));
choose('roiManual');
assert(strcmp(w.Template.nodes(1).id,'grid_a') && strcmp(w.Template.nodes(1).type,'roiManual'));
assert(~isfield(w.Template.nodes(1).params,'gridCount') && w.Template ~= template);
assert(strcmp(w.Setup.values().runId,'My draft') && strcmp(w.Setup.values().frames,'2:5'));
assert(~w.Draft.has('grid_a','referenceFrame') && w.Draft.has('grid_b','referenceFrame'));
effective = w.Draft.effectiveNodes(); assert(effective(2).params.referenceFrame == 3);
assert(isequaln(w.Template.edges,originalEdges) && isequaln(template.nodes,originalNodes));
add = findall(w.CompactGraph.Axes.ContextMenu,'Tag','pipeline-module-add');
invoke(add); choose('roiGrid');
assert(numel(w.Template.nodes)==4 && strcmp(w.Template.nodes(4).pkg,'roiGrid'));
assert(ismember(w.Template.nodes(4).id,w.Draft.Settings.selectedNodes));
assert(isequaln(w.Template.edges,originalEdges) && isequaln(template.nodes,originalNodes));
if ~isempty(previewPath)
    w.SettingsFigure.Position = [230 140 700 800]; drawnow;
    exportapp(w.SettingsFigure,previewPath);
end
% Historical graphs stay read-only. Use Pipeline creates an editable copy.
run = pipelineRun(); run.runId = 'completed_1'; run.templateId = template.strid;
run.status = 'done'; run.path = fullfile(folder,project.io.file,'pipeline',run.runId);
run.ctx.pipelineSpec = struct('name',template.strid,'nodes',template.nodes, ...
    'edges',template.edges,'branches',struct([]));
run.ctx.run = struct('nodeParams',overrides,'selectedNodes',{{'grid_a','grid_b','grid_c'}});
pipelineRunSave(run); source = fileread(fullfile(run.path,'run.json')); originalContext = run.ctx;
project.processing.pipelineRun = run; w.refresh();
picker = findall(w.SettingsFigure,'Tag','pipeline-run-picker');
picker.Value = run.runId; picker.ValueChangedFcn(picker,[]);
assert(isempty(findall(blockMenu('grid_b'),'Tag','pipeline-module-replace')));
assert(isempty(w.CompactGraph.Axes.ContextMenu));
w.useRunPipeline();
invoke(findall(blockMenu('grid_b'),'Tag','pipeline-module-replace')); choose('roiManual');
assert(strcmp(w.Template.nodes(2).type,'roiManual') && isempty(w.Setup.values().runId));
assert(isequaln(run.ctx,originalContext) && strcmp(fileread(fullfile(run.path,'run.json')),source));
assert(isempty(dir(fullfile(folder,'**','*.h5'))));
% The classifier reference is editable in the template and round-trips through a run.
classiObj = classi('','trained_cells',1,'InitTraining',false);
classiObj.classifierPkg = 'cellposesam'; classiObj.classifyFun = 'cellposesam.classify';
snapshot = fullfile(folder,[classiObj.strid '_classification.mat']);
save(snapshot,'classiObj');
classifierId = classiObj.strid;
classiObj = classi('','other_classifier',2,'InitTraining',false);
classiObj.classifierPkg = 'cnn_lstm'; classiObj.classifyFun = 'cnn_lstm.classify';
wrongSnapshot = fullfile(folder,[classiObj.strid '_classification.mat']);
save(wrongSnapshot,'classiObj');
linked = pipelineConstruct(folder,'Linked classifier',1);
params = cellposesam.executionSpec().defaults;
params.pkg = 'cellposesam'; params.channels = {'Phase'};
linked.nodes = struct('id','cells','name','Segment cells','type','classifier','pkg','cellposesam', ...
    'func','cellposesam.classify','enabled',true,'params',params, ...
    'origin',struct('kind','classifier','id','old_classifier','path',fullfile(folder,'old')));
w.addTemplate(linked); w.selectDraft();
linkButton = findall(figure,'Tag','pipeline-link-classifier');
unlinkButton = findall(figure,'Tag','pipeline-unlink-classifier');
assert(isscalar(linkButton) && strcmp(linkButton.Enable,'on') && strcmp(unlinkButton.Enable,'on'));
w.widgetEvent('linkClassifier',wrongSnapshot);
assert(isequal(w.Template,linked) && contains(status.Text,'cnn_lstm'));
w.widgetEvent('linkClassifier',snapshot);
assert(strcmp(w.Template.nodes.params.moduleId,classifierId) && strcmp(w.Template.nodes.params.modulePath,folder));
assert(isequal(w.Template.nodes.params.channels,{'Phase'}) && ~isfield(linked.nodes.params,'moduleId'));
referenceLabel = findall(figure,'Tag','pipeline-classifier-reference');
assert(contains(referenceLabel.Text,classifierId) && strcmp(referenceLabel.Tooltip,folder));
runDraft = w.draftRun();
assert(strcmp(runDraft.ctx.pipelineSpec.nodes.params.moduleId,classifierId));
pipelineSave(w.Template,'Artifacts',false,'Audit',false);
[reopened,message] = pipelineLoad(w.Template.path);
assert(~isempty(reopened),message);
assert(strcmp(reopened.nodes.params.moduleId,classifierId));
detecdivui.Callback.call(unlinkButton.ButtonPushedFcn,unlinkButton,[]);
assert(strcmp(unlinkButton.Enable,'off') && ~isfield(w.Template.nodes.params,'modulePath'));
assert(isempty(fieldnames(w.Template.nodes.origin)) && isequal(w.Template.nodes.params.channels,{'Phase'}));
disp('Module editing test passed: layout, graph menus, catalogue, cancellations, links, run overrides and history.');

    function menu = blockMenu(id)
        menus = findall(figure,'Tag','pipeline-module-menu');
        menu = menus(strcmp({menus.UserData},id));
        assert(isscalar(menu));
    end

    function choose(pkg)
        picker = findall(groot,'Tag','pipeline-module-picker');
        list = findall(picker,'Tag','pipeline-module-choices');
        index = find(endsWith(string(list.Items),[pkg ']']),1);
        assert(~isempty(index),['Catalogue module not found: ' pkg]);
        list.Value = index;
        confirm = findall(picker,'Tag','pipeline-module-confirm');
        confirm.ButtonPushedFcn(confirm,[]);
        message = '';
        if isgraphics(picker)
            labels = findall(picker,'Type','uilabel');
            if ~isempty(labels), message = labels(1).Text; end
        end
        assert(~isgraphics(picker),'%s',message);
    end
end

function invoke(item)
assert(isscalar(item),'The graph context menu action is missing.');
item.MenuSelectedFcn(item,[]);
end

function e = edge(from,to)
e = struct('from',from,'to',to,'fromPort','roiList','toPort','roiList','condition','');
end
