function testClassifierModuleRuns(root,hubCommit,hubTargetId)
% Exercise linked numeric training and test through real process workers.
if nargin < 1, root = tempname; end
if nargin < 2, hubCommit = ''; end
if nargin < 3, hubTargetId = ''; end
assert(~isfolder(root),'Choose a new test folder.');
mkdir(root);
if isempty(hubCommit), cleanup = onCleanup(@()rmdir(root,'s')); end %#ok<NASGU>
legacy = classi(root,'linked_source',1);
lstm_timeseries.ensureClassMetadata(legacy);
legacy.classes = {'budding','dead'};
legacy.trainingParam = lstm_timeseries.setparam();
legacy.trainingParam.featureCount = 1;
legacy.trainingParam.feature1 = 'input / trace';
legacy.trainingParam.hiddenUnits = 4;
legacy.trainingParam.maxEpochs = 1;
legacy.trainingParam.miniBatchSize = 2;
legacy.trainingParam.validationFraction = 0;
legacy.trainingParam.executionEnvironment = 'cpu';
legacy.dataset.split = struct('train',[1 2],'val',3,'test',4);
legacy.trainingset = [1 2];
for k = 1:4
    r = roi(sprintf('ROI%d',k),[]);
    r.path = legacy.path; r.parent = legacy;
    values = (1:8)' + k;
    input = dataseries(table((1:8)',values,'VariableNames',{'frame','trace'}));
    input.groupid = 'input';
    ids = [ones(4,1); 2*ones(4,1)];
    gt = dataseries(table(categorical(ids,1:2,legacy.classes),ids, ...
        'VariableNames',{'labels_training','id_training'}));
    gt.groupid = legacy.strid; gt.class = 'classification';
    r.data = [input gt]; legacy.roi(k) = r;
    r.save('data',false);
    session = legacy.annotationSession(k);
    session.markReviewed('Frames',1:8,'Save',true);
end
classiSave(legacy,'SaveROIs',false);
source = files(legacy.path);
linked = classiLoad(classifierModule.fork(legacy,root,'linked_model'));
dataset = fileread(linked.datasetFile);
mode = 'local'; if ~isempty(hubCommit), mode = 'hub'; end
[train,snapshot] = classifierPrepareTrainingRun(linked,[1 2],mode,'train_check');
format = pipelineRun('',train.runId,1);
format.path = fullfile(train.path,'format');
format.targetRef = train.targetRef;
format.templateId = train.templateId;
format.templatePath = train.templatePath;
format.pipelineRef = train.pipelineRef;
format.ctx = train.ctx;
format.ctx.run.paths.run_path = format.path;
formatted = localRun(format,snapshot,true);
assert(formatted.summary.outputCount > 0);
train.ctx.dataSeriesNames = formatted.summary.dataSeriesNames;
execute(train,snapshot);
assert(isfile(fullfile(linked.path,[linked.strid '.mat'])));
[test,snapshot] = classifierPrepareTrainingRun(linked,4,mode,'test_check','validate');
result = execute(test,snapshot);
assert(any(strcmp({result.artifacts.kind},'classifier_prediction')));
prediction = roi('ROI4',[]); prediction.path = fullfile(test.path,'predictions');
prediction.load('data');
assert(any(strcmp({prediction.data.groupid},linked.strid)));
at = strcmp({prediction.data.groupid},linked.strid);
assert(any(prediction.data(at).data.id > 0));
assert(nnz(at)==numel(prediction.data),'Result copied input or ground-truth data.');
assert(isequaln(source,files(legacy.path)));
assert(strcmp(dataset,fileread(linked.datasetFile)));
assert(isempty(dir(fullfile(linked.path,'im_*.h5'))));
fprintf('LINKED CLASSIFIER FORMAT, TRAIN AND TEST PASSED (%s)\n',mode);

    function result = execute(run,path)
        if isempty(hubCommit)
            result = localRun(run,path,false);
            return;
        end
        hub = detecdiv_hub_settings_get();
        [job,~] = detecdiv_hub_submit_pipeline_run(run,[],'Hub',hub,'ExecutionTargetId',hubTargetId);
        id = char(string(job.id));
        fprintf('HUB JOB %s %s\n',run.runId,id);
        until = tic;
        while toc(until) < 900
            job = detecdiv_hub_get_pipeline_run(id,hub);
            if any(strcmpi(job.status,{'done','completed','succeeded','failed','cancelled'})), break; end
            pause(2);
        end
        disp(job.status);
        result = job.result_json;
        if isfield(job,'error_message') && ~isempty(job.error_message), disp(job.error_message); end
        assert(any(strcmpi(job.status,{'done','completed','succeeded'})), ...
            'Hub job %s did not succeed.',id);
        assert(strcmp(result.worker_runtime.code_commit,hubCommit));
    end
end

function result = localRun(run,snapshot,formatOnly)
submission = detecdiv_local_submit_pipeline_run(run,[],snapshot, ...
    'FormatClassifierTraining',formatOnly,'PoolSize',0,'TemplateSnapshotPath',snapshot);
started = tic;
while ~isfile(submission.resultPath) && toc(started) < 180
    pause(.25);
end
assert(isfile(submission.resultPath),'Worker did not write %s',submission.resultPath);
result = jsondecode(fileread(submission.resultPath));
assert(strcmp(result.status,'done'),'%s',result.error);
end

function listing = files(folder)
listing = dir(folder);
listing([listing.isdir]) = [];
end
