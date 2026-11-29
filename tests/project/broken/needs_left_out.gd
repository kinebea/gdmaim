extends RefCounted

## Needs left_out/left_out.gd, which the configuration `verify` leaves out of the export, so that this
## script does not compile once exported, which is what the export has to report. No case loads it.

const LeftOut = preload("res://left_out/left_out.gd")
