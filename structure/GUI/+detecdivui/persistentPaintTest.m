function persistentPaintTest()
%PERSISTENTPAINTTEST Follow a track across changing and occupied mask labels.
folder=tempname; mkdir(folder); files=onCleanup(@()rmdir(folder,'s'));
r=roi('Cells',[1 1 30 30]); r.path=folder;
r.image=zeros(30,30,2,4,'uint16'); r.image(:,:,1,:)=100;
r.image(4:8,4:8,2,1)=1; r.image(4:8,4:8,2,2)=4;
r.image(20:24,20:24,2,2)=2;
r.image(20:24,20:24,2,3)=1;
r.channelid=1:2; r.display.channel={'Phase','Cells'};
r.display.indexed=[false true]; r.display.intensity=[1 1 1;0 0 0];
r.display.rgb=ones(2,3); r.display.selectedchannel=[true true];
[model,report]=cellModel.fromLegacy(r,'Channels',{'Cells'}); assert(report.validation.ok);
model.instances.track_id(model.instances.frame==1)=uint64(10);
model.instances.track_id(model.instances.frame==2)=uint64(10);
model.instances.track_id(model.instances.frame==2 & model.instances.mask_label==2)=uint64(20);
model.instances.track_id(model.instances.frame==3)=uint64(20);
[model,~]=cellModel.setParentTrack(model,1,2,uint64(20),uint64(10));
model.relations.confidence(1)=NaN;
r.cellModel=model; r.cellModelInfo.loaded=true;
p=shallow(); p.io.file='Persistent paint'; p.fov.id='Position'; p.fov.roi=r;
v=detecdiv_ui(p,'Visible','off','DiscoverWorkspace',false,'LayoutFile','', ...
    'AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','','RecentClassifiersFile','');
cleanup=onCleanup(@()closeViewer(v));
v.selectAgentLocation([1 1 1]);
v.selectDisplayLayer('Cells'); v.openContourTool(); w=v.Masks; d=w.current();
assert(w.current()==d && ~d.Dirty && ~d.hasModelEdits(), ...
    'Missing relation confidence must not replace a clean draft.');
field=findall(v.widgetFigure('Annotations'),'Tag','mask-label');
ax=v.roiAxes(); w.mouseDown(ax,[5 5],'open',{});
assert(w.Active && field.Value==1);
txt=findall(ax,'Tag','mask-selection-id'); assert(isscalar(txt)&&strcmp(txt.String,'1'));
assert(strcmp(txt.VerticalAlignment,'middle'));
setFrame(2); assert(field.Value==4);
assert(~isempty(findall(v.roiAxes(),'Tag','mask-selection-id','String','4')));
setFrame(3); assert(field.Value==2,'An occupied label must not be reused for another track.');
ax=v.roiAxes(); w.mouseDown(ax,[10 10],'normal',{}); w.mouseMove([13 10]); w.mouseUp([13 10]);
plane=d.read(3); assert(plane(10,10)==2);
m=d.previewModel(); hit=cellModel.findInstance(m,1,3,2);
other=cellModel.findInstance(m,1,3,1); assert(hit.track_id==10 && other.track_id==20);
w.action('undo'); m=d.previewModel(); assert(isempty(cellModel.findInstance(m,1,3,2)));
w.action('redo'); m=d.previewModel(); hit=cellModel.findInstance(m,1,3,2); assert(hit.track_id==10);
setFrame(4); assert(field.Value==1);
ax=v.roiAxes(); w.mouseDown(ax,[10 10],'normal',{}); w.mouseMove([13 10]); w.mouseUp([13 10]);
m=d.previewModel(); hit=cellModel.findInstance(m,1,4,1); assert(hit.track_id==10);
w.action('save'); assert(~d.Dirty);
loaded=roi(r.id,r.value); loaded.path=folder; loaded.load('Data',false,'Silent');
[stored,report]=loaded.loadCellModel(); assert(report.validation.ok);
hit=cellModel.findInstance(stored,1,3,2); assert(hit.track_id==10);
hit=cellModel.findInstance(stored,1,4,1); assert(hit.track_id==10);
w.key('escape',false); setFrame(1);
tool=findall(v.Figure,'Tag','mask-tool'); tool.Value='Brush';
ax=v.roiAxes(); w.mouseDown(ax,[15 15],'normal',{}); w.mouseMove([17 15]); w.mouseUp([17 15]);
plane=d.read(1); assert(plane(15,15)~=1);
disp('Persistent paint passed: track labels, occupied labels, undo/redo and release.');
    function setFrame(frame)
        control=findall(v.Figure,'Tag','frame-number'); control.Value=frame; control.ValueChangedFcn(control,[]);
    end
end
function closeViewer(v)
if ~isvalid(v), return; end
if ~isempty(v.Masks), for k=1:numel(v.Masks.Drafts), v.Masks.Drafts{k}.discard(); end; end
delete(v);
end
