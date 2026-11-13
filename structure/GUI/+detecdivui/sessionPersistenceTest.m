function sessionPersistenceTest()
% Closing a viewer retains live objects; closing a project removes it.
key = 'DetecDivUISession';
hadState = isappdata(0,key);
oldState = [];
if hadState, oldState = getappdata(0,key); end
cleanup = onCleanup(@()restoreState(key,hadState,oldState)); %#ok<NASGU>
if hadState, rmappdata(0,key); end
folder = tempname; mkdir(folder);
cleanupFolder = onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
project = shallow(); project.io.path = folder; project.io.file = 'Session project';
mkdir(fullfile(folder,project.io.file));
project.fov.id = 'Position';
classifier = classi(); classifier.strid = 'Session classifier';
first = detecdiv_ui([],'Visible','off','LayoutFile','','AutoSaveLayout',false, ...
    'RecentProjectsFile','','RecentPipelinesFile','','RecentClassifiersFile','');
first.addProject(project);
first.Classifiers.add(classifier,false);
project.tag = 'Unsaved session change';
delete(first);
run = pipelineRun(); run.runId = 'new_on_disk'; run.templateId = 'example';
run.path = fullfile(folder,project.io.file,'pipeline',run.runId);
mkdir(run.path); pipelineRunSave(run);

second = detecdiv_ui();
closeSecond = onCleanup(@()safeDelete(second)); %#ok<NASGU>
assert(isequal(second.Session.Project,project));
assert(strcmp(second.Session.Project.tag,'Unsaved session change'));
assert(isempty(project.processing.pipelineRun),'Restoring a live project scanned its run folder.');
second.Pipeline.refreshProjectRuns();
assert(numel(project.processing.pipelineRun)==1 && strcmp(project.processing.pipelineRun.runId,run.runId));
assert(any(cellfun(@(c)isequal(c,classifier),second.Classifiers.Classifiers)));
second.closeProject();
delete(second);

third = detecdiv_ui();
closeThird = onCleanup(@()safeDelete(third)); %#ok<NASGU>
assert(~any(cellfun(@(s)isequal(s.Project,project) && isempty(s.Classifier),third.Sessions)));
assert(any(cellfun(@(c)isequal(c,classifier),third.Classifiers.Classifiers)));
delete(third);
disp('Viewer session persistence passed: live project and classifier handles, explicit project close.');
end

function safeDelete(viewer)
if ~isempty(viewer) && isvalid(viewer), delete(viewer); end
end

function restoreState(key,hadState,oldState)
if hadState, setappdata(0,key,oldState);
elseif isappdata(0,key), rmappdata(0,key); end
end
