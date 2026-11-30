function tests = testPipelineImageToRoiTransfer
tests = functiontests(localfunctions);
end

function setupOnce(t)
root = fileparts(fileparts(fileparts(fileparts(mfilename('fullpath')))));
addpath(genpath(root));
t.TestData.root = tempname; mkdir(t.TestData.root);
producer = pipelineNodeContract(struct('type','roiExtract','pkg','roiExtract'));
producer.binding.mode = 'none'; producer.binding.selectorKeys = {};
producer.requirements.roi.required = false;
producer.selectors.channelsParam = '';
consumer = pipelineNodeContract(struct('type','processor','pkg','ddTestSixChannelConsumer'));
consumer.requirements.roi.channelsMin = 6;
consumer.binding.mode = 'none'; consumer.binding.selectorKeys = {};
writePackage(t.TestData.root,'ddTestExtractionTransfer',producer);
producer.binding.transfer = '';
writePackage(t.TestData.root,'ddTestUndeclaredTransfer',producer);
writePackage(t.TestData.root,'ddTestSixChannelConsumer',consumer);
addpath(t.TestData.root);
end

function teardownOnce(t)
rmpath(t.TestData.root);
rmdir(t.TestData.root,'s');
end

function testDeclaredTransferProjectsRawChannels(t)
[pipe,ctx] = fixture('ddTestExtractionTransfer',6);
[ok,r] = validatePipeline(pipe,ctx,struct('allowGui',false));
verifyTrue(t,ok,strjoin(r.errors,' | '));
outputs = r.binding.nodes.extract.resources.outputs;
verifyTrue(t,all(ismember(ctx.channels,{outputs.concreteName})));
verifyTrue(t,all(strcmp({outputs.sourceKind},'imagesToRoi')));
end

function testOrdinaryProcessorDoesNotInheritRawChannels(t)
[pipe,ctx] = fixture('ddTestUndeclaredTransfer',6);
[ok,r] = validatePipeline(pipe,ctx,struct('allowGui',false));
verifyFalse(t,ok);
verifyTrue(t,any(contains(r.errors,'expects at least 6 channel(s)')));
end

function testInsufficientSourceInventoryStillFails(t)
[pipe,ctx] = fixture('ddTestExtractionTransfer',5); ctx.roiChannels = {};
[ok,r] = validatePipeline(pipe,ctx,struct('allowGui',false));
verifyFalse(t,ok);
verifyTrue(t,any(contains(r.errors,'expects at least 6 channel(s)')));
end

function testDeclaredSourceChannelCellListProjectsWithoutProject(t)
names = {'ch1--','ch2--','ch3--','ch4--','ch5--','ch6--'};
assertDeclaredSourceInventory(t,names);
end

function testDeclaredSourceChannelStringArrayProjectsWithoutProject(t)
names = ["ch1--" "ch2--" "ch3--" "ch4--" "ch5--" "ch6--"];
assertDeclaredSourceInventory(t,names);
end

function testDryRunResolvesNamedSourceWithEmptyFilterAndExistingRoi(t)
names = {'0 TL _z1','RoGFP_z2','0 TL _z3'};
for filter = {[], {}}
    pipe = sourceExtractionPipeline(filter{1});
    ctx = struct('images',1,'channels',{names},'roiList',roi('existing',[]));
    [ok, report] = runPipelineDry(pipe, ctx, struct('allowGui',false));
    verifyTrue(t,ok,strjoin(report.errors,' | '));
    verifyEqual(t,report.nodes(2).params.extractChannels,names);
    verifyEqual(t,{report.binding.nodes.extract.resources.outputs.concreteName},names);
end
end

function testNamedSourceUsesOnlyChannelsDeclaredByItsLoader(t)
names = {'BF','GFP','RFP'};
selected = names([1 3]);
pipe = sourceExtractionPipeline(selected);
ctx = struct('images',1,'channels',{names},'roiList',roi('existing',[]));
[ok, report] = runPipelineDry(pipe, ctx, struct('allowGui',false));
verifyTrue(t,ok,strjoin(report.errors,' | '));
verifyEqual(t,report.nodes(2).params.extractChannels,selected);
verifyEqual(t,{report.binding.nodes.extract.resources.outputs.concreteName},selected);
end

function testNamedSourceWithUnknownInventoryRemainsDeferred(t)
pipe = sourceExtractionPipeline([]);
ctx = struct('images',1,'roiList',roi('existing',[]));
[resolved, report] = pipelineResolveBindings(pipe, ctx, struct('allowGui',false));
verifyEqual(t,resolved.nodes(2).params.extractChannels,'@load.channels');
verifyEmpty(t,report.applied);
end

function pipe = sourceExtractionPipeline(filter)
loader = node('load','dataLoader'); loader.type = 'dataLoader';
loader.params = struct('channelFilter',{filter});
extract = node('extract','roiExtract'); extract.type = 'roiExtract';
extract.params = struct('extractChannels','@load.channels');
edge = struct('from','load','to','extract','fromPort','', ...
    'toPort','','condition','resourceBinding');
pipe = struct('nodes',[loader extract],'edges',edge);
end

function assertDeclaredSourceInventory(t,names)
loader = node('load','dataLoader'); loader.type = 'dataLoader';
loader.params = struct('channelFilter',{names});
identify = node('identify','roiManual'); identify.type = 'roiManual';
extract = node('extract','ddTestExtractionTransfer');
analysis = node('analysis','ddTestSixChannelConsumer');
edges(1) = struct('from','load','to','identify', ...
    'fromPort','images','toPort','images','condition','');
edges(2) = struct('from','identify','to','extract', ...
    'fromPort','roiList','toPort','roiList','condition','');
edges(3) = struct('from','extract','to','analysis', ...
    'fromPort','roiList','toPort','roiList','condition','');
pipe = struct('nodes',[loader identify extract analysis],'edges',edges);
[ok,r] = validatePipeline(pipe,struct(),struct('allowGui',false));
verifyTrue(t,ok,strjoin(r.errors,' | '));
expected = cellstr(string(names));
outputs = r.binding.nodes.load.resources.outputs;
verifyEqual(t,{outputs.concreteName},expected);
verifyEqual(t,{outputs.symbol},repmat({'load.channels'},size(expected)));
verifyTrue(t,all(strcmp({outputs.sourceKind},'sourceInventory')));
outputs = r.binding.nodes.extract.resources.outputs;
verifyTrue(t,all(ismember(expected,{outputs.concreteName})));
verifyTrue(t,all(ismember(expected,r.binding.nodes.analysis.availableChannels)));
end

function [pipe,ctx] = fixture(producer,count)
a = node('extract',producer); b = node('analysis','ddTestSixChannelConsumer');
pipe = struct('nodes',[a b],'edges',struct('from','extract','to','analysis', ...
    'fromPort','roiList','toPort','roiList','condition',''));
names = arrayfun(@(i)sprintf('raw%d',i),1:count,'UniformOutput',false);
ctx = struct('images',1,'roiList',1,'channels',{names},'roiChannels',{{'Channel 1'}}, ...
    'run',struct('inputSourceMode','existing_rois'));
end

function n = node(id,pkg)
n = struct('id',id,'type','processor','pkg',pkg,'func',[pkg '.process'], ...
    'params',struct('pkg',pkg),'enabled',true);
end

function writePackage(root,name,contract)
folder = fullfile(root,['+' name]); mkdir(folder);
save(fullfile(folder,'contract.mat'),'contract');
fid = fopen(fullfile(folder,'executionSpec.m'),'w');
fprintf(fid,['function spec=executionSpec()\n' ...
    's=load(fullfile(fileparts(mfilename(''fullpath'')),''contract.mat''));\n' ...
    'spec=struct(''contract'',s.contract);\nend\n']); fclose(fid);
fid = fopen(fullfile(folder,'process.m'),'w');
fprintf(fid,'function out=process(varargin)\nout=[];\nend\n'); fclose(fid);
end
