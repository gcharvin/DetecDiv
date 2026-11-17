function rois = pipelineResolveRoiTargets(project,targets)
% Resolve exact [FOV index, ROI index] pairs against the project's roster.
    validateattributes(targets,{'numeric'},{'2d','ncols',2,'nonempty','integer','positive','finite'});
    assert(size(unique(targets,'rows'),1)==size(targets,1),'DetecDiv:PipelineRoiTargets','An ROI was selected twice.');
    assert(~isempty(project) && all(targets(:,1)<=numel(project.fov)), ...
        'DetecDiv:PipelineRoiTargets','A selected FOV is unavailable.');
    rois = [];
    for k = 1:size(targets,1)
        fovIndex = targets(k,1);
        roiIndex = targets(k,2);
        candidates = project.fov(fovIndex).roi;
        assert(roiIndex<=numel(candidates),'DetecDiv:PipelineRoiTargets', ...
            'ROI %d in FOV %d is unavailable.',roiIndex,fovIndex);
        item = candidates(roiIndex);
        assert(isvalid(item) && (strlength(string(item.id))>0 || ~isempty(item.value) || ~isempty(item.image)), ...
            'DetecDiv:PipelineRoiTargets','ROI %d in FOV %d is unavailable.',roiIndex,fovIndex);
        if isempty(rois), rois = item; else, rois(end+1) = item; end %#ok<AGROW>
    end
end
