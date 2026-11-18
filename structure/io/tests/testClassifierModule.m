function testClassifierModule()
% A legacy classifier can be reopened and used without duplicating its ROIs.
root = tempname;
mkdir(root);
cleanup = onCleanup(@()rmdir(root,'s'));

legacy = classi(root,'legacy',4);
legacy.classifierPkg = 'cellposesam';
legacy.category = {'Pixel'};
legacy.classes = {'cell'};
legacy.trainingset = 1;
legacy.dataset.split = struct('train',1,'val',[],'test',2);
legacy.trainingParam = struct('epochs',uint16(10),'sizes',{{[8 16],[],["Phase"; "GFP"]}});
legacy.executionParam = struct('diameter',NaN,'limits',[NaN; -Inf; Inf], ...
    'bitmask',intmax('uint64'));
for k = 1:2
    r = roi(sprintf('Trap %d',k),[1 1 12 16]);
    r.path = legacy.path;
    r.image = reshape(uint16(1:384),16,12,1,2);
    r.display.channel = {'Phase'};
    legacy.roi(k) = r;
end
legacy.bounds.RoiValues(1) = struct('roi_id','Trap 1','roi_index',1, ...
    'values',[1 2],'updated_at','2026-11-18');
expectedPixels = legacy.roi(1).image;
classiSave(legacy);
source = classiLoad(fullfile(legacy.path,[legacy.strid '_classification.mat']));
sourceEntries = dir(source.path);
sourceEntries([sourceEntries.isdir]) = [];

file = classifierModule.fork(source,root,'linked');
linked = classiLoad(file);
assert(strcmp(linked.strid,'linked') && strcmp(linked.classifierPkg,source.classifierPkg));
assert(isequaln(linked.trainingParam,source.trainingParam) && isequaln(linked.executionParam,source.executionParam));
assert(isequaln(linked.dataset.split,source.dataset.split) && isequaln(linked.bounds,source.bounds));
expectedSpec = annotationManager.specForClassifier(source);
assert(isequaln(annotationManager.specForClassifier(linked),expectedSpec));
assert(strcmp(expectedSpec.classifierId,source.strid));
assert(isempty(linked.roi(1).image) && ~isequal(linked.roi(1),source.roi(1)));
assert(detecdivui.RecentClassifiers.samePath(fullfile(linked.roi(1).path,'a.mat'),fullfile(source.path,'a.mat')));
linked.roi(1).load('Silent');
assert(isequal(linked.roi(1).image,expectedPixels));

% Saving parameters never writes linked pixels, even when the viewer has loaded them.
linked.roi(1).image(:) = 0;
linked.executionParam.diameter = 17;
linked.dataset.channels = {'Phase','GFP'};
annotation = linked.annotationSession(1);
try
    annotation.markReviewed();
    error('testClassifierModule:Writable','Linked annotations should be read-only.');
catch err
    assert(strcmp(err.identifier,'annotationManager:LinkedDataset'),'%s',err.message);
end
datasetText = fileread(linked.datasetFile);
classiSave(linked);
assert(strcmp(fileread(linked.datasetFile),datasetText));
reopened = classiLoad(file);
assert(reopened.executionParam.diameter==17 && isequal(reopened.getInputChannels(),{'Phase','GFP'}));
reopened.roi(1).load('Silent');
assert(isequal(reopened.roi(1).image,expectedPixels));
after = dir(source.path);
assert(isequaln(sourceEntries,after(~[after.isdir])));
created = dir(linked.path);
assert(isequal({created(~[created.isdir]).name},{'classifier.json'}));

copyFile = classifierModule.fork(reopened,root,'second');
second = classiLoad(copyFile);
assert(strcmp(second.datasetFile,linked.datasetFile));
assert(~isfile(fullfile(root,'second.dataset.json')));
try
    classifierModule.fork(source,root,'linked');
    error('testClassifierModule:Overwritten','Creating an existing classifier should fail.');
catch err
    assert(strcmp(err.identifier,'classifierModule:Exists'),'%s',err.message);
end
try
    linked.removeROI(1);
    error('testClassifierModule:Writable','Linked ROI membership should be read-only.');
catch err
    assert(strcmp(err.identifier,'classifierModule:Membership'),'%s',err.message);
end

% Moving the tree together preserves both relative references.
newRoot = fullfile(root,'moved');
mkdir(newRoot);
movefile(source.path,newRoot);
movefile(linked.path,newRoot);
movefile(linked.datasetFile,newRoot);
moved = classiLoad(fullfile(newRoot,'linked','classifier.json'));
moved.roi(1).load('Silent');
assert(isequal(moved.roi(1).image,expectedPixels));
end
