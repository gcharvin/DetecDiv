classdef ChatGPTProfile
    % Persist the ChatGPT credential set separately from API key preferences.
    methods (Static)
        function id = hostId()
            id = getpref('DetecDivUI','AssistantChatGPTHost','');
            if isempty(id)
                id = ['urn:uuid:' char(java.util.UUID.randomUUID())];
                setpref('DetecDivUI','AssistantChatGPTHost',id);
            end
        end
        function guard = lock()
            % A refresh token can rotate. Serialize changes across MATLAB processes.
            file = java.io.RandomAccessFile([detecdivui.ChatGPTProfile.path() '.lock'],'rw');
            try
                held = file.getChannel().tryLock();
                assert(~isempty(held));
            catch
                file.close();
                error('detecdivui:ChatGPTBusy','A ChatGPT account operation is already in progress. Try again shortly.');
            end
            guard = onCleanup(@()file.close());
        end
        function profile = read()
            profile = [];
            if ~ispc
                profile = detecdivui.ChatGPTProfile.sessionProfile();
                return;
            end
            file = detecdivui.ChatGPTProfile.path();
            if ~isfile(file), return; end
            try
                encrypted = java.nio.file.Files.readAllBytes(java.io.File(file).toPath());
                NET.addAssembly('System.Security');
                bytes = System.Security.Cryptography.ProtectedData.Unprotect( ...
                    NET.convertArray(typecast(encrypted,'uint8'),'System.Byte'),[], ...
                    System.Security.Cryptography.DataProtectionScope.CurrentUser);
                profile = jsondecode(native2unicode(uint8(bytes),'UTF-8'));
            catch
                error('detecdivui:ChatGPTCredentials','Detective could not read the protected ChatGPT account.');
            end
        end
        function write(profile)
            if ~ispc
                detecdivui.ChatGPTProfile.sessionProfile(profile);
                return;
            end
            try
                NET.addAssembly('System.Security');
                bytes = NET.convertArray(uint8(unicode2native(jsonencode(profile),'UTF-8')),'System.Byte');
                encrypted = System.Security.Cryptography.ProtectedData.Protect(bytes,[], ...
                    System.Security.Cryptography.DataProtectionScope.CurrentUser);
                target = java.io.File(detecdivui.ChatGPTProfile.path()).toPath();
                temporary = java.nio.file.Files.createTempFile(target.getParent(),'assistant-chatgpt-','.tmp', ...
                    javaArray('java.nio.file.attribute.FileAttribute',0));
                cleanup = onCleanup(@()java.nio.file.Files.deleteIfExists(temporary));
                java.nio.file.Files.write(temporary,typecast(uint8(encrypted),'int8'),javaArray('java.nio.file.OpenOption',0));
                options = javaArray('java.nio.file.CopyOption',2);
                options(1) = java.nio.file.StandardCopyOption.ATOMIC_MOVE;
                options(2) = java.nio.file.StandardCopyOption.REPLACE_EXISTING;
                java.nio.file.Files.move(temporary,target,options);
            catch
                error('detecdivui:ChatGPTCredentials','Detective could not save the protected ChatGPT account.');
            end
        end
        function now = timestamp()
            now = posixtime(datetime('now','TimeZone','UTC'));
        end
    end
    methods (Static,Access=private)
        function file = path()
            file = fullfile(prefdir,'detecdiv_assistant_chatgpt.bin');
        end
        function profile = sessionProfile(varargin)
            persistent current
            if nargin, current = varargin{1}; end
            profile = current;
        end
    end
end
