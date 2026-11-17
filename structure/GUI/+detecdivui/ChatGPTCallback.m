classdef ChatGPTCallback < handle
    % Receive a single state-validated OAuth redirect on the loopback interface.
    properties (SetAccess=private)
        RedirectURI
        State
        Nonce
        Verifier
        Challenge
    end
    properties (Access=private)
        Listener
    end
    methods
        function obj = ChatGPTCallback()
            random = java.security.SecureRandom();
            encoder = java.util.Base64.getUrlEncoder().withoutPadding();
            obj.State = char(encoder.encodeToString(random.generateSeed(32)));
            obj.Nonce = char(encoder.encodeToString(random.generateSeed(32)));
            obj.Verifier = char(encoder.encodeToString(random.generateSeed(32)));
            hash = java.security.MessageDigest.getInstance('SHA-256');
            obj.Challenge = char(encoder.encodeToString(hash.digest(int8(obj.Verifier))));
            obj.Listener = java.net.ServerSocket();
            obj.Listener.bind(java.net.InetSocketAddress('127.0.0.1',0),5);
            obj.Listener.setSoTimeout(200);
            obj.RedirectURI = sprintf('http://127.0.0.1:%d/auth/callback',obj.Listener.getLocalPort());
        end
        function params = wait(obj,keepWaiting)
            deadline = tic;
            while toc(deadline)<180
                drawnow;
                assert(keepWaiting(),'detecdivui:ChatGPTCancelled','ChatGPT sign-in was cancelled.');
                try
                    socket = obj.Listener.accept();
                catch err
                    if contains(err.message,'SocketTimeoutException'), continue; end
                    rethrow(err);
                end
                params = obj.receive(socket);
                if ~isempty(params), return; end
            end
            error('detecdivui:ChatGPTTimeout','ChatGPT sign-in timed out. Open the browser again to retry.');
        end
        function delete(obj)
            if ~isempty(obj.Listener), obj.Listener.close(); end
        end
    end
    methods (Static)
        function value = form(fields)
            names = fieldnames(fields);
            parts = cell(size(names));
            for index = 1:numel(names)
                name = names{index};
                value = char(java.net.URLEncoder.encode(fields.(name),'UTF-8'));
                parts{index} = [name '=' value];
            end
            value = strjoin(parts,'&');
        end
    end
    methods (Access=private)
        function params = receive(obj,socket)
            cleanup = onCleanup(@()socket.close());
            params = [];
            try
                socket.setSoTimeout(300);
                stream = java.io.BufferedInputStream(socket.getInputStream());
                head = char(zeros(1,16384));
                started = tic;
                for index = 1:numel(head)
                    next = stream.read();
                    if next<0 || toc(started)>1, return; end
                    head(index) = char(next);
                    if index>=4 && strcmp(head(index-3:index),sprintf('\r\n\r\n')), break; end
                end
                line = regexp(head(1:index),'^GET /auth/callback\?([^\s]+) HTTP/1\.[01]\r\n','tokens','once');
                if ~isempty(line)
                    query = struct();
                    allowed = {'code','client_id','state','error'};
                    for pair = split(string(line{1}),'&')'
                        tokens = regexp(char(pair),'^([^=]+)=(.*)$','tokens','once');
                        if isempty(tokens) || ~any(strcmp(tokens{1},allowed)), continue; end
                        name = tokens{1};
                        if isfield(query,name), return; end
                        query.(name) = char(java.net.URLDecoder.decode(tokens{2},'UTF-8'));
                    end
                    if isfield(query,'state') && strcmp(query.state,obj.State), params = query; end
                end
                if isempty(params)
                    status = '400 Bad Request';
                    message = 'This redirect did not match the sign-in request.';
                else
                    status = '200 OK';
                    message = 'Return to Detective-UI to finish signing in.';
                end
                response = sprintf(['HTTP/1.1 %s\r\nContent-Type: text/plain; charset=UTF-8\r\n' ...
                    'Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Length: %d\r\n' ...
                    'Connection: close\r\n\r\n%s'],status,numel(message),message);
                reply = socket.getOutputStream();
                reply.write(int8(response),0,numel(response));
                reply.flush();
            catch
                % Incomplete requests and closed browser sockets can be ignored.
            end
        end
    end
end
