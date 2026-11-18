function [run, snapshot] = classifierPrepareTrainingRun(classifier, indices, target, runId, intent)
% Prepare a classifier-scoped run using the shared pipeline builder.
if nargin < 5, intent = 'train'; end
intent = validatestring(intent,{'train','validate'});
target = validatestring(target, {'local','hub'});
validateattributes(indices, {'numeric'}, {'vector','nonempty','integer','positive'});
[pipe, indices] = classifierOpenValidationPipeline(classifier,'Intent',intent,'Rois',indices, ...
    'ExecutionTarget',target,'PrepareOnly',true);
run = pipelineRun('',runId,1);
run.path = fullfile(classifier.path,'pipeline_runs',runId);
run.description = 'Classifier training';
if strcmp(intent,'validate'), run.description = 'Classifier test'; end
run.targetRef.type = 'classi';
run.targetRef.classiPath = classifier.path;
run.targetRef.roiIds = indices;
pipe.setPath(fullfile(run.path,'pipeline_snapshot'));
pipelineSave(pipe,'Artifacts',false,'Audit',false);
snapshot = fullfile(pipe.path,'pipeline.json');
run.templateId = pipe.strid;
run.templatePath = snapshot;
run.pipelineRef = struct('id',pipe.strid,'path',pipe.path,'version',pipe.version);

settings = struct('selectedNodes',{{pipe.nodes.id}},'intent',intent, ...
    'inputSource','classifier_rois','runPolicy','restart','gpuPolicy','module_default', ...
    'paths',struct('run_path',run.path));
run.ctx = struct('sel',struct('rois',indices),'run',settings, ...
    'pipelineSpec',jsondecode(fileread(snapshot)),'targetRef',run.targetRef, ...
    'io',struct('globalExistingPolicy','replace','existingPolicy','replace'));
end
