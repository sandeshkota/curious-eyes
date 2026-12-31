# Fixed regression data
These five JSON files describe the original four-level test world, independent
of the player's editable registry. The example and the five synthetic PNG
textures are also frozen here. Texture sizes intentionally match the original
Garden assets; the images themselves are only placeholders used by automated
tests, not production artwork.

Never change this fixture set when adding, moving, disabling or deleting
production levels. Update it only when intentionally revising regression
expectations. The test runner copies its files into a temporary Godot project,
not the real game. This directory is ignored by Godot and also inside the
editor-only export exclusion.
