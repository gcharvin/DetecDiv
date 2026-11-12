function assistantTest()
% Verify the provider boundary and the docked workflow without running inference.
prompt = detecdivui.AssistantIntent.example();
resolve = @detecdivui.AssistantIntent.resolve;
mock = @detecdivui.AssistantIntent.mock;
assert(strcmp(resolve(prompt,mock),'show_and_prepare'));
assert(strcmp(resolve('Affiche le BF et les contours puis prépare et valide la segmentation de la ROI active.', ...
    mock),'show_and_prepare'));
assert(strcmp(resolve('Launch segmentation for all ROIs.',mock),'unsupported'));
reject(@()resolve(repmat('x',1,1500),mock),'detecdivui:AssistantInputLimit');
reject(@()resolve(prompt,@(~)struct('complete',false,'json','')),'detecdivui:AssistantIncomplete');
reject(@()resolve(prompt,@(~)reply('{"action":"show_and_prepare","roi":2}')),'detecdivui:AssistantDecision');
reject(@()resolve(prompt,@(~)reply(repmat('x',1,129))),'detecdivui:AssistantOutputLimit');

folder = tempname; mkdir(folder); cleanupFiles = onCleanup(@()rmdir(folder,'s'));
p = shallow(); p.io.path = folder; p.io.file = 'Assistant project'; p.fov.id = 'Position';
bf = uint16(reshape(1:1200,30,40)); gfp = bf*2;
mask = zeros(30,40,'uint16'); mask(8:18,10:20) = 1;
for k = 1:2
    r = roi(sprintf('R%d',k),[1 1 40 30]); r.path = folder;
    r.image = cat(4,cat(3,bf,gfp,mask),cat(3,bf,gfp,mask)); r.channelid = 1:3;
    r.display.channel = {'BF','GFP','Cells'}; r.display.indexed = [false false true];
    r.display.rgb = ones(3); r.display.selectedchannel = [false true true];
    p.fov.roi(k) = r;
end
budget = struct('inputTokens',900,'outputTokens',100);
v = detecdiv_ui(p,'Visible','off','DiscoverWorkspace',false,'LayoutFile','','AutoSaveLayout',false, ...
    'RecentProjectsFile','','RecentPipelinesFile','','RecentClassifiersFile','', ...
    'AssistantProvider',@provider,'AssistantBudget',budget);
cleanupViewer = onCleanup(@()closeViewer(v));
v.Host.findCommand('Assistant').invoke();
assert(v.Host.isWidgetVisible('Assistant') && v.Host.isDocked('Assistant'));
reject(@()v.runAssistantAction('prepare_segmentation'),'detecdivui:AssistantTarget');
tree = findall(v.widgetFigure('Projects'),'Tag','projects-tree');
selectROI(1); prior = v.assistantTarget(); selectROI(2);
reject(@()v.runAssistantAction('show_and_prepare',prior),'detecdivui:AssistantTargetChanged');
r = p.fov.roi(2); pixels = r.image; metadata = r.display;
original = pipeline(); original.strid = 'Original'; v.Pipeline.addTemplate(original);
panel = v.widgetFigure('Assistant');
input = findall(panel,'Tag','assistant-prompt'); input.Value = prompt;
send = findall(panel,'Tag','assistant-send'); send.ButtonPushedFcn(send,[]);
result = v.Assistant.LastResult;
transcript = findall(panel,'Tag','assistant-transcript');
assert(~isempty(result) && result.prepared && result.validated,strjoin(transcript.Value,newline));
assert(strcmp(v.activeLayer(),'BF') && isequal([v.DisplayModel.Layers.visible],[true false true]));
assert(strcmp(v.DisplayModel.labelStyle(3).mode,'Contours'));
assert(v.Pipeline.Template~=original && isempty(original.nodes));
draft = v.Pipeline.draftRun();
assert(isequal(draft.ctx.sel.fovs,1) && isequal(draft.ctx.sel.rois,2));
assert(isequal(draft.ctx.run.selectedNodes,{'segment'}));
assert(isequal(draft.ctx.pipelineSpec.nodes.params.channels,{'BF'}));
assert(~draft.ctx.pipelineSpec.nodes.params.trackInstances);
assert(strcmp(draft.ctx.io.existingPolicy,'skip') && result.report.dryRun);
assert(isempty(p.processing.pipelineRun) && isempty(dir(fullfile(folder,'*.*h5'))));
assert(isequal(r.image,pixels) && isequaln(r.display,metadata));
v.Host.findCommand('Assistant').invoke();
assert(~v.Host.isWidgetVisible('Assistant'));
v.Host.findCommand('Assistant').invoke();
assert(v.Host.isWidgetVisible('Assistant') && isequaln(v.Assistant.LastResult,result));
v.Host.findCommand('Prepare Active ROI Segmentation').invoke();
menuDraft = v.Pipeline.draftRun();
assert(v.Pipeline.LastOK && isequal(menuDraft.ctx.sel.rois,2));
delete(v);
disp('Assistant test passed.');

    function selectROI(index)
        nodes = findall(tree,'Tag','roi-node');
        node = nodes(arrayfun(@(n)n.UserData.roi==index,nodes));
        tree.SelectedNodes = node;
        tree.SelectionChangedFcn(tree,struct('SelectedNodes',node));
    end
end

function response = provider(request)
assert(request.inputTokenBudget==900 && request.maxOutputTokens==100);
assert(isequal(sort(fieldnames(request)),{'inputTokenBudget';'instructions';'maxOutputTokens';'prompt';'schema'}));
response = detecdivui.AssistantIntent.mock(request);
end

function closeViewer(viewer)
if isvalid(viewer), delete(viewer); end
end

function response = reply(json)
response = struct('complete',true,'json',json);
end

function reject(action,identifier)
try
    action();
catch err
    assert(strcmp(err.identifier,identifier),err.message);
    return;
end
error('detecdivui:AssistantTest','Expected rejection %s.',identifier);
end
