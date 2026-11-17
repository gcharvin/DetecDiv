classdef AssistantChatGPT
    % Use ChatGPT plan authorization with the public Responses API.
    properties (Constant,Access=private)
        Issuer = 'https://auth.openai.com'
        Resource = 'https://api.openai.com/v1'
        PlanScope = 'chatgpt.tokens.use.direct'
    end
    methods (Static)
        function account = account()
            profile = detecdivui.ChatGPTProfile.read();
            account = struct('label','','signedIn',false,'enabled',false);
            if isempty(profile), return; end
            account.label = profile.label;
            account.signedIn = ~isempty(profile.idToken);
            account.enabled = ~isempty(profile.refreshToken) && any(strcmp(profile.scopes,detecdivui.AssistantChatGPT.PlanScope));
        end
        function signIn(keepWaiting)
            import detecdivui.AssistantChatGPT
            guard = detecdivui.ChatGPTProfile.lock();
            previous = detecdivui.ChatGPTProfile.read();
            callback = detecdivui.ChatGPTCallback();
            cleanup = onCleanup(@()delete(callback));
            client = 'dynamic_agent_client';
            if ~isempty(previous), client = previous.clientId; end
            parameters = struct('client_id',client,'ext_agent_host_id',detecdivui.ChatGPTProfile.hostId(), ...
                'response_type','code','redirect_uri',callback.RedirectURI,'resource',AssistantChatGPT.Resource, ...
                'scope','openid profile email offline_access resource.invoke chatgpt.tokens.use.direct', ...
                'state',callback.State,'nonce',callback.Nonce,'code_challenge',callback.Challenge,'code_challenge_method','S256');
            if isempty(previous)
                parameters.agent_name_hint = 'Detective-UI';
            else
                if ~isempty(previous.idToken), parameters.id_token_hint = previous.idToken; end
                if ~any(strcmp(previous.scopes,AssistantChatGPT.PlanScope)), parameters.prompt = 'consent'; end
            end
            try
                status = web([AssistantChatGPT.Issuer '/api/accounts/authorize?' ...
                    detecdivui.ChatGPTCallback.form(parameters)],'-browser');
                assert(status==0);
            catch
                error('detecdivui:ChatGPTBrowser','Detective could not open the browser for ChatGPT sign-in.');
            end
            verifier = callback.Verifier;
            params = callback.wait(keepWaiting);
            clear cleanup
            assert(~isfield(params,'error'),'detecdivui:ChatGPTConsent','ChatGPT sign-in or plan authorization was declined.');
            assert(isfield(params,'code') && ~isempty(params.code), ...
                'detecdivui:ChatGPTCallback','ChatGPT did not return an authorization code.');
            if isempty(previous)
                assert(isfield(params,'client_id') && ~strcmp(params.client_id,client) && ...
                    ~isempty(regexp(params.client_id,'^[a-zA-Z0-9_-]+$','once')), ...
                    'detecdivui:ChatGPTClient','ChatGPT did not return a valid client registration.');
                client = params.client_id;
            elseif isfield(params,'client_id')
                assert(strcmp(params.client_id,client),'detecdivui:ChatGPTClient','The ChatGPT client registration changed.');
            end
            grant = struct('grant_type','authorization_code','client_id',client,'code',params.code, ...
                'code_verifier',verifier,'redirect_uri',parameters.redirect_uri, ...
                'resource',AssistantChatGPT.Resource);
            token = AssistantChatGPT.token(grant);
            assert(isfield(token,'id_token'),'detecdivui:ChatGPTIdentity','ChatGPT did not return an ID token.');
            [status,body] = AssistantChatGPT.request('GET',[AssistantChatGPT.Issuer '/.well-known/jwks.json'],'',[]);
            assert(status==200,'detecdivui:ChatGPTIdentity','OpenAI identity verification keys are unavailable.');
            identity = AssistantChatGPT.validateIdentity(token.id_token,AssistantChatGPT.decode(body),client,parameters.nonce);
            if ~isempty(previous)
                assert(strcmp(identity.sub,previous.subject),'detecdivui:ChatGPTIdentity', ...
                    'Use the ChatGPT account associated with this registration.');
            end
            profile = struct('label','ChatGPT account','subject',identity.sub,'clientId',client, ...
                'idToken',token.id_token,'accessToken','','refreshToken','','expiresAt',0,'scopes',{{}});
            if isfield(identity,'email') && ischar(identity.email) && ...
                    isfield(identity,'email_verified') && isequal(identity.email_verified,true)
                profile.label = identity.email;
            end
            detecdivui.ChatGPTProfile.write(AssistantChatGPT.updateTokens(profile,token));
        end
        function message = signOut()
            import detecdivui.AssistantChatGPT
            guard = detecdivui.ChatGPTProfile.lock();
            profile = detecdivui.ChatGPTProfile.read();
            message = 'Signed out of ChatGPT.';
            if isempty(profile), return; end
            if ~isempty(profile.refreshToken)
                data = struct('token',profile.refreshToken,'token_type_hint','refresh_token','client_id',profile.clientId);
                try
                    status = AssistantChatGPT.request('POST',[AssistantChatGPT.Issuer '/api/accounts/oauth/revoke'],'',data);
                catch
                    status = 0;
                end
                if status~=200
                    message = 'Signed out locally. To revoke access, disconnect Detective-UI in ChatGPT settings.';
                end
            end
            detecdivui.ChatGPTProfile.write(AssistantChatGPT.clearTokens(profile));
        end
        function [labels,slugs] = models()
            import detecdivui.AssistantChatGPT
            [status,body,id] = AssistantChatGPT.request('GET',[AssistantChatGPT.Resource '/models'], ...
                AssistantChatGPT.accessToken(),[]);
            data = AssistantChatGPT.decode(body);
            if status~=200, AssistantChatGPT.fail(status,data,id); end
            assert(isfield(data,'models'),'detecdivui:ChatGPTModels','ChatGPT did not return its model catalogue.');
            models = data.models;
            if ~iscell(models), models = num2cell(models); end
            labels = {}; slugs = {};
            for item = reshape(models,1,[])
                model = item{1};
                if all(isfield(model,{'visibility','slug','display_name'})) && strcmp(model.visibility,'list') && ...
                        ischar(model.slug) && ~isempty(model.slug) && ischar(model.display_name) && ...
                        ~isempty(model.display_name) && ~any(strcmp(model.slug,slugs))
                    labels{end+1} = model.display_name; %#ok<AGROW>
                    slugs{end+1} = model.slug; %#ok<AGROW>
                end
            end
            labels = matlab.lang.makeUniqueStrings(labels);
        end
        function [message,prepared] = chat(prompt,model,budget,dispatch,send)
            if nargin<5, send = @detecdivui.AssistantChatGPT.inference; end
            exchange = @(payload)detecdivui.AssistantChatGPT.exchange(payload,budget.inputTokens,send);
            [message,prepared] = detecdivui.AssistantOpenAI.chat(prompt,model,'',budget,dispatch,exchange);
        end
        function result = streamResponse(body,id)
            % Completed items can appear only in the stream, especially tool calls.
            indices = [];
            items = {};
            for event = reshape(regexp(char(body),'(?:\r?\n){2}','split'),1,[])
                lines = regexp(event{1},'\r?\n','split');
                data = startsWith(lines,'data:');
                if ~any(data), continue; end
                frame = strjoin(regexprep(lines(data),'^data: ?',''),newline);
                if strcmp(frame,'[DONE]'), break; end
                reply = detecdivui.AssistantChatGPT.decode(frame);
                if ~isfield(reply,'type'), continue; end
                switch reply.type
                    case 'response.output_item.done'
                        index = reply.output_index;
                        position = find(indices==index,1);
                        if isempty(position)
                            indices(end+1) = index; %#ok<AGROW>
                            position = numel(indices);
                        end
                        items{position} = reply.item; %#ok<AGROW>
                    case 'response.completed'
                        result = reply.response;
                        if ~isempty(items)
                            [~,order] = sort(indices);
                            items = items(order);
                            if isfield(result,'output')
                                items = detecdivui.AssistantChatGPT.mergeOutput(items,result.output);
                            end
                            result.output = items;
                        end
                        return;
                    case 'response.incomplete'
                        error('detecdivui:ChatGPTStream','ChatGPT returned an incomplete response.');
                    case {'response.failed','error'}
                        if isfield(reply,'response'), reply = reply.response; end
                        detecdivui.AssistantChatGPT.fail(0,reply,id);
                end
            end
            error('detecdivui:ChatGPTStream','The ChatGPT response ended before completion. Try again.');
        end
        function identity = validateIdentity(token,jwks,client,nonce)
            try
                parts = split(string(token),'.');
                assert(numel(parts)==3 && all(strlength(parts)>0));
                base64 = java.util.Base64.getUrlDecoder();
                header = detecdivui.AssistantChatGPT.jwtPart(base64,parts(1));
                assert(strcmp(header.alg,'RS256') && ischar(header.kid));
                keys = jwks.keys;
                if ~iscell(keys), keys = num2cell(keys); end
                matches = cellfun(@(key)isfield(key,'kid') && strcmp(key.kid,header.kid),keys);
                assert(nnz(matches)==1);
                key = keys{matches};
                assert(strcmp(key.kty,'RSA') && (~isfield(key,'use') || strcmp(key.use,'sig')));
                modulus = java.math.BigInteger(1,base64.decode(key.n));
                exponent = java.math.BigInteger(1,base64.decode(key.e));
                keySpec = java.security.spec.RSAPublicKeySpec(modulus,exponent);
                signature = java.security.Signature.getInstance('SHA256withRSA');
                signature.initVerify(java.security.KeyFactory.getInstance('RSA').generatePublic(keySpec));
                signature.update(int8(char(join(parts(1:2),'.'))));
                assert(signature.verify(base64.decode(char(parts(3)))));
                identity = detecdivui.AssistantChatGPT.jwtPart(base64,parts(2));
                assert(strcmp(identity.iss,detecdivui.AssistantChatGPT.Issuer) && ...
                    any(strcmp(identity.aud,client)) && strcmp(identity.nonce,nonce) && ...
                    isnumeric(identity.exp) && isscalar(identity.exp) && isfinite(identity.exp) && ...
                    identity.exp>detecdivui.ChatGPTProfile.timestamp() && ischar(identity.sub) && ~isempty(identity.sub));
                if isfield(identity,'azp') || (~ischar(identity.aud) && numel(identity.aud)>1)
                    assert(strcmp(identity.azp,client));
                end
            catch
                error('detecdivui:ChatGPTIdentity','Detective could not verify the ChatGPT account identity.');
            end
        end
    end
    methods (Static,Hidden)
        function request = requestMessage(method,token,payload,accept)
            import matlab.net.http.*
            import matlab.net.http.field.ContentTypeField
            headers = [HeaderField('Accept',accept) HeaderField('Accept-Encoding','identity')];
            if ~isempty(token), headers(end+1) = HeaderField('Authorization',['Bearer ' token]); end
            body = [];
            if ~isempty(payload)
                if isempty(token)
                    headers(end+1) = ContentTypeField('application/x-www-form-urlencoded');
                    encoded = detecdivui.ChatGPTCallback.form(payload);
                else
                    headers(end+1) = ContentTypeField('application/json');
                    encoded = jsonencode(payload);
                end
                % These bytes are already encoded for the declared MIME type.
                body = MessageBody();
                body.Payload = unicode2native(encoded,'UTF-8');
            end
            request = RequestMessage(method,headers,body);
        end
    end
    methods (Static,Access=private)
        function items = mergeOutput(items,terminal)
            if ~iscell(terminal), terminal = num2cell(terminal); end
            for cellItem = reshape(terminal,1,[])
                item = cellItem{1};
                matches = false(size(items));
                if isfield(item,'id')
                    matches = cellfun(@(done)isfield(done,'id') && strcmp(done.id,item.id),items);
                end
                if any(matches)
                    % Keep the completed item from the stream and any extra terminal fields.
                    index = find(matches,1);
                    for name = reshape(fieldnames(item),1,[])
                        field = name{1};
                        if ~isfield(items{index},field), items{index}.(field) = item.(field); end
                    end
                else
                    items{end+1} = item; %#ok<AGROW>
                end
            end
        end
        function value = jwtPart(decoder,part)
            bytes = typecast(decoder.decode(char(part)),'uint8');
            value = jsondecode(native2unicode(reshape(bytes,1,[]),'UTF-8'));
        end
        function token = accessToken()
            import detecdivui.AssistantChatGPT
            profile = AssistantChatGPT.enabledProfile();
            if profile.expiresAt>detecdivui.ChatGPTProfile.timestamp()+120
                token = profile.accessToken;
                return;
            end
            guard = detecdivui.ChatGPTProfile.lock();
            profile = AssistantChatGPT.enabledProfile();
            if profile.expiresAt<=detecdivui.ChatGPTProfile.timestamp()+120
                grant = struct('grant_type','refresh_token','client_id',profile.clientId, ...
                    'refresh_token',profile.refreshToken,'resource',AssistantChatGPT.Resource);
                try
                    reply = AssistantChatGPT.token(grant);
                catch err
                    if strcmp(err.identifier,'detecdivui:ChatGPTRefresh')
                        detecdivui.ChatGPTProfile.write(AssistantChatGPT.clearTokens(profile));
                    end
                    rethrow(err);
                end
                detecdivui.ChatGPTProfile.write(AssistantChatGPT.updateTokens(profile,reply));
                profile = AssistantChatGPT.enabledProfile();
            end
            token = profile.accessToken;
        end
        function profile = enabledProfile()
            profile = detecdivui.ChatGPTProfile.read();
            assert(~isempty(profile) && ~isempty(profile.idToken),'detecdivui:ChatGPTSignIn', ...
                'Use Continue with ChatGPT in Assistant Settings.');
            assert(any(strcmp(profile.scopes,detecdivui.AssistantChatGPT.PlanScope)) && ...
                ~isempty(profile.refreshToken) && ~isempty(profile.accessToken),'detecdivui:ChatGPTConsent', ...
                'Authorize use of your ChatGPT plan in Assistant Settings.');
        end
        function profile = updateTokens(profile,reply)
            if isfield(reply,'scope') && ischar(reply.scope), profile.scopes = strsplit(strtrim(reply.scope)); end
            if ~any(strcmp(profile.scopes,detecdivui.AssistantChatGPT.PlanScope))
                profile.accessToken = ''; profile.refreshToken = ''; profile.expiresAt = 0;
                return;
            end
            assert(all(isfield(reply,{'access_token','expires_in','token_type'})) && ...
                ischar(reply.access_token) && ~isempty(reply.access_token) && strcmpi(reply.token_type,'Bearer') && ...
                isnumeric(reply.expires_in) && isscalar(reply.expires_in) && isfinite(reply.expires_in) && ...
                reply.expires_in>0,'detecdivui:ChatGPTToken','OpenAI returned an incomplete ChatGPT token set.');
            if isfield(reply,'refresh_token'), profile.refreshToken = reply.refresh_token; end
            assert(ischar(profile.refreshToken) && ~isempty(profile.refreshToken), ...
                'detecdivui:ChatGPTToken','OpenAI did not return a renewable ChatGPT session.');
            profile.accessToken = reply.access_token;
            profile.expiresAt = detecdivui.ChatGPTProfile.timestamp()+reply.expires_in;
        end
        function profile = clearTokens(profile)
            profile.idToken = ''; profile.accessToken = ''; profile.refreshToken = ''; profile.expiresAt = 0;
        end
        function data = token(grant)
            import detecdivui.AssistantChatGPT
            [status,body,id] = AssistantChatGPT.request('POST',[AssistantChatGPT.Issuer '/api/accounts/oauth/token'],'',grant);
            data = AssistantChatGPT.decode(body);
            if status==200, return; end
            if isfield(data,'error') && ischar(data.error)
                if strcmp(grant.grant_type,'refresh_token') && ...
                        any(strcmp(data.error,{'invalid_grant','invalid_refresh_token','token_expired', ...
                            'refresh_token_expired','refresh_token_invalidated','refresh_token_reused'}))
                    error('detecdivui:ChatGPTRefresh','Your ChatGPT session expired. Reconnect in Assistant Settings.');
                end
                if strcmp(data.error,'invalid_grant')
                    error('detecdivui:ChatGPTGrant','OpenAI rejected the authorization code. Use Continue with ChatGPT to get a new code.');
                end
            end
            AssistantChatGPT.fail(status,data,id);
        end
        function result = exchange(payload,inputBudget,send)
            payload = rmfield(payload,'max_output_tokens');
            payload.stream = true;
            if isfield(payload,'tools')
                payload.tools = {struct('type','namespace','name','detective_ui', ...
                    'description','Inspect and operate the current Detective view.','tools',{payload.tools})};
                payload.instructions = [payload.instructions ' Keep the final reply concise.'];
            end
            assert(numel(unicode2native(jsonencode(payload),'UTF-8'))<=inputBudget, ...
                'detecdivui:AssistantInputLimit','The request reached the input budget. Shorten it or increase the budget in Settings.');
            result = send(payload);
        end
        function result = inference(payload)
            import detecdivui.AssistantChatGPT
            [status,body,id] = AssistantChatGPT.request('POST',[AssistantChatGPT.Resource '/responses'], ...
                AssistantChatGPT.accessToken(),payload,'text/event-stream');
            if status~=200, AssistantChatGPT.fail(status,AssistantChatGPT.decode(body),id); end
            result = AssistantChatGPT.streamResponse(body,id);
        end
        function [status,data,id] = request(method,url,token,payload,accept)
            import matlab.net.http.*
            if nargin<5, accept = 'application/json'; end
            request = detecdivui.AssistantChatGPT.requestMessage(method,token,payload,accept);
            consumer = matlab.net.http.io.StringConsumer(Charset='UTF-8');
            options = HTTPOptions(MaxRedirects=0,ConnectTimeout=12,ResponseTimeout=75,DataTimeout=75);
            try
                response = request.send(matlab.net.URI(url),options,consumer);
            catch
                endpoint = matlab.net.URI(url);
                error('detecdivui:ChatGPTNetwork','The ChatGPT request to %s failed before a response was received. Try again.', ...
                    endpoint.EncodedPath);
            end
            status = double(response.StatusCode);
            data = response.Body.Data;
            if isa(data,'uint8'), data = native2unicode(data(:)','UTF-8'); end
            ids = response.getFields('x-request-id');
            id = '';
            if isscalar(ids), id = char(ids.Value); end
        end
        function data = decode(body)
            data = struct();
            try
                decoded = body;
                if ischar(body) || isstring(body), decoded = jsondecode(body); end
                if isstruct(decoded) && isscalar(decoded), data = decoded; end
            catch
                % Admission errors may have a non-JSON body.
            end
        end
        function fail(status,data,id)
            code = '';
            if isfield(data,'error') && isstruct(data.error), data = data.error; end
            if isfield(data,'code') && ischar(data.code), code = data.code; end
            suffix = '';
            if ~isempty(regexp(id,'^[a-zA-Z0-9_-]{1,128}$','once')), suffix = [' Request ID: ' id '.']; end
            switch code
                case 'subscription_sharing_usage_limit_exceeded'
                    message = 'The ChatGPT usage limit was reached. Check https://chatgpt.com/settings/usage.';
                case 'subscription_sharing_user_not_eligible'
                    message = 'This ChatGPT account or workspace is ineligible to share plan usage.';
                case {'subscription_sharing_unsupported_capability','model_not_found'}
                    message = 'ChatGPT rejected the selected model or a requested capability. Check the model in Assistant Settings.';
                case {'subscription_sharing_invalid_user','chatpass_v2_scope_not_authorized','chatpass_v2_invalid_authorization_context'}
                    message = 'ChatGPT did not authorize the request. Check the selected account and plan permission.';
                case {'subscription_sharing_usage_unavailable','subscription_sharing_user_unavailable'}
                    message = 'ChatGPT plan usage is temporarily unavailable. Try again later.';
                otherwise
                    if status==401
                        message = 'ChatGPT did not accept this session. Reconnect in Assistant Settings.';
                    elseif status==403
                        message = 'OpenAI denied ChatGPT plan usage for this connection (HTTP 403).';
                    elseif status>0
                        message = sprintf('OpenAI rejected the ChatGPT request (HTTP %d).',status);
                    else
                        message = 'The ChatGPT response failed.';
                    end
            end
            error('detecdivui:ChatGPTRequest','%s%s',message,suffix);
        end
    end
end
