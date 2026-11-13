function text = detecdiv_agent_bridge_json(varargin)
% Encode inside MATLAB so struct arrays can cross the engine boundary.
text = jsonencode(detecdiv_agent_bridge(varargin{:}));
end
