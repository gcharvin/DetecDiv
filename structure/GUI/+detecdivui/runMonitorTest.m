function runMonitorTest()
%RUNMONITORTEST Console routing, progress and terminal status for interleaved runs.
figure = uifigure('Visible','off');
tabs = uitabgroup(figure);
runTab = uitab(tabs,'Title','Run');
monitor = detecdivui.RunMonitor(tabs);
cleanup = onCleanup(@()closeFixture(monitor,figure));
local = monitor.begin('Project A',struct('runId','local_sample'),'local');
assert(tabs.SelectedTab == monitor.Tab);
monitor.queued(local);
monitor.localEvent(local,struct('kind','console','text','first worker message'));
monitor.localEvent(local,struct('kind','progress','data',struct('value',.25,'message','Extracting')));
console = findall(monitor.Tab,'Tag','pipeline-monitor-console');
status = findall(monitor.Tab,'Tag','pipeline-monitor-status');
assert(contains(status.Text,'25%') && contains(status.Text,'Extracting'));

hub = monitor.begin('Project B',struct('runId','hub_sample'),'hub');
published = {};
callback = @recordStatus;
job = struct('status','running','progress_value',50,'stdout','first Hub message');
monitor.hubEvent(struct('ok',true,'data',job),hub,callback);
assert(contains(status.Text,'50%') && any(contains(string(console.Value),'first Hub message')));
assert(~any(contains(string(console.Value),'first worker message')));
monitor.localEvent(local,struct('kind','console','text','second worker message'));
job.status = 'done'; job.result_json = struct('stderr','terminal detail');
monitor.hubEvent(struct('ok',true,'data',job),hub,callback);
assert(isequal(published,{'running','done'}) && contains(status.Text,'100%'));
assert(any(contains(string(console.Value),'terminal detail')));

tabs.SelectedTab = runTab;
monitor.finish(local,'failed','local failure detail');
assert(tabs.SelectedTab == runTab);
picker = findall(monitor.Tab,'Tag','pipeline-monitor-runs');
picker.Value = local; picker.ValueChangedFcn(picker,[]);
assert(contains(status.Text,'failed') && any(contains(string(console.Value),'second worker message')));
assert(any(contains(string(console.Value),'local failure detail')));
disp('Run monitor test passed: local events, Hub status, terminal logs and per-run console isolation.');

    function recordStatus(state)
        published{end+1} = state;
    end
end

function closeFixture(monitor,figure)
delete(monitor);
delete(figure);
end
