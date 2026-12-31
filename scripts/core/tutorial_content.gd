extends Resource

@export var practice_level: Dictionary = {}
# Explicit export dependencies for the path-based sprite/background properties.
@export var artwork: Array[Texture2D] = []
@export_multiline var welcome_message: String = "Find the objects shown in the tray. Tap the %s in the picture."
@export_multiline var search_message: String = "Great work! Now find the %s."
@export_multiline var hint_message: String = "Need help? Tap the light bulb for a clue, or keep searching."
@export_multiline var zoom_message: String = "Pinch or use the mouse wheel to zoom. Drag to look around."
@export_multiline var miss_message: String = "That's okay! Look for the %s in the picture."
@export_multiline var completion_message: String = "Wonderful! You found every object. You're ready to explore."
