function pixels = readPythonAnnotationPlane(sidecar, provider, frame)
% Read a saved Python annotation plane for inspection, without changing its ROI.
validateattributes(frame,{'numeric'},{'scalar','finite','integer','positive'});
pixels = [];
root = h5info(sidecar);
masks = root.Groups(strcmp({root.Groups.Name},'/edited_masks'));
if isempty(masks), return; end
for group = reshape(masks.Groups,1,[])
    key = h5readatt(sidecar,group.Name,'provider_key');
    if ~strcmp(key,provider), continue; end
    dataset = sprintf('%u',frame);
    if any(strcmp({group.Datasets.Name},dataset))
        pixels = h5read(sidecar,[group.Name '/' dataset]).';
    end
    return;
end
end
