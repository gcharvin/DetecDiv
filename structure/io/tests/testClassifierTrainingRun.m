function tests = testClassifierTrainingRun
tests = functiontests(localfunctions);
end

function testSnapshotPreservesNumericTrainingBinding(testCase)
folder = tempname;
mkdir(folder);
cleanup = onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
c = classi(folder,'numeric_training',1,'InitTraining',false);
lstm_timeseries.ensureClassMetadata(c);
c.roi = roi('cell',[]);
c.trainingset = 1;
c.trainingParam.featureCount = 1;
c.trainingParam.feature1 = 'measurements / intensity';
c.trainingParam.executionEnvironment = 'cpu';
[~,snapshot] = classifierPrepareTrainingRun(c,1,'local','numeric_training_test');
[pipe,message] = pipelineLoad(snapshot);
assert(~isempty(pipe),message);
verifyEqual(testCase,pipe.nodes.params.feature1,'measurements / intensity');
verifyEqual(testCase,pipe.nodes.params.executionEnvironment,'cpu');
end

function testHubWorkerKeepsJobIdThroughCompletion(testCase)
folder = tempname;
mkdir(folder);
cleanup = onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
c = classi(folder,'numeric_history',1,'InitTraining',false);
lstm_timeseries.ensureClassMetadata(c);
c.roi = roi('cell',[]);
c.roi.path = c.path;
c.trainingset = 1;
c.trainingParam.featureCount = 1;
c.trainingParam.feature1 = 'measurements / intensity';

for state = {'done','cancelled','failed'}
    expected = state{1};
    [run,snapshot] = classifierPrepareTrainingRun(c,1,'hub',['history_' expected]);
    if ~strcmp(expected,'failed'), run.ctx.dataSeriesNames = {'measurements'}; end
    cancelFile = fullfile(run.path,'cancel.request');
    if strcmp(expected,'cancelled')
        fid = fopen(cancelFile,'w');
        assert(fid >= 0);
        fclose(fid);
    end
    jobId = char(java.util.UUID.randomUUID());
    request = pipelineRunJobPayload(run,[],snapshot,'RequestedMode','server', ...
        'ConsolePath',fullfile(run.path,'worker_console.log'),'CancelTokenFile',cancelFile, ...
        'ResultPath',fullfile(run.path,'result.json'));
    request.job_id = jobId;
    request.execution.dry_run = strcmp(expected,'done');
    result = detecdiv_run_pipeline_job_guarded(request);
    assert(strcmp(result.status,expected),'Expected %s, got %s. %s',expected,result.status,result.error);
    [saved,message] = pipelineRunLoad(result.run_json_path);
    assert(~isempty(saved),message);
    verifyEqual(testCase,saved.ctx.hub.job_id,jobId);
    verifyEqual(testCase,saved.ctx.hub.status,expected);
    verifyEqual(testCase,saved.ctx.hub.scope,'classifier');
    verifyTrue(testCase,isfile(fullfile(run.path,'worker_console.log')));
end
end

function testFormatInProcessAndPreserveTrainingRequest(testCase)
assumeTrue(testCase,logical(license('test','Distrib_Computing_Toolbox')));
folder = tempname;
mkdir(folder);
cleanup = onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
c = classi(folder,'training_launcher',1,'InitTraining',false);
c.classifierPkg = 'cellposesam';
c.classifyFun = 'cellposesam.classify';
c.trainingFun = 'cellposesam.train';
c.category = {'Pixel'};
c.classes = {'cell'};
c.channelName = {'Phase'};
c.trainingParam = struct('min_train_masks',0,'min_train_pixels',0,'Seed',11);

spec = annotationManager.specForClassifier(c);
for index = 1:2
    r = roi(sprintf('cell_%d',index),[1 1 8 8]);
    r.path = c.path;
    mask = zeros(8,8,1,2,'uint16');
    mask(2:4,3:5,1,:) = index;
    r.addChannel(repmat(reshape(uint16(1:64),8,8),1,1,1,2),'Phase');
    r.addChannel(mask,[c.strid '_cell'],[1 1 1],[0 0 0]);
    annotationManager.markReviewed(r,spec,'Frames',2,'Components',{'instances'},'Save',false);
    verifyTrue(testCase,r.save([],false));
    c.roi(index) = r;
end
c.trainingset = 2;

[run,snapshot] = classifierPrepareTrainingRun(c,2,'local','training_test');
request = pipelineRunJobPayload(run,[],snapshot);
verifyEqual(testCase,request.project_ref.scope,'classifier');
verifyEqual(testCase,request.run_request.intent,'train');
verifyEqual(testCase,request.run_request.selection.rois,2);
verifyFalse(testCase,isfield(request.execution,'format_classifier_training'));
verifyFalse(testCase,isfile(fullfile(run.path,'run.json')));

[formatRun,formatSnapshot] = classifierPrepareTrainingRun(c,2,'local','format_test');
result = [];
events = {};
submission = detecdiv_local_submit_pipeline_run(formatRun,[],formatSnapshot, ...
    'FormatClassifierTraining',true,'PoolSize',0,'TemplateSnapshotPath',formatSnapshot, ...
    'EventCallback',@collectEvent,'CompletionCallback',@complete);
t = tic;
while isempty(result) && toc(t) < 90
    pause(.1);
    drawnow;
end
verifyNotEmpty(testCase,result,submission.resultPath);
assert(~isempty(result),'Formatting worker timed out.');
verifyEqual(testCase,result.status,'done',result.error);
verifyEqual(testCase,result.summary.outputCount,1);
verifyEqual(testCase,result.summary.objectCount,1);
verifyEqual(testCase,result.summary.outputUnit,'image-bank frames');
verifyNotEmpty(testCase,events);
verifyTrue(testCase,isfile(submission.consolePath));
verifyFalse(testCase,isfile(fullfile(formatRun.path,'run.json')));

bank = fullfile(c.path,[c.strid '_framebank.h5']);
verifyEqual(testCase,h5read(bank,'/roi_id'),int32(2));
verifyEqual(testCase,h5read(bank,'/frame_idx'),int32(2));

% A scope with no reviewed frames cannot become a training submission.
request.execution.format_classifier_training = true;
request.run_request.selection.frames = 1;
failed = detecdiv_run_pipeline_job_guarded(request);
verifyEqual(testCase,failed.status,'failed');
verifySubstring(testCase,failed.error,'No reviewed frames');
verifyEqual(testCase,h5read(bank,'/frame_idx'),int32(2));

    function collectEvent(event)
        events{end+1} = event;
    end
    function complete(value,~,~)
        result = value;
    end
end
