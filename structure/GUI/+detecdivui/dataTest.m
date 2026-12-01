function dataTest(previewPath)
%DATATEST Score plots, immutable snapshots, frame navigation and saved layouts.
if nargin < 1, previewPath = ''; end
folder = tempname; mkdir(folder); clean = onCleanup(@()rmdir(folder,'s'));
r = roi('Data',[1 1 12 12]); r.path = folder;
r.image = ones(12,12,1,4,'uint16'); r.channelid = 1; r.display.channel = {'BF'};
values = table((1:4)',categorical({'A';'B';'A';'B'}), ...
    {[1 2];[3 4];[5 6];[7 8]},["G1";"S";"G1";"S"], ...
    [(1:4)' (11:14)' (21:24)'], ...
    'VariableNames',{'Signal','State','Vector','Words','Area'});
singleFrame = values(1,{'Area'});
[y,names,~,indices] = score_extractYData(singleFrame,1);
assert(isequal(y,[1 11 21]) && isequal(indices,[1 1 1]) && numel(unique(names))==3);
assert(isempty(score_extractYData(singleFrame([],:),1)));
ds = dataseries(values,{},'groupid','Measurements'); r.data = ds;
ds.plotProperties{1,6} = 'Intensity'; ds.groupProperties = {'Intensity','Image','auto','auto'};
other = roi('Empty',[1 1 12 12]); other.path = folder;
other.image = r.image; other.channelid = 1; other.display.channel = {'BF'};
compatible = roi('Compatible',[1 1 12 12]); compatible.path = folder;
compatible.image = r.image; compatible.channelid = 1; compatible.display.channel = {'BF'};
compatible.data = ds;
p = shallow(); p.io.file = 'Data test'; p.fov.id = 'Position'; p.fov.roi = [r other compatible];
file = fullfile(folder,'layout.json');
v = detecdiv_ui(p,'Visible','off','DiscoverWorkspace',false, ...
    'LayoutFile',file,'AutoSaveLayout',false,'RecentProjectsFile','','RecentPipelinesFile','');
cleanup = onCleanup(@()safeDelete(v));
stop(timerfindall('Tag','DetecDivDockMenu'));
assert(~v.Host.isWidgetVisible('Data') && isempty(v.Data.Series));
legacy = v.Host.snapshot(); legacy.widgets = rmfield(legacy.widgets,'data');
fid = fopen(fullfile(folder,'legacy.json'),'w'); fprintf(fid,'%s',jsonencode(legacy)); fclose(fid);
assert(v.Host.restoreLayout(fullfile(folder,'legacy.json')) && ~v.Host.isWidgetVisible('Data'));
v.selectAgentLocation([1 1 1]);
v.Host.findCommand('Data').invoke();
assert(v.Host.isWidgetVisible('Data') && isscalar(v.Data.Series));
assert(v.Host.App.DocumentLayout.gridDimensions.h==2);

% Data can be open in a saved tab group with Image in front.
stacked = detecdivui.WorkspaceLayout.tabWith(v.Host.App.DocumentLayout,'workspace_image','workspace_data');
v.Host.App.DocumentLayout = stacked;
v.Host.focusWidget('Image');
v.Host.snapshot();
assert(v.Host.isWidgetVisible('Data') && ~v.Host.Widgets.data.Showing);
v.Host.findCommand('Data').invoke();
layout = v.Host.snapshot();
assert(v.Host.Widgets.data.Showing && ...
    detecdivui.WorkspaceLayout.isBelowImage(layout.layout.documentLayout,'workspace_data'), ...
    'View > Data should bring a background tab into its own panel.');

% A saved place is stale after other tiles have changed while Data was hidden.
v.Host.closeWidget('Data');
hidden = v.Host.snapshot();
layout = detecdivui.WorkspaceLayout.geometry(hidden.layout.documentLayout);
layout.columnWeights(1:2) = layout.columnWeights(1:2) + [-.02 .02];
v.Host.App.DocumentLayout = layout;
v.Host.snapshot();
v.Host.findCommand('Data').invoke();
reopened = v.Host.snapshot();
assert(v.Host.Widgets.data.Showing && ...
    detecdivui.WorkspaceLayout.isBelowImage(reopened.layout.documentLayout,'workspace_data'), ...
    'View > Data should show a dedicated panel when its saved placement is stale.');
assert(max(abs(reopened.layout.documentLayout.columnWeights(:)-layout.columnWeights(:)))<.002);
v.Data.loadData(); assert(isscalar(v.Data.Series) && v.Data.Series{1}~=ds);
status = findall(v.widgetFigure('Data'),'Tag','data-status');
assert(contains(status.Text,'4 rows'),status.Text);
marker = findall(v.Data.Axes,'Tag','data-frame-marker'); assert(isscalar(marker) && marker.Value==1);
assert(isequal(v.Data.Axes.XTick,1:4));
assert(isequal(string(v.Data.Axes.XTickLabel(:)),string((1:4)')), ...
    'Short frame plots must not repeat rounded fractional tick labels.');
v.Data.navigate(3); assert(v.annotationFrame()==3 && marker.Value==3);
slider = findall(v.Figure,'Tag','time-slider'); slider.Value = 2; slider.ValueChangedFcn(slider,[]);
assert(marker.Value==2);
variable = findall(v.widgetFigure('Data'),'Tag','data-variable');
variable.Value = 'State'; variable.ValueChangedFcn(variable,[]);
assert(isequal(string(v.Data.Axes.YTickLabel),["A";"B"]),status.Text);
variable.Value = 'Words'; variable.ValueChangedFcn(variable,[]);
assert(isequal(string(v.Data.Axes.YTickLabel),["G1";"S"]),status.Text);

% A legacy measurement can have several numeric components per frame.
variable.Value = 'Area'; variable.ValueChangedFcn(variable,[]);
curves = findall(v.Data.Axes,'Type','line');
curves = curves(arrayfun(@(curve)numel(curve.YData)==height(values),curves));
assert(numel(curves)==3 && contains(status.Text,'4 rows'),status.Text);
assert(numel(unique({curves.DisplayName}))==3);
assert(isequal(sortrows(vertcat(curves.YData)),sortrows(values.Area.')));
v.Data.navigate(3); assert(v.annotationFrame()==3);

group = findall(v.widgetFigure('Data'),'Tag','data-group');
group.Value = 'Intensity'; group.ValueChangedFcn(group,[]);
assert(isscalar(findall(v.Data.Axes,'Type','image')),status.Text);
v.Data.navigate(3); assert(v.annotationFrame()==3);
v.selectAgentLocation([1 1 3]); assert(strcmp(group.Value,'Intensity') && isscalar(v.Data.Series));
v.selectAgentLocation([1 1 1]); assert(strcmp(group.Value,'Intensity') && isscalar(v.Data.Series));
variable.Value = 'Vector'; variable.ValueChangedFcn(variable,[]);
curves = findall(v.Data.Axes,'Type','line'); assert(numel(curves)==4,status.Text);
drawnow;
assert(v.Data.Axes.YLim(2)>=8 && v.Data.Axes.YLim(1)<=1,mat2str(v.Data.Axes.YLim));
assert(v.Data.Axes.XLim(2)>=4);
assert(strcmp(v.Data.Axes.YDir,'normal'));
units = findall(v.widgetFigure('Data'),'Tag','data-time-units'); units.Value = 'Minutes';
interval = findall(v.widgetFigure('Data'),'Tag','data-interval'); interval.Value = 2.5;
units.ValueChangedFcn(units,[]); v.Data.navigate(10); assert(v.annotationFrame()==4);
assert(isequal(ds.data,values) && isequal(r.data,ds) && all(r.image(:)==1));
v.selectAgentLocation([1 1 3]);
assert(strcmp(variable.Value,'Vector') && strcmp(group.Value,'Variable') && strcmp(units.Value,'Minutes'));
v.selectAgentLocation([1 1 1]); assert(strcmp(variable.Value,'Vector')); v.Data.navigate(10);
if ~isempty(previewPath), v.Host.capture(previewPath); end
% Non-temporal data must never navigate the image or show a frame marker.
ds.type = 'generation'; v.Data.loadData(); v.Data.navigate(1);
assert(v.annotationFrame()==4 && isempty(findall(v.Data.Axes,'Tag','data-frame-marker')));
ds.type = 'temporal'; ds.data = values(1,:); v.Data.loadData();
assert(contains(status.Text,'1 rows'),status.Text);
% Switching targets clears snapshots immediately; never retains another ROI's curves.
v.selectAgentLocation([1 1 2]); assert(isempty(v.Data.Series) && isempty(findall(v.Data.Axes,'Type','line')));
v.Data.loadData(); assert(strcmp(status.Text,'No dataseries'),status.Text);
% Disk-backed series load into a scratch ROI, without populating live caches.
r.data = ds; r.save('data'); r.data = dataseries(); v.selectAgentLocation([1 1 1]); v.Data.loadData();
assert(isscalar(v.Data.Series) && isempty(r.data.data));
dataFigure = v.widgetFigure('Data'); dataAxes = v.Data.Axes;
close(dataFigure); started = tic;
while v.Host.isWidgetVisible('Data')
    assert(toc(started)<12,'Data Close did not finish.'); pause(.05); drawnow;
end
assert(isvalid(dataAxes));
v.openData(); assert(v.Data.Axes == dataAxes && isscalar(v.Data.Series));
v.Host.setDocked('Data',false); v.Host.saveLayout();
assert(~v.Host.isDocked('Data')); v.Host.setDocked('Data',true);
assert(v.Host.restoreLayout(file) && ~v.Host.isDocked('Data') && v.Host.isWidgetVisible('Data'));
v.Host.setDocked('Data',true); v.closeProject(1); assert(isempty(v.Data.Series));
disp('Data test passed: Score types, immutable cached/disk snapshots, frame synchronization, context clearing, float/redock and old/new layouts.');
end
function safeDelete(viewer)
if isvalid(viewer), delete(viewer); end
end
