function result = detecdiv_agent_bridge(viewerName,action,varargin)
% Access a live viewer through its existing navigation callbacks.
validateattributes(viewerName,{'char','string'},{'scalartext'});
viewerName = char(viewerName);
if strcmp(viewerName,'connected')
    assert(isappdata(0,'DetecDivCodexViewer'),'Detective:BridgeViewer', ...
        'Choose File > Connect to Codex in the Detective viewer.');
    viewer = getappdata(0,'DetecDivCodexViewer');
else
    assert(isvarname(viewerName),'Detective:BridgeViewer','Invalid workspace variable name.');
    assert(evalin('base',sprintf('exist(''%s'',''var'')',viewerName)) == 1, ...
        'Detective:BridgeViewer','Viewer variable does not exist.');
    viewer = evalin('base',viewerName);
end
assert(isa(viewer,'detecdivui.Viewer') && isscalar(viewer) && isvalid(viewer), ...
    'Detective:BridgeViewer','The variable must contain a live Detective viewer.');
switch char(action)
    case 'status'
        result = viewer.agentState();
    case 'catalog'
        result = detecdivui.AgentActions.catalog();
    case 'assist'
        assert(numel(varargin)==1,'Detective:BridgeArguments','Expected one assistant action ID.');
        result = viewer.runAssistantAction(varargin{1});
    case 'select'
        assert(numel(varargin)==3,'Detective:BridgeArguments','Expected project, FOV and ROI indices.');
        indices = [varargin{:}];
        validateattributes(indices,{'numeric'},{'vector','numel',3,'integer','nonnegative','finite'});
        assert(indices(1)>0,'Detective:BridgeSelection','Expected a positive project index.');
        tree = findall(viewer.widgetFigure('Projects'),'Tag','projects-tree');
        nodes = findall(tree,'Type','uitreenode');
        selected = [];
        for k = 1:numel(nodes)
            data = nodes(k).UserData;
            if isstruct(data) && all(isfield(data,{'project','fov','roi'})) && ...
                    isequal([data.project data.fov data.roi],indices)
                selected = nodes(k); break;
            end
        end
        assert(~isempty(selected),'Detective:BridgeSelection','Project, FOV or ROI is unavailable.');
        tree.SelectedNodes = selected;
        detecdivui.Callback.call(tree.SelectionChangedFcn,tree,[]);
        result = viewer.agentState();
    otherwise
        error('Detective:BridgeAction','Unknown bridge action.');
end
end
