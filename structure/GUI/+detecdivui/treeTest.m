function treeTest()
%TREETEST Exercise the Projects tables in the docked browser.
names = {'ddUiTreeProjectA','ddUiTreeProjectB','ddUiTreePipeline'};
for k = 1:numel(names)
    assert(~evalin('base',sprintf('exist(''%s'',''var'')',names{k})));
end
cleanup = onCleanup(@()evalin('base',['clear ' strjoin(names,' ')]));
project = shallow(); project.io.file = 'Tree experiment A';
for f = 1:4
    project.fov(f) = fov(); project.fov(f).id = sprintf('Position %d',f);
    region = roi(sprintf('Trap %d',f),[1 1 8 8]);
    region.image = uint16(ones(8)); region.display.channel = {'Phase'};
    project.fov(f).roi = region(ones(1,520));
end
second = shallow(); second.io.file = 'Tree experiment B'; second.fov.id = 'Second position';
second.fov.roi = roi('Second trap',[1 1 8 8]);
template = pipelineConstruct(); template.strid = 'Tree template';
assignin('base',names{1},project); assignin('base',names{2},second);
assignin('base',names{3},template);
viewer = detecdiv_ui([],'DiscoverWorkspace',true,'Visible','on', ...
    'LayoutFile','','AutoSaveLayout',false,'RecentPipelinesFile','');
closeViewer = onCleanup(@()delete(viewer));
browser = findall(viewer.widgetFigure('Projects'),'Tag','projects-browser');
assert(numel(browser.Data.projects)==2 && isempty(browser.Data.rois));
viewer.Host.focusWidget('Projects');
clickRow('project',1);
waitFor(@()browser.Data.project==1 && numel(browser.Data.fovs)==4);
clickRow('fov',4);
waitFor(@()browser.Data.fov==4 && numel(browser.Data.rois)==520);
clickRow('roi',500);
waitFor(@()browser.Data.roi==500 && ismember(500,[browser.Data.openROIs{:}]));
assert(viewer.Session.Position==4 && viewer.Session.Zone==500);
clickRow('fov',1);
waitFor(@()browser.Data.fov==1 && browser.Data.roi==0);
assert(isempty(browser.Data.openROIs));
clickRow('fov',4);
waitFor(@()browser.Data.fov==4 && ismember(500,[browser.Data.openROIs{:}]));
disp('Projects browser passed: independent tables, selection and open image status.');

    function clickRow(kind,index)
        script = sprintf(['(()=>{const f=[...document.querySelectorAll("iframe")].find(' ...
            'x=>x.src.includes("/projectBrowser.html")&&x.contentDocument?.body.dataset.ready==="true");' ...
            'const r=f?.contentDocument.querySelector(''#%s tr[data-index="%d"]'');' ...
            'if(!r)return false;r.click();return true;})()'],kind,index);
        started = tic;
        while ~jsondecode(viewer.Host.menuScript(script))
            if toc(started)>15
                info = viewer.Host.menuScript(['JSON.stringify([...document.querySelectorAll("iframe")].map(' ...
                    'f=>[f.src,f.contentDocument?.body.dataset.ready,f.contentDocument?.querySelectorAll("tr").length]))']);
                error('detecdivui:BrowserTest','Missing %s row %d. Frames: %s',kind,index,info);
            end
            pause(.05); drawnow;
        end
    end
    function waitFor(condition)
        started = tic;
        while ~condition()
            assert(toc(started)<15,'Projects browser did not update.');
            pause(.05); drawnow;
        end
    end
end
