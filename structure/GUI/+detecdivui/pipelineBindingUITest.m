function pipelineBindingUITest()
%PIPELINEBINDINGUITEST Native bindings/static handoff, symbolic graph and drafts.
project = shallow(); project.io.file = 'Bindings project';
source = node('load',struct('channelFilter','Phase')); source.type = 'dataLoader';
target = node('pattern',roiPattern.setparam()); target.type = 'roiPattern'; target.pkg = 'roiPattern';
target.params.channel = '@resource:source:load';
template = pipeline(); template.strid = 'Symbolic analysis'; template.nodes = [source target];
original = template.nodes;
v = detecdiv_ui(project,'Visible','off','DiscoverWorkspace',false,'LayoutFile','', ...
    'AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','');
cleanup = onCleanup(@()delete(v)); w = v.Pipeline; w.addTemplate(template);
block = findall(w.Graph.Axes,'Tag','pipeline-graph-node','UserData',2);
block.ButtonDownFcn(block,[]);
bindings = findall(w.SettingsFigure,'Tag','pipeline-bindings');
assert(isscalar(bindings.Data(:,1)) && strcmp(bindings.Data{1,3},target.params.channel));
assert(isscalar(w.CompactGraph.Model.routes) && w.CompactGraph.Model.routes.resource);
assert(isempty(template.edges),'Rendering symbolic links changed the stored execution graph.');
bindings.CellSelectionCallback(bindings,struct('Indices',[1 1]));
choice = findall(w.SettingsFigure,'Tag','pipeline-binding-value');
scope = findall(w.SettingsFigure,'Tag','pipeline-binding-scope');
apply = findall(w.SettingsFigure,'Tag','pipeline-binding-apply');
scope.Value = 'This Run'; choice.Value = '@load.channels'; apply.ButtonPushedFcn(apply,[]);
assert(strcmp(w.Draft.Overrides.params.channel,'@load.channels') && isequaln(template.nodes,original));
assert(strcmp(bindings.Data{1,4},'This Run *'));
bindings.CellSelectionCallback(bindings,struct('Indices',[1 1]));
scope.Value = 'Pipeline'; choice.Value = '@resource:source:load'; apply.ButtonPushedFcn(apply,[]);
assert(isempty(w.Draft.Overrides) && w.Template ~= template && isequaln(template.nodes,original));
static = findall(w.SettingsFigure,'Tag','pipeline-static-table');
row = find(strcmp(static.UserData,'threshold'),1);
assert(isscalar(row) && strcmp(ancestor(static,'uitab').Title,'Static Parameters'));
editStatic(row,'.6');
assert(w.Template.nodes(2).params.threshold == .6 && template.nodes(2).params.threshold == target.params.threshold);
editStatic(row,'invalid');
assert(w.Template.nodes(2).params.threshold == .6 && str2double(static.Data{row,2}) == .6);
stale = static.CellEditCallback;
event = struct('Indices',[row 2],'PreviousData',static.Data{row,2},'NewData','.7');
other = w.newTemplate('Different definition');
stale(static,event);
assert(w.Template == other && isempty(other.nodes) && isempty(static.Data));
assert(isempty(project.processing.pipelineRun) && isequaln(template.nodes,original));
% A channel set is not an editable scalar text value. Applying its display
% label must never replace the original cell-valued binding.
multi = pipeline(); multi.strid = 'Channel set'; multi.nodes = original;
multi.nodes(2).params.channel = {'Phase','Mask'}; w.addTemplate(multi);
block = findall(w.Graph.Axes,'Tag','pipeline-graph-node','UserData',2); block.ButtonDownFcn(block,[]);
bindings.CellSelectionCallback(bindings,struct('Indices',[1 1]));
assert(strcmp(apply.Enable,'off') && strcmp(choice.Enable,'off'));
apply.ButtonPushedFcn(apply,[]);
assert(w.Template == multi && isequal(multi.nodes(2).params.channel,{'Phase','Mask'}));
row = find(strcmp(static.UserData,'threshold'),1);
stale = static.CellEditCallback;
event = struct('Indices',[row 2],'PreviousData',static.Data{row,2},'NewData','.8');
run = pipelineRun(); run.runId = 'saved'; run.templateId = 'Saved pipeline'; run.status = 'done';
run.ctx.pipelineSpec = struct('nodes',original,'edges',struct([]),'branches',struct([])); before = run.ctx;
project.processing.pipelineRun = run; w.selectProjectRun(run.runId,project);
stale(static,event);
assert(strcmp(apply.Enable,'off') && isempty(static.Data) && isequaln(run.ctx,before));
enum = pipeline(); enum.strid = 'Channel choices'; enum.nodes = original;
enum.nodes(2).params.channel = {'Phase','Mask','Phase'}; w.addTemplate(enum); w.selectDraft();
block = findall(w.Graph.Axes,'Tag','pipeline-graph-node','UserData',2); block.ButtonDownFcn(block,[]);
bindings.CellSelectionCallback(bindings,struct('Indices',[1 1]));
assert(strcmp(apply.Enable,'on') && any(strcmp(choice.Items,'Mask')));
scope.Value = 'This Run'; choice.Value = '@load.channels'; apply.ButtonPushedFcn(apply,[]);
assert(strcmp(w.Draft.Overrides.params.channel{end},'@load.channels') && ...
    isequal(enum.nodes(2).params.channel,{'Phase','Mask','Phase'}));
% The ROI extraction binding is visible, with the legacy selector kept internal.
extraction = pipeline(); extraction.strid = 'ROI extraction';
extraction.nodes = node('extract',roiExtract.setparam());
extraction.nodes.type = 'roiExtract'; extraction.nodes.pkg = 'roiExtract';
w.addTemplate(extraction); w.selectDraft();
assert(ismember('extractChannels',{bindings.UserData.param}));
assert(~ismember('channels',static.UserData) && ~ismember('channels',{bindings.UserData.param}));
drift = find(strcmp(static.UserData,'correctDrift'),1);
assert(isscalar(drift) && strcmp(static.Data{drift,2},'true'));
editStatic(drift,'false');
assert(extraction.nodes.params.correctDrift && ~w.Template.nodes.params.correctDrift);
disp('Pipeline binding UI test passed: symbolic values and graph, typed static edits, run overrides, protected source definitions and stale edit rejection.');

    function editStatic(row,text)
        previous = static.Data{row,2};
        static.Data{row,2} = text;
        static.CellEditCallback(static,struct('Indices',[row 2], ...
            'PreviousData',previous,'NewData',text));
    end
end

function n = node(id,params)
n = struct('id',id,'name',id,'type','probe','pkg','','func','', ...
    'enabled',true,'params',params,'contract',struct());
n.contract.resources = struct('in',struct([]),'out',struct([]));
n.contract.parameters = struct('static',{{}},'run',{{}});
end
