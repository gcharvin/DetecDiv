function contourTest(previewPath)
%CONTOURTEST Native mask assistant, geometry, keyboard, drafts and persistence.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); clean = onCleanup(@()rmdir(folder,'s'));
project = shallow(); project.io.file = 'Contour test'; project.fov.id = 'Position';
r = roi('Cells',[1 1 32 32]); r.path = folder;
r.image = zeros(32,32,3,3,'uint16'); r.image(:,:,1,:) = repmat(uint16(magic(32)),1,1,1,3);
r.image(5:18,5:18,2,:) = 1; r.image(10:12,10:12,2,:) = 0;
r.image(21:26,5:10,2,1) = 1; r.image(23:24,7:8,2,1) = 0;
r.image(3:20,3:20,3,:) = 2;
r.channelid = [1 2 3]; r.display.channel = {'BF','Mask','Overlay'};
r.display.intensity = [1 1 1;0 0 0;0 0 0]; r.display.rgb = ones(3,3);
r.display.selectedchannel = [true true false]; r.display.indexed = [false true true];
r.display.alpha = [1 .4 .35]; r.display.contour = [false false false]; r.display.width = [1 1 1];
r.display.displaylim = repmat([0;1],1,3); source = r.image;
project.fov.roi = r;
viewer = detecdiv_ui(project,'Visible','off','DiscoverWorkspace',false, ...
    'LayoutFile','','AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','');
cleanup = onCleanup(@()delete(viewer));
stop(timerfindall('Tag','DetecDivDockMenu'));
assert(isempty(viewer.Masks));
tree = findall(viewer.widgetFigure('Projects'),'Tag','projects-tree');
node = findall(tree,'Tag','roi-node'); tree.SelectedNodes = node; tree.SelectionChangedFcn(tree,[]);
viewer.selectDisplayLayer('BF');
image = findall(viewer.roiAxes(),'Type','image');
detecdivui.Callback.call(image.ButtonDownFcn,image,struct('IntersectionPoint',[7 7 0]));
selection = viewer.selectedAnnotation();
assert(strcmp(viewer.activeLayer(),'Mask') && selection.label==1);
assert(viewer.Host.isWidgetVisible('Objects') && viewer.Objects.SelectedLabel == 1);
assert(~isempty(findall(viewer.roiAxes(),'Tag','review-selection','Type','text','String','1')));
assert(isempty(viewer.Masks) && isequal(r.image,source));
% Click just outside the first labeled pixel, on the rendered contour edge.
detecdivui.Callback.call(image.ButtonDownFcn,image,struct('IntersectionPoint',[4.49 7 0]));
selection = viewer.selectedAnnotation();
assert(selection.label==1 && isempty(viewer.Masks) && isequal(r.image,source));
% A contour below another visible mask can be picked without hiding either layer.
viewer.DisplayModel.setVisible(3,true);
viewer.DisplayModel.setLabelStyle(2,'Fill + Contours',1);
viewer.selectDisplayLayer('BF');
image = findall(viewer.roiAxes(),'Type','image');
edgeClick = struct('IntersectionPoint',[5 7 0]);
for name = {'Mask','Overlay','Mask'}
    detecdivui.Callback.call(image.ButtonDownFcn,image,edgeClick);
    assert(strcmp(viewer.activeLayer(),name{1}) && strcmp(viewer.selectedAnnotation().channel,name{1}));
    assert(viewer.DisplayModel.Layers(2).visible && viewer.DisplayModel.Layers(3).visible);
end
assert(isempty(viewer.Masks) && isequal(r.image,source));
viewer.DisplayModel.setVisible(3,false);
oldDown = viewer.Figure.WindowButtonDownFcn;
% The selected layer may be hidden or set to display contours alone.
viewer.DisplayModel.setVisible(2,false);
viewer.DisplayModel.setOpacity(2,0);
viewer.DisplayModel.setLabelStyle(2,'Contours',1);
viewer.Host.findCommand('Edit Contours...').invoke();
assert(isa(viewer.Masks,'detecdivui.MaskWidget') && viewer.Masks.Active);
assert(viewer.DisplayModel.Layers(2).visible && viewer.DisplayModel.Layers(2).opacity > 0);
assert(strcmp(viewer.DisplayModel.labelStyle(2).mode,'Fill + Contours'));
assert(isempty(findall(viewer.roiAxes(),'Tag','review-selection')));
widget = viewer.Masks;
label = findall(viewer.widgetFigure('Objects'),'Tag','mask-label'); assert(label.Value==1);
assert(~isempty(findall(viewer.roiAxes(),'Tag','mask-selection')));
toolbar = findall(viewer.Figure,'Tag','image-annotation-toolbar');
tool = findall(toolbar,'Tag','mask-tool'); radius = findall(toolbar,'Tag','mask-radius');
assert(strcmp(toolbar.Visible,'on') && strcmp(tool.Value,'Brush'));
ax = viewer.roiAxes(); draft = widget.current(); radius.Value = 2;
before = draft.read(1);
image = findall(ax,'Type','image');
unpaintedPixel = image.CData(7,24,:);
widget.mouseDown(ax,[18 7],'normal',{});
widget.mouseMove([25 7]);
preview = findall(ax,'Tag','mask-stroke');
assert(isscalar(preview) && strcmp(preview.Type,'image') && preview.AlphaData(7,24)>0);
assert(isequal(draft.read(1),before) && isequal(r.image,source));
widget.mouseUp([25 7]);
expected = score_editMaskPlane('paint',before,[(18:25)' repmat(7,8,1)],1,2,false);
assert(isequal(draft.read(1),expected));
assert(numel(draft.UndoStack)==1 && isempty(findall(ax,'Tag','mask-stroke')));
image = findall(ax,'Type','image');
assert(~isequal(image.CData(7,24,:),unpaintedPixel),'The painted draft is missing from the rendered image.');
viewer.closeContourTool();
image = findall(ax,'Type','image');
assert(~isequal(image.CData(7,24,:),unpaintedPixel) && isequal(r.image,source));
viewer.openContourTool();
widget.action('undo');
widget.mouseDown(ax,[7 7],'extend',{'shift'});
widget.mouseMove([8 7]);
assert(~isempty(findall(ax,'Tag','mask-stroke')) && isequal(draft.read(1),before));
widget.key('escape',false); widget.mouseUp([8 7]);
assert(~draft.Dirty && isempty(findall(ax,'Tag','mask-stroke')));
tool.Value = 'Brush';
widget.mouseDown(ax,[7 7],'normal',{}); widget.mouseUp([7 7]);
assert(label.Value==1 && ~draft.Dirty);
widget.mouseDown(ax,[7 7],'open',{});
plane = draft.read(1);
assert(plane(11,11)==1 && plane(23,7)==0 && isequal(r.image,source));
assert(numel(draft.UndoStack)==1);
widget.action('undo'); assert(~draft.Dirty);
widget.key('escape',false);
tool.Value = 'Select';
widget.mouseDown(ax,[7 7],'open',{});
status = findall(viewer.Figure,'Tag','status');
assert(widget.Active && contains(status.Text,'Mask 1 has no assigned track'));
tool.Value = 'Brush';
widget.mouseDown(ax,[24 7],'normal',{}); widget.mouseUp([24 7]);
assert(label.Value==0 && ~draft.Dirty && isempty(draft.UndoStack));
assert(isempty(findall(ax,'Tag','mask-selection')));
widget.mouseDown(ax,[24 7],'normal',{}); widget.mouseMove([27 7]); widget.mouseUp([27 7]);
painted = draft.read(1);
widget.mouseDown(ax,[24 16],'normal',{}); widget.mouseUp([24 16]);
assert(label.Value==0 && numel(draft.UndoStack)==1 && isequal(draft.read(1),painted));
widget.mouseDown(ax,[24 16],'normal',{}); widget.mouseMove([27 16]); widget.mouseUp([27 16]);
plane = draft.read(1);
assert(plane(7,7)==1 && plane(7,24)==2 && plane(16,24)==3);
widget.action('undo'); widget.action('undo');
assert(~draft.Dirty && isequal(r.image,source));
widget.select(7,7);
widget.action('fill');
assert(draft.Dirty && draft.Masks(11,11,1,1)==1 && isequal(r.image,source));
% Browser key events go through the same canvas router as frame navigation.
viewer.Host.focusWidget('Image'); viewer.Host.show(); settle();
window = imageWindow(viewer);
send(window,']',false); settle(); assert(radius.Value==3);
send(window,'[',false); settle(); assert(radius.Value==2);
send(window,'z',true); settle(); assert(~draft.Dirty);
send(window,'y',true); settle(); assert(draft.Dirty);
send(window,'Delete',false); settle(); assert(~any(draft.read(1),'all'));
send(window,'z',true); settle(); assert(draft.Masks(11,11,1,1)==1);
before = viewer.DisplayModel.Layers(2).opacity;
[~,special] = detecdiv_prefs_get_shortcuts(); send(window,special{5}{2},false); settle();
assert(viewer.DisplayModel.Layers(2).opacity > before);
send(window,'ArrowRight',false); settle();
frame = findall(viewer.Figure,'Tag','frame-number'); assert(frame.Value==2);
assert(draft.Masks(11,11,1,2)==0);
assert(isempty(findall(viewer.roiAxes(),'Tag','mask-selection')));
% Brush starts a new label on background on the new frame.
ax = viewer.roiAxes();
widget.mouseDown(ax,[25 25],'normal',{}); widget.mouseMove([28 25]); widget.mouseUp([28 25]);
assert(draft.Masks(25,25,1,2)==2 && isequal(r.image,source));
viewer.closeContourTool(); assert(~widget.Active && isequal(viewer.Figure.WindowButtonDownFcn,oldDown));
assert(strcmp(toolbar.Visible,'off'));
tabs = findall(viewer.widgetFigure('Objects'),'Tag','objects-tools');
assert(isempty(findall(tabs,'Tag','mask-tab')) && draft.Dirty);
viewer.openContourTool(); assert(widget.current()==draft);
% The actual native X-close is vetoed until the asynchronous choice resolves.
viewer.Host.App.close();
button = findall(groot,'Tag','mask-close-cancel'); assert(isscalar(button));
button.ButtonPushedFcn(button,[]);
assert(isvalid(viewer) && draft.Dirty && viewer.Masks.Active);
if ~isempty(previewPath), viewer.Host.capture(previewPath); end
% Widget follows the native Objects document through float/redock.
viewer.Host.setDocked('Objects',false); viewer.Host.setDocked('Objects',true);
assert(widget.current()==draft && widget.Active);
widget.action('save'); assert(~draft.Dirty);
assert(r.image(11,11,2,1)==1 && r.image(25,25,2,2)==2);
assert(isequal(r.image(:,:,1,:),source(:,:,1,:)));
loaded = roi(r.id,r.value); loaded.path=folder; loaded.load('Data',false,'Silent');
assert(isequal(r.image,loaded.image));
% Done removes callbacks; explicit Save Project remains metadata-only.
viewer.closeContourTool(); assert(isempty(findall(viewer.roiAxes(),'Tag','mask-selection')));
assert(~viewer.Progress.Active && ~widget.Progress.Active);
% Save-and-close a project resumes the exact pending action, without a
% blocking question or a global project-index callback.
draft.edit(3,'paint',[25 8],3,2,false); viewer.contourChanged();
viewer.closeProject();
button = findall(groot,'Tag','mask-close-save'); assert(isscalar(button));
button.ButtonPushedFcn(button,[]); assert(isempty(viewer.Sessions) && r.image(8,25,2,3)==3);
viewer.addProject(project); tree = findall(viewer.widgetFigure('Projects'),'Tag','projects-tree');
node = findall(tree,'Tag','roi-node'); tree.SelectedNodes = node; tree.SelectionChangedFcn(tree,[]);
viewer.openContourTool(); draft = widget.current();
draft.edit(3,'delete',[],3,2,false); viewer.contourChanged();
viewer.Host.App.close();
button = findall(groot,'Tag','mask-close-discard'); assert(isscalar(button));
button.ButtonPushedFcn(button,[]);
assert(~isvalid(viewer) && r.image(8,25,2,3)==3);
delete(viewer); clear cleanup;
disp('Contour test passed: overlapping mask selection, brush labels, holes, keyboard undo/delete/opacity/frame, isolated drafts, Done, float/redock and H5 save.');
end
function window = imageWindow(viewer)
windows = matlab.internal.webwindowmanager.instance.windowList;
window = windows(arrayfun(@(w)contains(w.URL,viewer.Host.App.Tag),windows)); assert(isscalar(window));
end
function send(window,key,ctrl)
script = "(()=>{const f=Array.from(document.querySelectorAll('iframe')).find(f=>f.src.includes('/imageKeyboard.html'));" + ...
    "const scope=f.closest('.figureContainerNode');const target=scope.querySelector('canvas div');target.focus();" + ...
    "target.dispatchEvent(new KeyboardEvent('keydown',{key:" + jsonencode(key) + ...
    ",ctrlKey:" + lower(string(ctrl)) + ",bubbles:true,cancelable:true}));return true;})()";
window.executeJS(char(script),5);
end
function settle()
drawnow; pause(.3); drawnow;
end
