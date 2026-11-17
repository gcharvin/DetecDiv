# Local MATLAB bridge

The bridge lets a local client inspect a Detective viewer and navigate its
project hierarchy through the MATLAB Engine for Python. It connects to a named
shared session on the same machine.

Click **Connect to Codex** in the main toolbar or choose **File > Connect
to Codex**. Detective shares the MATLAB session and registers that viewer.
The toolbar shows the local MATLAB session name. **Connect to Detective Hub**
opens the existing Hub connection dialog. After connection it shows the
Hub account's display name when available.

Install the MATLAB Engine for Python corresponding to the installed MATLAB
release in a compatible Python environment. Configure the Detective-UI
worktree with `detecdiv_setup_path`. The connected viewer does not need a
base workspace variable.

```powershell
python tools/detecdiv_bridge.py list
python tools/detecdiv_bridge.py status
python tools/detecdiv_bridge.py catalog
python tools/detecdiv_bridge.py select 1 1 2
```

The indices in `select` are the project, FOV and ROI indices shown by the
Projects tables. Use ROI 0 for the FOV and FOV/ROI 0 for the project. If more
than one MATLAB session is shared, use `list` and pass `--session NAME`
before the command. In a session with several Detective windows, the most
recently connected viewer is used. Each command returns JSON. The client
requires an existing shared session and will not start MATLAB. The bridge
disconnects after each call and leaves the MATLAB process running.

Sharing enables local MATLAB Engine clients to access the MATLAB session and
its workspace. It does not sign in to Codex or create a cloud connection.

## Orientation for agents

- A project is a `shallow` object. It contains FOVs (`fov`), which refer to raw
  images and contain ROIs (`roi`). A ROI is a crop that can contain several
  cells. Its channels include intensity images and label layers.
- A mask is a labeled region in an image. A track connects observations
  across frames. Quantitative and lineage results can also live in ROI
  `dataseries` objects.
- A `pipeline` is an independent template. A `pipelineRun` records an
  execution against a project and its selected data. Use the run ID to
  distinguish executions of the same template.
- Start with `status` to resolve the active project and target. The response
  includes the displayed frame, available viewer layers, open classifiers,
  selected template or run, and cached project runs. Layer and frame
  information reflects the loaded view. The snapshot uses in-memory metadata.
- Use `catalog` for Assistant action IDs and workflow intents. Use
  `assist list_fovs` and `assist list_rois 2` to discover image targets in the
  active project. `assist show_fov 2` opens the full FOV, and
  `assist show_roi "2 / 7"` opens ROI 7 in FOV 2. Use the index or the name
  shown by the corresponding listing.
- `assist show_channel 1` displays only the first channel of the current image.
  A channel name works as well. `assist list_channels` lists the current
  display rows, and `assist list_channels 2` reads the raw channel names for
  FOV 2 without changing the view. Use `assist prepare_segmentation CHANNEL`
  to prepare a draft for the active project ROI.
  Segmentation preparation produces a draft and a dry-run report. The
  workflow intents list the roles and candidate packages used by the Pipeline
  planner. Choose those intents from **Process** in Detective.

The Assistant chat accepts requests such as “Show FOV 2,” “Open ROI 7 in FOV 2,”
“Show only channel 1,” “List processes,” and “Describe CellposeSAM.”
Remote providers can open a FOV or ROI and select its channel in one request.
Process queries read from the workflow and
module catalogues and also work through `assist list_processes` and
`assist describe_process cellposesam`. The chat sends a typed action with one
optional argument. Detective resolves the argument against the active view or
the local catalogue.

The embedded Assistant and the external bridge use `Viewer.agentState`,
`detecdivui.AgentActions` and `Viewer.runAssistantAction`. The embedded
provider receives only the context needed to choose among Assistant actions.
The workflow planner uses `IntentProfile` and `IntentPlanner`. Module inputs
and outputs are described by `pipelineNodeContract`. The execution entry point
is `runPipeline`. See [AGENTS.md](../AGENTS.md) for the repository architecture.
