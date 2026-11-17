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
[command,argument] = resolve('Affiche la ROI 7 du FOV 2.',mock);
assert(strcmp(command,'show_roi') && strcmp(argument,'2 / 7'));
[command,argument] = resolve('Quels sont les noms de channels de la FOV 2 ?',mock);
assert(strcmp(command,'list_channels') && strcmp(argument,'2'));
reject(@()resolve(repmat('x',1,9000),mock),'detecdivui:AssistantInputLimit');
reject(@()resolve(prompt,@(~)struct('complete',false,'json','')),'detecdivui:AssistantIncomplete');
reject(@()resolve(prompt,@(~)reply('{"action":"show_and_prepare","roi":2}')),'detecdivui:AssistantDecision');
reject(@()resolve(prompt,@(~)reply(repmat('x',1,257))),'detecdivui:AssistantOutputLimit');
testOpenAIResponse(resolve,prompt);
testOpenAITools();
testHubQwen();
testCohere();
testChatGPT();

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
raw = fullfile(folder,'raw.tif');
imwrite(bf,raw); imwrite(gfp,raw,'WriteMode','append');
p.fov(2) = fov();
p.fov(2).id = 'Position East';
p.fov(2).channel = {'Phase','Fluo raw'};
p.fov(2).isMultiTiff = true;
p.fov(2).frames = [1 1]; p.fov(2).interval = [1 1];
p.fov(2).tiffSource = {raw,raw}; p.fov(2).pageMap = {1,2};
other = roi('Target ROI',[1 1 40 30]); other.path = folder;
other.image = cat(3,bf,gfp); other.channelid = 1:2;
other.display.channel = {'BF','Fluo ROI'};
p.fov(2).roi = other;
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
r = p.fov(1).roi(2); pixels = r.image; metadata = r.display;
original = pipeline(); original.strid = 'Original'; v.Pipeline.addTemplate(original);
panel = v.widgetFigure('Assistant');
stop(timerfindall('Tag','DetecDivDockMenu'));
v.Host.show(); v.Host.focusWidget('Assistant');
windows = matlab.internal.webwindowmanager.instance.windowList;
window = windows(arrayfun(@(w)contains(w.URL,v.Host.App.Tag),windows));
assert(isscalar(window));
sendChat(window,prompt,true);
waitForReply(v,prompt);
result = v.Assistant.LastResult;
transcript = findall(panel,'Tag','assistant-transcript');
assert(~isempty(result) && result.prepared && result.validated,jsonencode(transcript.Data));
assert(isequal(cellfun(@(item)item.role,transcript.Data.messages,'UniformOutput',false),{'user','assistant'}));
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
channelPrompt = 'affiche uniquement le channel 2';
sendChat(window,channelPrompt,false);
waitForReply(v,channelPrompt);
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
prior = v.assistantTarget();
positions = v.runAssistantAction('list_fovs');
assert(contains(positions.message,'FOV 2 · Position East'));
regions = v.runAssistantAction('list_rois',prior,'position east');
assert(contains(regions.message,'ROI 1 · Target ROI'));
rawChannels = v.runAssistantAction('list_channels',prior,'2');
assert(contains(rawChannels.message,'2. Fluo raw') && v.Session.Zone==2 && v.Session.Position==1);
[opened,rawTarget] = v.runAssistantAction('show_fov',prior,'Position East');
assert(startsWith(opened.message,'Showing ') && v.Session.Position==2 && v.Session.Zone==0,opened.message);
v.runAssistantAction('show_channel',rawTarget,'Fluo raw');
assert(strcmp(v.activeLayer(),'Fluo raw'));
reject(@()v.runAssistantAction('prepare_segmentation',rawTarget),'detecdivui:AssistantTarget');
reject(@()v.runAssistantAction('show_channel',prior,'BF'),'detecdivui:AssistantTargetChanged');
p.fov(2).tiffSource = {fullfile(folder,'offline.tif')};
selectROI(2);
[opened,roiTarget] = v.runAssistantAction('show_roi',v.assistantTarget(),'Position East / Target ROI');
assert(startsWith(opened.message,'Showing ') && v.Session.Position==2 && v.Session.Zone==1,opened.message);
v.runAssistantAction('show_channel',roiTarget,'fluo roi');
assert(strcmp(v.activeLayer(),'Fluo ROI') && isequal([v.DisplayModel.Layers.visible],[false true]));
selectROI(2);
roiPrompt = 'Affiche la ROI Target ROI du FOV 2.';
sendChat(window,roiPrompt,true);
waitForReply(v,roiPrompt);
assert(v.Session.Position==2 && v.Session.Zone==1 && contains(v.Assistant.LastResult.message,'Target ROI'));
testAssistantRun(v,p,folder);
settingsButton = findall(panel,'Tag','assistant-settings');
settingsButton.ButtonPushedFcn(settingsButton,[]);
settingsWindow = findall(groot,'Tag','assistant-settings-window');
assert(isscalar(settingsWindow));
modelField = findall(settingsWindow,'Tag','assistant-settings-model');
keyButton = findall(settingsWindow,'Tag','assistant-settings-key');
providerField = findall(settingsWindow,'Tag','assistant-settings-provider');
testButton = findall(settingsWindow,'Tag','assistant-settings-test');
statusField = findall(settingsWindow,'Tag','assistant-settings-status');
assert(strcmp(modelField.Visible,'off') && strcmp(keyButton.Visible,'off'));
testButton.ButtonPushedFcn(testButton,[]);
assert(contains(statusField.Text,'Test passed'),statusField.Text);
providerField.Value = 'OpenAI';
providerField.ValueChangedFcn(providerField,[]);
assert(strcmp(modelField.Value,'gpt-6.1-terra') && strcmp(keyButton.Visible,'on'));
oldKeyButtonText = keyButton.Text;
modelField.Value = 'test-persisted-model';
providerField.Value = 'Cohere';
providerField.ValueChangedFcn(providerField,[]);
assert(strcmp(modelField.Value,'command-r7b-12-2024') && strcmp(keyButton.Visible,'on'));
modelField.Value = 'test-cohere-model';
chatGPTAccount = detecdivui.AssistantChatGPT.account();
if ~chatGPTAccount.signedIn
    providerField.Value = 'ChatGPT';
    providerField.ValueChangedFcn(providerField,[]);
    picker = findall(settingsWindow,'Tag','assistant-settings-chatgpt-model');
    assert(strcmp(picker.Visible,'on') && strcmp(modelField.Visible,'off'));
    assert(strcmp(keyButton.Text,'Continue with ChatGPT') && strcmp(testButton.Enable,'on'));
end
providerField.Value = 'OpenAI';
providerField.ValueChangedFcn(providerField,[]);
assert(strcmp(modelField.Value,'test-persisted-model'));
assert(strcmp(keyButton.Text,oldKeyButtonText));
providerField.Value = 'Simulated';
providerField.ValueChangedFcn(providerField,[]);
assert(strcmp(modelField.Visible,'off') && strcmp(keyButton.Visible,'off'));
previous = getpref('DetecDivUI','AssistantSettings',[]);
hadPreference = ispref('DetecDivUI','AssistantSettings');
cleanupPreferences = onCleanup(@()restorePreference(hadPreference,previous));
inputBudget = findall(settingsWindow,'Tag','assistant-settings-input-budget');
inputBudget.Value = 6144;
applyButton = findall(settingsWindow,'Tag','assistant-settings-apply');
applyButton.ButtonPushedFcn(applyButton,[]);
assert(~isgraphics(settingsWindow));
saved = getpref('DetecDivUI','AssistantSettings');
assert(isequal(saved,struct('provider','Simulated', ...
    'models',struct('OpenAI','test-persisted-model','Cohere','test-cohere-model','ChatGPT',''), ...
    'budget',struct('inputTokens',6144,'outputTokens',100))));
saved.provider = 'OpenAI';
saved.model = saved.models.OpenAI;
saved = rmfield(saved,'models');
setpref('DetecDivUI','AssistantSettings',saved);
newPanel = uifigure('Visible','off');
cleanupPanel = onCleanup(@()delete(newPanel));
restored = detecdivui.AssistantWidget(newPanel,v,mock,detecdivui.AssistantIntent.defaultBudget());
cleanupRestored = onCleanup(@()delete(restored));
providerLabel = findall(newPanel,'Tag','assistant-provider-label');
assert(strcmp(providerLabel.Text,'OpenAI · test-persisted-model'));
settingsButton = findall(newPanel,'Tag','assistant-settings');
settingsButton.ButtonPushedFcn(settingsButton,[]);
settingsWindow = findall(groot,'Tag','assistant-settings-window');
inputBudget = findall(settingsWindow,'Tag','assistant-settings-input-budget');
assert(inputBudget.Value==6144);
delete(v);
disp('Assistant test passed.');

    function selectROI(index)
        v.selectAgentLocation([1 1 index]);
    end
end

function testAssistantRun(viewer,project,folder)
target = viewer.assistantTarget();
catalog = viewer.runAssistantAction('list_pipelines',target);
assert(contains(catalog.message,'CellposeSAM'));
invalid = '{"pipeline":"cellposesam","channel":"BF","targets":[{"fov":"1","rois":"30"}]}';
reject(@()viewer.runAssistantAction('prepare_run',target,invalid),'detecdivui:AssistantRun');
fullFov = '{"pipeline":"cellposesam","targets":[{"fov":"2","rois":"all"}]}';
result = viewer.runAssistantAction('prepare_run',target,fullFov);
assert(result.prepared && result.validated,result.message);
draft = viewer.Pipeline.draftRun();
assert(isequal(draft.ctx.sel.fovs,2) && isempty(draft.ctx.sel.rois));
assert(isequal(draft.ctx.pipelineSpec.nodes.params.channels,{'BF'}));
request = ['{"pipeline":"cellposesam","channel":"BF","device":"cpu",' ...
    '"targets":[{"fov":"Position","rois":"R2"},{"fov":"2","rois":"1"}]}'];
result = viewer.runAssistantAction('prepare_run',target,request);
assert(result.prepared && result.validated,result.message);
widget = viewer.Pipeline;
tabs = findall(widget.SettingsFigure,'Tag','pipeline-detail-tabs');
assert(strcmp(tabs.SelectedTab.Title,'Run'));
fields = widget.Setup.Controls;
assert(strcmp(fields.fovs.Value,'1,2') && strcmp(fields.rois.Value,'1 / 2; 2 / 1'));
draft = widget.draftRun();
assert(isequal(draft.ctx.sel.roiTargets,[1 2; 2 1]) && draft.ctx.run.assistantPrepared);
rois = pipelineResolveRoiTargets(project,draft.ctx.sel.roiTargets);
assert(isequal({rois.id},{'R2','Target ROI'}));
widget.launchRun(@decline);
assert(isempty(project.processing.pipelineRun));
widget.launchRun(@changeAfterReview);
assert(isempty(project.processing.pipelineRun));
fields.executionTarget.Value = 'hub';
reject(@()widget.context(),'detecdivui:ROISelection');
fields.executionTarget.Value = 'local';

fixture = fullfile(folder,'assistant-launch-fixture'); mkdir(fixture);
file = fopen(fullfile(fixture,'detecdiv_local_submit_pipeline_run.m'),'w');
assert(file>0);
fprintf(file,['function detecdiv_local_submit_pipeline_run(run,project,snapshot,varargin)\n' ...
    'setappdata(0,''DetectiveAssistantLaunchTest'',pipelineRunJobPayload(run,project,snapshot));\nend\n']);
fclose(file);
addpath(fixture,'-begin');
clear detecdiv_local_submit_pipeline_run
cleanup = onCleanup(@()removeLaunchFixture(fixture));
mkdir(fullfile(folder,project.io.file));
widget.launchRun(@(~)true);
assert(isappdata(0,'DetectiveAssistantLaunchTest'),'Confirmed run did not reach the local launcher.');
payload = getappdata(0,'DetectiveAssistantLaunchTest');
assert(isequal(payload.run_request.selection.roi_targets,[1 2; 2 1]));
saved = project.processing.pipelineRun;
assert(isscalar(saved) && strcmp(saved.status,'queued'));
[loaded,message] = pipelineRunLoad(saved.path);
assert(~isempty(loaded),message);
settings = detecdivui.RunSetup.fromRun(loaded);
assert(strcmp(settings.rois,'1 / 2; 2 / 1') && settings.assistantPrepared);

    function accepted = decline(message)
        assert(contains(message,'FOVs: [1 2]') && contains(message,'ROIs: 1 / 2; 2 / 1'));
        accepted = false;
    end
    function accepted = changeAfterReview(~)
        fields.description.Value = 'Changed during confirmation';
        accepted = true;
    end
end

function removeLaunchFixture(fixture)
rmpath(fixture);
clear detecdiv_local_submit_pipeline_run
if isappdata(0,'DetectiveAssistantLaunchTest'), rmappdata(0,'DetectiveAssistantLaunchTest'); end
end

function sendChat(window,prompt,withEnter)
source = ['const field=doc.getElementById("prompt"); if(!doc.querySelector("form[data-ready]"))return null;' ...
    'field.focus();field.value=' jsonencode(prompt) ';'];
if withEnter
    source = [source 'field.dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",bubbles:true}));'];
else
    source = [source 'doc.querySelector("form button").click();'];
end
script = ['(()=>{const frame=Array.from(document.querySelectorAll("iframe")).find(f=>f.src.includes("/assistantChat.html"));' ...
    'if(!frame||!frame.contentDocument)return null;const doc=frame.contentDocument;' source ...
    'const user=[...doc.querySelectorAll(".user")].at(-1);' ...
    'return !!user&&user.textContent===' jsonencode(prompt) ...
    '&&frame.contentWindow.getComputedStyle(user).alignSelf==="flex-end"&&!!doc.querySelector(".pending");})()'];
started = tic;
while true
    result = jsondecode(window.executeJS(script,5));
    if ~isempty(result)
        assert(result,'The composer did not immediately show the submitted message on the right.');
        return;
    end
    assert(toc(started)<15,'The chat document did not load.');
    pause(.2); drawnow;
end
end

function waitForReply(viewer,prompt)
started = tic;
transcript = findall(viewer.widgetFigure('Assistant'),'Tag','assistant-transcript');
while true
    drawnow;
    data = transcript.Data;
    if isfield(data,'busy') && ~data.busy && numel(data.messages)>=2 && ...
            strcmp(data.messages{end}.role,'assistant') && strcmp(data.messages{end-1}.text,prompt)
        return;
    end
    assert(toc(started)<15,'The Assistant reply did not arrive.');
    pause(.1);
end
end

function restorePreference(hadPreference,previous)
if hadPreference
    setpref('DetecDivUI','AssistantSettings',previous);
else
    rmpref('DetecDivUI','AssistantSettings');
end
end

function testHubQwen()
hub = struct('timeout',20);
running = true;
status = detecdivui.AssistantHub.status(hub,@statusRequest);
assert(status.connected && status.ready && strcmp(status.model,'Qwen-test'));
status = detecdivui.AssistantHub.status(hub,@unauthorized);
assert(~status.connected && ~status.ready);
running = false;
status = detecdivui.AssistantHub.status(hub,@statusRequest);
assert(status.connected && ~status.ready);
round = 0;
[answer,draft] = detecdivui.AssistantHub.chat('List channels',hub, ...
    detecdivui.AssistantIntent.defaultBudget(),@dispatch,@chatRequest);
assert(strcmp(answer,'The view contains BF.') && isempty(draft) && round==2);
[answer,draft] = detecdivui.AssistantHub.chat('Reply with DETECTIVE_OK.',hub, ...
    detecdivui.AssistantIntent.defaultBudget(),[],@probeRequest);
assert(strcmp(answer,'DETECTIVE_OK') && isempty(draft));

    function reply = statusRequest(method,path,~,settings)
        assert(strcmp(method,'GET') && strcmp(path,'/assistant/status') && settings.timeout<=8);
        reply = struct('enabled',true,'configured',true,'running',running, ...
            'desired_state','running','control_pending',false,'model','Qwen-test','message','Qwen status');
    end
    function reply = unauthorized(varargin)
        error('detecdiv_hub_request:HTTP401','Unauthorized');
    end
    function reply = chatRequest(method,path,payload,settings)
        assert(strcmp(method,'POST') && strcmp(path,'/assistant/chat') && settings.timeout>=120);
        assert(strcmp(payload.mode,'chat') && contains(payload.message,'List channels'));
        round = round+1;
        if round==1
            answer = ['<think>Hidden reasoning.</think>' newline ...
                '{"detective_action":{"action":"list_channels","argument":null}}'];
        else
            assert(contains(payload.message,'1. BF'));
            answer = ['<think>Hidden reasoning.</think>' newline 'The view contains BF.'];
        end
        reply = struct('answer',answer,'model','Qwen-test');
    end
    function result = dispatch(action,argument)
        assert(strcmp(action,'list_channels') && isempty(argument));
        result = struct('message','1. BF','prepared',false);
    end
    function reply = probeRequest(method,path,payload,~)
        assert(strcmp(method,'POST') && strcmp(path,'/assistant/chat'));
        assert(contains(payload.message,'DETECTIVE_OK') && ~contains(payload.message,'detective_action'));
        reply = struct('answer','DETECTIVE_OK');
    end
end

function testChatGPT()
callback = detecdivui.ChatGPTCallback();
cleanup = onCleanup(@()delete(callback));
requestCallback('state=wrong&code=ignored');
requestCallback(['state=' callback.State '&code=test%2Bcode&client_id=oaiapp_test']);
parameters = callback.wait(@()true);
assert(strcmp(parameters.code,'test+code') && strcmp(parameters.client_id,'oaiapp_test'));
assert(~contains(callback.RedirectURI,'localhost') && numel(callback.Challenge)==43);
assert(strcmp(detecdivui.ChatGPTCallback.form(struct('text','two & three')),'text=two+%26+three'));
grant = struct('grant_type','authorization_code','code',parameters.code,'redirect_uri',callback.RedirectURI);
request = detecdivui.AssistantChatGPT.requestMessage('POST','',grant,'application/json');
request = request.complete(matlab.net.URI('https://auth.openai.com/api/accounts/oauth/token'));
assert(strcmp(char(request.Body.Payload),detecdivui.ChatGPTCallback.form(grant)));
type = request.getFields('Content-Type');
assert(startsWith(char(type.Value),'application/x-www-form-urlencoded'));
prompt = struct('input','essai BF');
request = detecdivui.AssistantChatGPT.requestMessage('POST','fixture',prompt,'text/event-stream');
request = request.complete(matlab.net.URI('https://api.openai.com/v1/responses'));
assert(isequal(jsondecode(native2unicode(request.Body.Payload,'UTF-8')),prompt));

generator = java.security.KeyPairGenerator.getInstance('RSA');
generator.initialize(2048);
keys = generator.generateKeyPair();
publicKey = keys.getPublic();
encoder = java.util.Base64.getUrlEncoder().withoutPadding();
key = struct('kid','test','kty','RSA','use','sig', ...
    'n',char(encoder.encodeToString(publicKey.getModulus().toByteArray())), ...
    'e',char(encoder.encodeToString(publicKey.getPublicExponent().toByteArray())));
header = struct('alg','RS256','kid','test');
claims = struct('iss','https://auth.openai.com','aud','oaiapp_test','nonce',callback.Nonce, ...
    'sub','test-user','exp',detecdivui.ChatGPTProfile.timestamp()+120);
signed = [encode(header) '.' encode(claims)];
signature = java.security.Signature.getInstance('SHA256withRSA');
signature.initSign(keys.getPrivate());
signature.update(int8(signed));
jwt = [signed '.' char(encoder.encodeToString(signature.sign()))];
jwks = struct('keys',key);
identity = detecdivui.AssistantChatGPT.validateIdentity(jwt,jwks,'oaiapp_test',callback.Nonce);
assert(strcmp(identity.sub,'test-user'));
reject(@()detecdivui.AssistantChatGPT.validateIdentity(jwt,jwks,'oaiapp_test','invalid'), ...
    'detecdivui:ChatGPTIdentity');
reject(@()detecdivui.AssistantChatGPT.validateIdentity(jwt,jwks,'oaiapp_other',callback.Nonce), ...
    'detecdivui:ChatGPTIdentity');
claims.sub = 'altered';
parts = split(string(jwt),'.');
forged = [char(parts(1)) '.' encode(claims) '.' char(parts(3))];
reject(@()detecdivui.AssistantChatGPT.validateIdentity(forged,jwks,'oaiapp_test',callback.Nonce), ...
    'detecdivui:ChatGPTIdentity');

budget = detecdivui.AssistantIntent.defaultBudget();
round = 0;
[answer,draft] = detecdivui.AssistantChatGPT.chat('List channels','test-model',budget,@dispatch,@send);
assert(strcmp(answer,'The view contains BF.') && isempty(draft) && round==2);
[answer,draft] = detecdivui.AssistantChatGPT.chat('Reply with DETECTIVE_OK.','test-model',budget,[],@send);
assert(strcmp(answer,'DETECTIVE_OK') && isempty(draft));
reject(@()detecdivui.AssistantChatGPT.streamResponse('data: [DONE]',''),'detecdivui:ChatGPTStream');
failure = sprintf('data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}\r\n\r\n');
reject(@()detecdivui.AssistantChatGPT.streamResponse(failure,'test-request'),'detecdivui:ChatGPTRequest');

    function encoded = encode(data)
        bytes = unicode2native(jsonencode(data),'UTF-8');
        encoded = char(encoder.encodeToString(typecast(bytes,'int8')));
    end
    function requestCallback(query)
        uri = java.net.URI(callback.RedirectURI);
        socket = java.net.Socket('127.0.0.1',uri.getPort());
        close = onCleanup(@()socket.close());
        request = sprintf('GET /auth/callback?%s HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n',query);
        socket.getOutputStream().write(int8(request),0,numel(request));
        socket.shutdownOutput();
    end
    function result = send(payload)
        round = round+1;
        assert(strcmp(payload.model,'test-model') && payload.stream && ~payload.store && ~isfield(payload,'max_output_tokens'));
        streamItems = '';
        switch round
            case 1
                namespace = payload.tools{1};
                assert(strcmp(namespace.type,'namespace') && strcmp(namespace.tools{1}.name,'detective'));
                item = struct('type','function_call','id','fc_test','name','detective','namespace','detective_ui', ...
                    'call_id','call_test','arguments','{"action":"list_channels","argument":null}');
                streamItems = doneEvent(item);
                output = [];
            case 2
                assert(strcmp(payload.input{end-1}.namespace,'detective_ui'));
                assert(strcmp(payload.input{end}.call_id,'call_test') && strcmp(payload.input{end}.output,'1. BF'));
                output = textReply('The view contains BF.');
                output.id = 'msg_test';
                streamItems = doneEvent(output);
            case 3
                assert(~isfield(payload,'tools') && numel(payload.input)==1);
                output = textReply('DETECTIVE_OK');
        end
        reply = struct('type','response.completed','response',struct('status','completed','output',output));
        sse = sprintf('event: response.created\r\ndata: {"type":"response.created"}\r\n\r\n%sdata: %s\r\n\r\n', ...
            streamItems,jsonencode(reply));
        result = detecdivui.AssistantChatGPT.streamResponse(sse,'test-request');
        assert(numel(result.output)==1);
    end
    function event = doneEvent(item)
        event = sprintf('data: %s\r\n\r\n', ...
            jsonencode(struct('type','response.output_item.done','output_index',0,'item',item)));
    end
    function result = dispatch(action,argument)
        assert(strcmp(action,'list_channels') && isempty(argument));
        result = struct('message','1. BF','prepared',false);
    end
    function output = textReply(message)
        output = struct('type','message','content',struct('type','output_text','text',message));
    end
end

function testCohere()
round = 0;
budget = detecdivui.AssistantIntent.defaultBudget();
[answer,draft] = detecdivui.AssistantCohere.chat('List channels','test-model','',budget,@dispatch,@send);
assert(strcmp(answer,'The view contains BF.') && isempty(draft) && round==2);
[answer,draft] = detecdivui.AssistantCohere.chat('Reply with DETECTIVE_OK.','test-model','',budget,[],@send);
assert(strcmp(answer,'DETECTIVE_OK') && isempty(draft) && round==3);

    function result = send(payload)
        round = round + 1;
        assert(strcmp(payload.model,'test-model') && payload.max_tokens==budget.outputTokens);
        assert(strcmp(payload.messages{1}.role,'system') && strcmp(payload.messages{2}.role,'user'));
        switch round
            case 1
                assert(strcmp(payload.tools{1}.function.name,'detective'));
                result = jsondecode(['{"finish_reason":"TOOL_CALL","message":{"content":null,"tool_calls":' ...
                    '[{"id":"call_1","type":"function","function":{"name":"detective",' ...
                    '"arguments":"{\"action\":\"list_channels\",\"argument\":\"\"}"}}]}}']);
            case 2
                assert(strcmp(payload.messages{3}.tool_calls{1}.id,'call_1'));
                tool = payload.messages{4};
                assert(strcmp(tool.role,'tool') && strcmp(tool.tool_call_id,'call_1'));
                assert(contains(tool.content{1}.document.data,'1. BF'));
                result = textReply('The view contains BF.');
            case 3
                assert(numel(payload.messages)==2 && ~isfield(payload,'tools'));
                result = textReply('DETECTIVE_OK');
        end
    end
    function result = dispatch(action,argument)
        assert(strcmp(action,'list_channels') && isempty(argument));
        result = struct('message','1. BF','prepared',false);
    end
    function result = textReply(message)
        result = struct('finish_reason','COMPLETE','message', ...
            struct('content',struct('type','text','text',message)));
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
