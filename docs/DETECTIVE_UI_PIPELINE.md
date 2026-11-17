# Pipeline: compact control, shared run settings

The Pipeline tab places the catalogue and run history at the top left and the graph at the top right. Run, Module, Checks and Monitor use the full width below them.

## Compact widget

- The Pipelines table lists definitions linked to the project alongside open and recent definitions. **Current view** means at least one recorded run covers the displayed FOV or ROI; **Project** means the pipeline is linked to the project. Choosing a definition displays its graph and the project runs associated with it. The run table disappears if there are none.
- Each run row shows its identifier, last update (or creation date if no update was recorded), and outcome. Selecting a row displays the graph captured for that run together with its recorded results and checks. It does not replace or edit the current template.
- If a linked definition is unavailable, its latest available snapshot opens as an editable draft without a save destination. An existing configured project workflow remains available. Opening an existing project does not generate a default pipeline solely because it has no open template.
- Use Pipeline copies the selected run to a separate draft, applying its effective overrides and keeping its selection and execution settings. It leaves the saved run and its source paths intact.
- In a draft, the coloured checkboxes on the graph include or exclude steps. Clicking a module opens its parameters in the Module tab. In a saved run, the graph is read-only and clicking a step selects its outcome in the Run tab.
- Graph arrows use actual source/target IDs and ports. Solid links show declared execution flow; dashed links show symbolic resource bindings from the shared module contracts and stored binding values, including references that are not duplicated in the declared execution edges. Adjacent downstream modules connect from bottom to top; skip links, branches, backward links and self-loops use separate side routes. Overlapping vertical spans never share a side trunk. Clicking a link highlights its route/endpoints and shows the exact source-port → target-port in the status bar. Missing or ambiguous module references are reported rather than connected to a guessed module. Derived binding links remain view metadata: drawing never changes stored nodes/edges, resolves runtime values or invents a sequential chain.
- A lightweight timer follows in-memory run statuses. Opening a project and choosing Refresh / Pipeline > Refresh Project Runs discover run.json files one level below its pipeline folder through pipelineRunLoad and preserve already loaded run handles. The widget's Refresh button also reviews the selected run through pipelineRunReview. The inline Run and Checks tabs show the summary, step outcomes and issues. Details opens the full inspector.
- Image remains central. Pipeline and Display retain native docking and existing saved layouts.

Recreate the viewer after this structural layout change. Named callback rebinding preserves supported live links, but does not promise arbitrary hot replacement of native controls or layouts. The earlier empty-tab recovery remains a compatibility concern for already-created tabbed widgets, rather than a reason to keep nested tabs in the new interface.

## Open and recent pipelines

Single-clicking an open or recent pipeline activates its draft or loads its source file. The table context menu offers Copy Pipeline Path. Recent hides paths already listed under Open or Linked to Project while preserving the saved recent history. Reopening a path reuses its current handle and session draft. Selecting a definition keeps the current project and FOV.

Recent history reuses `prefdir/recentPipelines.mat` with the classic `RecentPipelines` string-array variable and also reads the existing recent-pipeline preference for the default store. Successful explicit opening, reuse or saving updates the MRU list; Clear Recent Pipelines in the table context menu clears history without closing open templates. At startup the list is metadata only: no recent pipeline is automatically opened, and referenced files/drives are not probed. A failed explicit open keeps the active pipeline/draft and retains its unavailable history entry.

Use `detecdiv_ui(...,'RecentPipelinesFile','')` for isolated in-memory history, or supply a temporary MAT path for persistence tests. These injected stores do not read or write the shared legacy preference.

## Independent pipeline design and Process menu

New Pipeline creates a definition in the Pipeline tab. Edit Pipeline opens its Module tab. Right-click a block to select or replace it. Right-click empty graph space to add a module from the installed catalogue. New modules start without connections. Replacement preserves the block ID, position, enabled state and existing connections. Checks reports connections that need to be reconsidered after replacement. Save writes the edited definition explicitly, including for definitions created without an open project.

Process exposes Define ROIs, Segment Cells, Track Cells, Measure Signals, Analyze Cavity Trajectory and Plan Workflow. The scientific intents open the shared planner with that goal already selected. They inspect project state and show proposed additions/reuse in Pipeline; they do not imply that processing has started. Define ROIs opens the existing contextual assistant on the main image.

## Run Settings

Run has the shared RunSetup controls for run ID, source, FOV/ROI/frames, resume policy, output policy, execution device, destination, and description. New Run starts a draft. Save Run records the configuration; Run validates and submits it through the shared local MATLAB or Hub launcher. Local WSL uses the local MATLAB launcher and sets the Python backend to WSL. Checks shows validation and dry-run messages, or the saved run's reported issues.

Monitor opens on submission and shows the console, latest progress message and final status. Local output arrives from the MATLAB worker. Hub runs use background status polling and follow the shared run log when available. The run selector keeps the consoles of runs launched from this viewer separate.

Module contains Parameter Bindings and Run Parameters. Static opens typed parameters with Apply and Cancel. Run history shows the saved graph. Use Pipeline brings a run snapshot into an editable draft.

Parameter kind and value scope are separate concepts. Static parameters configure a module; bindings name the resources it consumes or produces. A binding can belong to the Pipeline definition or, where `pipelineParamScope` allows it, be overridden for This Run. The native bindings table shows Input/Output, resource, exact stored value and scope; a run override is marked `This Run *`. Apply updates the selected scope, while Reset removes that run override. Applying a Pipeline value creates a protected working definition and removes the superseded override for that parameter, preserving unrelated settings and overrides.

Bindings keep symbolic values such as `@resource:segmentation:segment_cells`, `@load.channels` and dataseries-variable suffixes intact. Compatible module-output choices come from `pipelineNodeContract` metadata; displayed labels are converted through the existing `pipelineSymbolicBindingFromLabel` helper. Browsing/editing does not resolve them to execution-time channel names or load source images/models. `pipelinePhysicalResourceOutputName` supplies the shared physical-name convention for choice labels; it does not replace the stored symbolic reference. Supported binding edits are the scalar and choice values shown by the native controls.

Static Parameters opens `StaticParameterDialog` for contract-declared module settings. Booleans, finite numbers, text and legacy choice cells receive native typed controls; existing numeric matrices use an editable table, and empty numeric arrays accept numeric JSON without evaluating MATLAB expressions. Structured values and integers outside exact editable-double precision remain unchanged and readonly, and stay in the pipeline definition. Opening, changing controls or cancelling does not change the source pipeline. Apply validates types, then transfers only changed static keys into the working definition. The reply checks the original project, pipeline handle, definition revision and node signature; a stale dialog stays open with an actionable status instead of editing a different definition. Saving JSON remains explicit.

Other basic run parameters remain editable in Run Parameters according to `pipelineParamScope`. Module replacement retains run settings and unrelated overrides. Changing a template parameter supersedes the override for that parameter. Run snapshots retain their exact node IDs and values. Backend validation checks the resulting draft. Basic edits/reset retain their original type checks.

Define ROIs on an ROI definition step opens the ROIs assistant on the main image. It edits a working template definition; Use in Run does not generate/extract project data. The original workspace template remains unchanged until an explicit template Save. Refresh Workspace does not replace the active working definition with an older alias pointing at the same template folder.

ROI replies check the active project, pipeline draft, module definition and target FOV. Accepted ROI settings update the run overrides that would otherwise shadow the new frame, channel or FOV values.

## Persistence and boundaries

Save Run reuses pipelineRunNew/pipelineRunSave and saves the lightweight project inventory so reopening its JSON restores the run reference. This metadata save does not write or clear ROI pixels. A new saved configuration has status new, exact selectedNodes/overrides and a pipelineSpec snapshot; live project/FOV/ROI handles and pixels are excluded. Saving the same unexecuted run updates that run instead of duplicating it. Use New Run or Use Pipeline to create a new configuration from the selected run. Existing folders/IDs are protected when creating another run.

Template Save remains separate from run Save. Drafts/settings are retained per project/template for the viewer session; closing a project forgets them. Runtime templates remain independent of shallow and pipelineRun remains project-linked history. No engine, model runtime or worker changes are included here.

## Scripted use and checks

```matlab
viewer.Pipeline.addTemplate(pipeObj);
viewer.Pipeline.newRun();
viewer.Pipeline.openSettings('Steps');
viewer.openROITool();

detecdivui.separationTest();
detecdivui.runDraftTest();
detecdivui.pipelineSettingsTest();
detecdivui.newRunTest();
detecdivui.projectRunsTest();
detecdivui.pipelineGraphTest();
detecdivui.moduleEditingTest();
detecdivui.pipelineImageContextTest();
detecdivui.pipelineTabTest();
detecdivui.recentPipelinesTest();
detecdivui.pipelineLibraryTest();
detecdivui.pipelineBindingsTest();
detecdivui.staticParameterDialogTest();
detecdivui.pipelineBindingUITest();
detecdivui.progressTest();
detecdivui.dockingTest();
```

Tests cover native controls/shapes, native run settings round-trip and ROI definition on the main image, run identity, untouched source pixels/template, metadata-only project saving, status following and pattern preview isolation. They use temporary TIFF/JSON data; no real inference or Hub job is launched. See DETECTIVE_UI_ROIS.md and DETECTIVE_UI_PROGRESS.md.

pipelineGraphTest additionally checks actual line/arrow endpoints against the source and target block boundaries, shuffled edge storage, overlapping branches, backward/self/parallel links, resource-link styles, port inspection, stale clicks, missing references and container resizing without a redraw. The renderer preserves stored node order and links; layout and highlighted routes are view state only.

The binding/static regression entry points check the distinction between kind and scope, exact symbolic references and ports, derived links without topology mutation, typed staged values and their original classes, Apply/Cancel, protected source definitions and stale-dialog rejection.
