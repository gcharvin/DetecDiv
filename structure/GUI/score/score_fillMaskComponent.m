function [filled, changed] = score_fillMaskComponent(mask, label, x, y)
%SCORE_FILLMASKCOMPONENT Fill holes only in the component at the clicked pixel.
component = false(size(mask));
components = bwconncomp(mask == label, 8);
clicked = sub2ind(size(mask), y, x);
index = find(cellfun(@(pixels)any(pixels == clicked),components.PixelIdxList),1);
if ~isempty(index)
    component(components.PixelIdxList{index}) = true;
end
filled = imfill(component,'holes');
changed = any(filled & ~component,'all');
end
