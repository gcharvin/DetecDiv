function projectRunsTest(previewPath)
%PROJECTRUNSTEST Project-linked pipeline browsing and frozen run reuse.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); cleanFolder = onCleanup(@()rmdir(folder,'s'));
p = shallow(); p.io.path = folder; p.io.file = 'Run history'; mkdir(fullfile(folder,p.io.file));
p.fov.id = 'Position'; p.fov.srcpath = {'Z:\missing-raw'};
p.fov.roi = roi('Cells',[1 1 10 10]); p.fov.roi.display.channel = {'Phase'};
p.fov.roi.setExtractionStatus('extracted');
node = struct('id','measure','name','Measure Signals','type','processor','pkg','computeMetrics', ...
    'func','computeMetrics.process','enabled',true,'params',struct('pkg','computeMetrics','outputName','original'));
a = makeRun('measure_1','Measurements',node);
source = pipelineConstruct(folder,'Measurements',1);
source.nodes = node; source.nodes.name = 'Current template label';
pipelineSave(source,'Artifacts',false);
a.templatePath = source.path; a.pipelineRef.path = source.path;
pipelineRunSave(a);
workerRun = makeRun('measure_worker','Measurements',node);
workerRun.createdAt = '';
workerRun.updatedAt = '2026-11-07 10:00:00';
node.id = 'segment'; node.name = 'Segment Cells'; node.type = 'classifier'; node.pkg = 'cellposesam';
node.func = 'cellposesam.classify'; node.params = struct('pkg','cellposesam','outputType','segmentation');
b = makeRun('segment_1','Segmentation',node); p.processing.pipelineRun = [a b workerRun];
orphan = makeRun('unindexed_1','Segmentation',node); %#ok<NASGU>
p.runProfiles.dataloading.dataLoader = struct('path','Z:\missing-raw');
v = detecdiv_ui(p,'Visible','off','DiscoverWorkspace',false,'LayoutFile','','AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','');
cleanup = onCleanup(@()delete(v)); stop(timerfindall('Tag','DetecDivDockMenu'));
w = v.Pipeline; fig = v.widgetFigure('Pipeline');
library = findall(fig,'Tag','pipeline-library');
history = findall(fig,'Tag','pipeline-history');
historyPanel = findall(fig,'Tag','pipeline-history-panel');
picker = findall(fig,'Tag','pipeline-run-picker');
details = findall(fig,'Tag','pipeline-detail-tabs');
assert(isempty(w.Template) && numel(p.processing.pipelineRun)==4);
assert(isempty(dir(fullfile(folder,p.io.file,'pipelines'))),'Opening created a default template.');
assert(isempty(findall(v.widgetFigure('Projects'),'Tag','project-runs')));
assert(all(ismember({'Measurements','Segmentation'},library.Data(:,1))));
assert(isempty(history.Data) && strcmp(historyPanel.Visible,'off'));
assert(strcmp(picker.Value,'draft') && isempty(w.CompactGraph.Model.nodes));
assert(isempty(p.fov.roi.image));
select(library,'Segmentation');
assert(strcmp(picker.Value,'draft') && strcmp(w.CompactGraph.Model.nodes.id,'segment'));
assert(isequal({details.Children.Title},{'Module'}));
assert(numel(history.Data(:,1)) == 2 && strcmp(historyPanel.Visible,'on'));
select(history,'segment_1');
assert(strcmp(picker.Value,b.runId) && isempty(w.CompactGraph.OnToggle));
select(library,'Measurements');
assert(strcmp(picker.Value,'draft') && strcmp(w.Template.path,source.path));
assert(strcmp(w.CompactGraph.Model.nodes.name,'Current template label') && isempty(w.CompactGraph.OnToggle));
assert(isequal(history.Data(:,1),{'measure_worker';'measure_1'}));
assert(isequal(history.ColumnName(:),{'Run';'Outcome';'Date'}));
assert(isequal(history.Data(:,3),{workerRun.updatedAt;a.createdAt}));
select(history,'measure_1');
assert(strcmp(picker.Value,a.runId) && strcmp(w.CompactGraph.Model.nodes.name,'Measure Signals'));
w.widgetEvent('follow');
assert(isequal(history.Selection,2));
header = findall(fig,'Tag','pipeline-view-name');
assert(contains(header.Text,a.runId) && contains(header.Text,'Measurements'));
runTab = findall(fig,'Type','uitab','Title','Run');
assert(isscalar(runTab) && isequal(runTab.Parent.SelectedTab,runTab));
assert(isequal(w.SettingsFigure,fig));
w.openSettings('Checks');
assert(isequal({details.Children.Title},{'Run'}) && isequal(details.SelectedTab,runTab));
w.openSettings('Runs'); assert(isequal(runTab.Parent.SelectedTab,runTab));
assert(strcmp(w.Template.path,source.path));
% Reclick the highlighted pipeline with no CellSelectionCallback event.
sameRow = library.Selection;
cellInfo = matlab.ui.eventdata.TableInteraction(struct('Source',library,'LocationOffset',[0 0], ...
    'DisplayRow',sameRow,'DisplayColumn',1,'Row',sameRow,'Column',1,'RowHeader',false,'ColumnHeader',false));
click = matlab.ui.eventdata.ClickedData(cellInfo);
detecdivui.Callback.call(library.ClickedFcn,library,click);
assert(strcmp(picker.Value,'draft') && isempty(history.Selection) && isequal(library.Selection,sameRow));
assert(strcmp(w.CompactGraph.Model.nodes.name,'Current template label') && all(w.CompactGraph.Model.included));
assert(isequal({details.Children.Title},{'Module'}));
select(history,'measure_1');
back = findall(fig,'Tag','pipeline-view-draft');
assert(strcmp(back.Visible,'on'));
back.ButtonPushedFcn(back,[]);
assert(strcmp(picker.Value,'draft') && isempty(history.Selection) && strcmp(back.Visible,'off'));
assert(isequal({details.Children.Title},{'Module'}));
select(history,'measure_1');
a.ctx.run.gpuPolicy = 'force_cpu'; original = a.ctx;
template = w.useRunPipeline(); assert(~isempty(template) && isempty(template.path));
assert(strcmp(template.nodes.params.outputName,'effective') && isequaln(a.ctx,original));
assert(strcmp(w.Setup.values().outputPolicy,'upsert'));
assert(strcmp(w.Setup.values().gpuPolicy,'cpu'));
context = w.context(); assert(~isfield(context.run,'runId') && ~isfield(context.io,'eventLogPath'));
w.refreshProjectRuns();
assert(isequal(p.processing.pipelineRun(1),a) && isequaln(a.ctx,original));
select(library,'Measurements');
a.status = 'running'; w.widgetEvent('follow');
assert(strcmp(history.Data{2,2},'running'),'Draft browsing stopped linked run status updates.');
a.status = 'done'; w.widgetEvent('follow');
other = shallow(); other.io.file = 'Different project'; v.addProject(other);
assert(isempty(history.Data) && strcmp(historyPanel.Visible,'off') && strcmp(picker.Value,'draft'));
assert(~w.selectProjectRun(a.runId,p) && strcmp(picker.Value,'draft'));
v.addProject(p);
select(library,'Measurements'); select(history,'measure_1');
assert(strcmp(picker.Value,a.runId) && isequaln(a.ctx,original));
assert(detecdivui.ProjectRuns.coversSelection(a,struct('Project',p,'Position',1,'Zone',1)));
a.ctx.sel = struct('fovs',1,'rois',2);
assert(~detecdivui.ProjectRuns.coversSelection(a,struct('Project',p,'Position',1,'Zone',1)));
a.ctx = original;
if ~isempty(previewPath)
    v.showProjectRuns(); v.Host.show(); drawnow; pause(.4); v.Host.capture(previewPath);
end
disp('Project runs test passed: project and FOV/ROI links, filtered history, snapshots, frozen forks and switching projects.');
    function select(table,name)
        row = find(strcmp(table.Data(:,1),name),1);
        assert(~isempty(row),['Missing table row: ' name]);
        table.Selection = row;
        detecdivui.Callback.call(table.CellSelectionCallback,table,struct('Indices',row));
    end

    function run = makeRun(id,templateId,node)
        run = pipelineRun(); run.runId = id; run.templateId = templateId;
        run.templatePath = 'Z:\deleted-worker-template'; run.pipelineRef.id = templateId;
        run.path = fullfile(folder,p.io.file,'pipeline',id); run.status = 'done';
        run.createdAt = '05-Nov-2026 10:14:00';
        run.ctx.pipelineSpec = struct('name',templateId,'nodes',node,'edges',struct([]),'branches',struct([]));
        run.ctx.run = struct('runId',id,'eventLogPath','Z:\old-events','selectedNodes',{{node.id}}, ...
            'nodeParams',struct('id',node.id,'params',struct('outputName','effective')));
        run.ctx.io = struct('eventLogPath','Z:\old-events','existingPolicy','upsert');
        pipelineRunSave(run);
    end
end
