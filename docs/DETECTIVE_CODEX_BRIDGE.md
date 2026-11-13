# Local MATLAB bridge

The bridge lets a local client inspect a Detective viewer and navigate its
project tree through the MATLAB Engine for Python. It connects to a named
shared session on the same machine.

Click **Connect to Codex** in the image toolbar or choose **File > Connect
to Codex**. Detective shares the MATLAB session and registers that viewer.
The session name appears in the status bar and in the button tooltip.

Install the MATLAB Engine for Python corresponding to the installed MATLAB
release in a compatible Python environment. Configure the Detective-UI
worktree with `detecdiv_setup_path`. The connected viewer does not need a
base workspace variable.

```powershell
python tools/detecdiv_bridge.py list
python tools/detecdiv_bridge.py status
python tools/detecdiv_bridge.py select 1 1 2
```

The indices in `select` are the project, FOV and ROI indices shown by the
project tree. Use ROI 0 for the FOV and FOV/ROI 0 for the project. If more
than one MATLAB session is shared, use `list` and pass `--session NAME`
before the command. In a session with several Detective windows, the most
recently connected viewer is used. Each command returns JSON. The client
requires an existing shared session and will not start MATLAB. The bridge
disconnects after each call and leaves the MATLAB process running.

Sharing enables local MATLAB Engine clients to access the MATLAB session and
its workspace. It does not sign in to Codex or create a cloud connection.

This first bridge exposes status and navigation. It does not automatically
configure a Codex MCP server. A local Codex agent with shell access can call
the CLI directly.
