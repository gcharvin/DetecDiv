function assistantTest()
% Verify the provider boundary and the docked workflow without running inference.
prompt = detecdivui.AssistantIntent.example();
resolve = @detecdivui.AssistantIntent.resolve;
mock = @detecdivui.AssistantIntent.mock;
assert(strcmp(resolve(prompt,mock),'show_and_prepare'));
assert(strcmp(resolve('Affiche le BF et les contours puis prépare et valide la segmentation de la ROI active.', ...
    mock),'show_and_prepare'));
assert(strcmp(resolve('Launch segmentation for all ROIs.',mock),'unsupported'));
[command,argument] = resolve('affiche uniquement le channel 1',mock);
assert(strcmp(command,'show_channel') && strcmp(argument,'1'));
reject(@()resolve(repmat('x',1,9000),mock),'detecdivui:AssistantInputLimit');
reject(@()resolve(prompt,@(~)struct('complete',false,'json','')),'detecdivui:AssistantIncomplete');
reject(@()resolve(prompt,@(~)reply('{"action":"show_and_prepare","roi":2}')),'detecdivui:AssistantDecision');
reject(@()resolve(prompt,@(~)reply(repmat('x',1,257))),'detecdivui:AssistantOutputLimit');
testOpenAIResponse(resolve,prompt);
testOpenAITools();

folder = tempname; mkdir(folder); cleanupFiles = onCleanup(@()rmdir(folder,'s'));
p = shallow(); p.io.path = folder; p.io.file = 'Assistant project'; p.fov.id = 'Position';
bf = uint16(reshape(1:1200,30,40)); gfp = bf*2;
mask = zeros(30,40,'uint16'); mask(8:18,10:20) = 1;
for k = 1:2
    r = roi(sprintf('R%d',k),[1 1 40 30]); r.path = folder;
    r.image = cat(4,cat(3,bf,gfp,mask),cat(3,bf,gfp,mask)); r.channelid = 1:3;
    r.display.channel = {'BF','channel001_z001','Cells'}; r.display.indexed = [false false true];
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
input.Value = 'affiche uniquement le channel 2'; send.ButtonPushedFcn(send,[]);
assert(strcmp(v.activeLayer(),'channel001_z001'));
assert(isequal([v.DisplayModel.Layers.visible],[false true false]));
channels = v.runAssistantAction('list_channels');
assert(contains(channels.message,'2. channel001_z001'));
reject(@()v.runAssistantAction('show_channel',v.assistantTarget(),'9'),'detecdivui:AssistantChannel');
module = v.runAssistantAction('describe_process',[],'cellposesam');
assert(contains(module.message,'CellposeSAM') && contains(module.message,'Inputs:'));
[action,channel] = resolve('prepare segmentation of channel001_z001', ...
    @(~)reply('{"action":"prepare_segmentation","argument":"channel001_z001"}'));
explicitResult = v.runAssistantAction(action,v.assistantTarget(),channel);
assert(explicitResult.validated);
explicitDraft = v.Pipeline.draftRun();
assert(isequal(explicitDraft.ctx.pipelineSpec.nodes.params.channels,{'channel001_z001'}));
settingsButton = findall(panel,'Tag','assistant-settings');
settingsButton.ButtonPushedFcn(settingsButton,[]);
settingsWindow = findall(groot,'Tag','assistant-settings-window');
assert(isscalar(settingsWindow));
modelField = findall(settingsWindow,'Tag','assistant-settings-model');
assert(strcmp(modelField.Value,'gpt-6.1-terra'));
providerField = findall(settingsWindow,'Tag','assistant-settings-provider');
providerField.Value = 'OpenAI';
keyField = findall(settingsWindow,'Tag','assistant-settings-key');
keyField.Value = 'test-key';
applyButton = findall(settingsWindow,'Tag','assistant-settings-apply');
applyButton.ButtonPushedFcn(applyButton,[]);
assert(~isgraphics(settingsWindow));
providerLabel = findall(panel,'Tag','assistant-provider-label');
assert(startsWith(providerLabel.Text,'OpenAI'));
delete(v);
disp('Assistant test passed.');

    function selectROI(index)
        v.selectAgentLocation([1 1 index]);
    end
end

function testOpenAITools()
round = 0;
calls = {};
[answer,draft] = detecdivui.AssistantOpenAI.chat('List channels and prepare on channel 2', ...
    'gpt-6.1-terra','',detecdivui.AssistantIntent.defaultBudget(),@dispatch,@send);
assert(strcmp(answer,'The draft is ready.') && draft.prepared);
assert(isequal(calls,{'list_channels','';'prepare_segmentation','2'}));

    function result = send(payload)
        round = round+1;
        assert(~payload.store && iscell(payload.tools));
        if round==3
            assert(strcmp(payload.input{end}.output,'Draft ready.'));
            result = struct('status','completed','output', ...
                struct('type','message','content',struct('type','output_text','text','The draft is ready.')));
            return;
        end
        args = '{"action":"list_channels","argument":null}';
        if round==2
            assert(strcmp(payload.input{end}.output,'2. channel001_z001'));
            args = '{"action":"prepare_segmentation","argument":"2"}';
        end
        call = struct('type','function_call','name','detective','call_id',sprintf('call_%d',round),'arguments',args);
        result = struct('status','completed','output',{{struct('type','reasoning','summary',[]),call}});
    end
    function result = dispatch(action,argument)
        calls(end+1,:) = {action,argument};
        result = struct('message','2. channel001_z001','prepared',false);
        if strcmp(action,'prepare_segmentation')
            result = struct('message','Draft ready.','prepared',true);
        end
    end
end

function testOpenAIResponse(resolve,prompt)
% Exercise MATLAB's actual JSON decoding of a reasoning item followed by a message.
decision = '{"action":"show_and_prepare"}';
message = ['{"type":"message","role":"assistant","content":[{"type":"output_text","text":' ...
    jsonencode(decision) '}]}'];
mixed = jsondecode(['{"status":"completed","output":[{"type":"reasoning","summary":[]},' message ']}']);
assert(iscell(mixed.output));
parse = @detecdivui.AssistantOpenAI.parseResponse;
assert(strcmp(resolve(prompt,@(~)parse(mixed)),'show_and_prepare'));
plain = jsondecode(['{"status":"completed","output":[' message ']}']);
assert(isequal(parse(plain),parse(mixed)));
mixed.status = 'incomplete';
reject(@()resolve(prompt,@(~)parse(mixed)),'detecdivui:AssistantIncomplete');
refused = jsondecode(['{"status":"completed","output":[{"type":"message","content":[' ...
    '{"type":"output_text","text":' jsonencode(decision) '},{"type":"refusal","refusal":"Declined"}]}]}']);
reject(@()parse(refused),'detecdivui:AssistantRefusal');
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
