class_name NinaSequenceBuilder
extends RefCounted

## Complete N.I.N.A. 3.x Advanced Sequencer model, block catalog, preset builder,
## bulk mosaic panel synchronizer, JSON compiler, and JSON parser/importer.
## Supports all built-in N.I.N.A. 3.x containers, loop conditions, triggers, and instructions,
## plus popular plugins (Sequencer Powerups, Hocus Focus, Ground Station) and custom raw blocks.

const COL_CONDITIONS_TYPE := "System.Collections.ObjectModel.ObservableCollection`1[[NINA.Sequencer.Conditions.ISequenceCondition, NINA.Sequencer]], System.ObjectModel"
const COL_ITEMS_TYPE := "System.Collections.ObjectModel.ObservableCollection`1[[NINA.Sequencer.SequenceItem.ISequenceItem, NINA.Sequencer]], System.ObjectModel"
const COL_TRIGGERS_TYPE := "System.Collections.ObjectModel.ObservableCollection`1[[NINA.Sequencer.Trigger.ISequenceTrigger, NINA.Sequencer]], System.ObjectModel"
const COL_EXPOSURE_INFO_TYPE := "NINA.Core.Utility.AsyncObservableCollection`1[[NINA.Sequencer.Utility.ExposureInfo, NINA.Sequencer]], NINA.Core"
const SEQ_STRATEGY_TYPE := "NINA.Sequencer.Container.ExecutionStrategy.SequentialStrategy, NINA.Sequencer"
const PAR_STRATEGY_TYPE := "NINA.Sequencer.Container.ExecutionStrategy.ParallelStrategy, NINA.Sequencer"

const FILTER_PRESETS := ["Current", "Luminance", "Red", "Green", "Blue", "Ha", "OIII", "SII", "DualBand", "IR"]
const IMAGE_TYPES := ["LIGHT", "DARK", "BIAS", "FLAT", "SNAPSHOT"]
const BINNING_OPTIONS := ["1x1", "2x2", "3x3", "4x4"]
const TIME_PROVIDERS := [
	"Time",
	"Sunset",
	"CivilDusk",
	"NauticalDusk",
	"Dusk",
	"Meridian",
	"Dawn",
	"NauticalDawn",
	"CivilDawn",
	"Sunrise",
]
const COMPARATOR_OPTIONS := ["<=", "<", ">=", ">", "=="]
const TRACKING_MODES := ["Sidereal", "Lunar", "Solar", "King", "Stopped"]
const ERROR_BEHAVIORS := ["ContinueOnError", "AbortOnError", "SkipInstructionSet", "SkipToEnd"]

const CATEGORIES := [
	{ "id": "all", "label": "All Categories" },
	{ "id": "containers", "label": "Containers & Target Sets" },
	{ "id": "camera", "label": "Camera & Imaging" },
	{ "id": "filter", "label": "Filter Wheel" },
	{ "id": "focuser", "label": "Autofocus & Focuser" },
	{ "id": "telescope", "label": "Telescope & Platesolving" },
	{ "id": "guider", "label": "Guider & Rotator" },
	{ "id": "flat", "label": "Flat Device" },
	{ "id": "dome", "label": "Observatory Dome" },
	{ "id": "connect", "label": "Equipment, Switch & Safety" },
	{ "id": "utility", "label": "Utility, Waits & Variables" },
	{ "id": "powerups", "label": "Plugin: Sequencer Powerups" },
	{ "id": "hocus_focus", "label": "Plugin: Hocus Focus" },
	{ "id": "ground_station", "label": "Plugin: Ground Station" },
	{ "id": "custom", "label": "Custom / Raw Plugin JSON" },
]

const PRESETS := [
	{ "id": "full_osc", "label": "Full Night Sequence (Start + Mosaic Panels + End)" },
	{ "id": "full_lrgb", "label": "Full Night LRGB Filter Sequence" },
	{ "id": "full_sho", "label": "Full Night Narrowband SHO (Ha / OIII / SII)" },
	{ "id": "full_dome", "label": "Observatory Dome + Safety Monitor Sequence" },
	{ "id": "simple", "label": "Simple Target Set Only (Panels + Smart Exposure)" },
]

static var _uid_counter: int = 1
static var _block_specs_cache: Dictionary = {}
static var _block_order_cache: Array[String] = []
static var _condition_specs_cache: Dictionary = {}
static var _condition_order_cache: Array[String] = []
static var _trigger_specs_cache: Dictionary = {}
static var _trigger_order_cache: Array[String] = []


static func next_uid(prefix: String = "nina") -> String:
	var out := "%s_%d" % [prefix, _uid_counter]
	_uid_counter += 1
	return out


static func _ensure_catalog() -> void:
	if not _block_specs_cache.is_empty():
		return

	var blocks: Array[Dictionary] = [
		# --- Structural Root / Areas (internal & editable containers) ---
		{
			"id": "SequenceRootContainer", "kind": "container", "category": "containers", "internal": true,
			"label": "Sequence Root", "icon": "≣",
			"nina_type": "NINA.Sequencer.Container.SequenceRootContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "StartAreaContainer", "kind": "container", "category": "containers", "internal": true,
			"label": "Sequence Start Area", "icon": "🌅",
			"nina_type": "NINA.Sequencer.Container.StartAreaContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "TargetAreaContainer", "kind": "container", "category": "containers", "internal": true,
			"label": "Sequence Target Area", "icon": "🎯",
			"nina_type": "NINA.Sequencer.Container.TargetAreaContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "EndAreaContainer", "kind": "container", "category": "containers", "internal": true,
			"label": "Sequence End Area", "icon": "🌙",
			"nina_type": "NINA.Sequencer.Container.EndAreaContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},

		# --- User-Addable Containers ---
		{
			"id": "SequentialContainer", "kind": "container", "category": "containers",
			"label": "Sequential Instruction Set", "icon": "▤",
			"nina_type": "NINA.Sequencer.Container.SequentialContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "ParallelContainer", "kind": "container", "category": "containers",
			"label": "Parallel Instruction Set", "icon": "⫴",
			"nina_type": "NINA.Sequencer.Container.ParallelContainer, NINA.Sequencer",
			"strategy": "Parallel", "fields": [],
		},
		{
			"id": "DeepSkyObjectContainer", "kind": "container", "category": "containers",
			"label": "Deep Sky Object (DSO) Target", "icon": "✦",
			"nina_type": "NINA.Sequencer.Container.DeepSkyObjectContainer, NINA.Sequencer",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "ConditionalContainer", "kind": "container", "category": "containers",
			"label": "Conditional Instruction Set (If Expression)", "icon": "❖",
			"nina_type": "NINA.Sequencer.Container.ConditionalContainer, NINA.Sequencer",
			"strategy": "Sequential",
			"fields": [
				{ "key": "Predicate", "label": "If Expr:", "type": "string", "default": "true", "width": 180 },
			],
		},
		{
			"id": "LinkedTemplateContainer", "kind": "container", "category": "containers",
			"label": "Linked Template Container", "icon": "🔗",
			"nina_type": "NINA.Sequencer.Container.LinkedTemplateContainer, NINA.Sequencer",
			"strategy": "Sequential",
			"fields": [
				{ "key": "TemplatePath", "label": "Template File:", "type": "string", "default": "", "width": 220 },
			],
		},

		# --- Camera & Imaging ---
		{
			"id": "SmartExposure", "kind": "item", "category": "camera",
			"label": "Smart Exposure", "icon": "📷",
			"nina_type": "NINA.Sequencer.SequenceItem.Imaging.SmartExposure, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 9999, "step": 1 },
				{ "key": "ExposureTime", "label": "Exp(s):", "type": "float", "default": 180.0, "min": 0.001, "max": 3600.0, "step": 5.0 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "ImageType", "label": "Type:", "type": "enum", "default": "LIGHT", "options": IMAGE_TYPES },
				{ "key": "Binning", "label": "Bin:", "type": "enum", "default": "1x1", "options": BINNING_OPTIONS },
				{ "key": "Gain", "label": "Gain(-1=Def):", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 10 },
				{ "key": "Offset", "label": "Offset:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 5 },
				{ "key": "DitherEvery", "label": "Dither/N:", "type": "int", "default": 3, "min": 0, "max": 500, "step": 1 },
			],
		},
		{
			"id": "TakeExposure", "kind": "item", "category": "camera",
			"label": "Take Exposure (Single)", "icon": "📸",
			"nina_type": "NINA.Sequencer.SequenceItem.Imaging.TakeExposure, NINA.Sequencer",
			"fields": [
				{ "key": "ExposureTime", "label": "Exp(s):", "type": "float", "default": 60.0, "min": 0.001, "max": 3600.0, "step": 5.0 },
				{ "key": "ImageType", "label": "Type:", "type": "enum", "default": "LIGHT", "options": IMAGE_TYPES },
				{ "key": "Binning", "label": "Bin:", "type": "enum", "default": "1x1", "options": BINNING_OPTIONS },
				{ "key": "Gain", "label": "Gain:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 10 },
				{ "key": "Offset", "label": "Offset:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 5 },
			],
		},
		{
			"id": "TakeManyExposures", "kind": "item", "category": "camera",
			"label": "Take Many Exposures", "icon": "🎞",
			"nina_type": "NINA.Sequencer.SequenceItem.Imaging.TakeManyExposures, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 10, "min": 1, "max": 9999, "step": 1 },
				{ "key": "ExposureTime", "label": "Exp(s):", "type": "float", "default": 120.0, "min": 0.001, "max": 3600.0, "step": 5.0 },
				{ "key": "ImageType", "label": "Type:", "type": "enum", "default": "LIGHT", "options": IMAGE_TYPES },
				{ "key": "Binning", "label": "Bin:", "type": "enum", "default": "1x1", "options": BINNING_OPTIONS },
				{ "key": "Gain", "label": "Gain:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 10 },
				{ "key": "Offset", "label": "Offset:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 5 },
			],
		},
		{
			"id": "TakeSubframeExposure", "kind": "item", "category": "camera",
			"label": "Take Subframe Exposure (ROI)", "icon": "▣",
			"nina_type": "NINA.Sequencer.SequenceItem.Imaging.TakeSubframeExposure, NINA.Sequencer",
			"fields": [
				{ "key": "ROI", "label": "ROI(0-1):", "type": "float", "default": 0.5, "min": 0.05, "max": 1.0, "step": 0.05 },
				{ "key": "ExposureTime", "label": "Exp(s):", "type": "float", "default": 10.0, "min": 0.001, "max": 3600.0, "step": 1.0 },
				{ "key": "ImageType", "label": "Type:", "type": "enum", "default": "SNAPSHOT", "options": IMAGE_TYPES },
				{ "key": "Binning", "label": "Bin:", "type": "enum", "default": "1x1", "options": BINNING_OPTIONS },
				{ "key": "Gain", "label": "Gain:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 10 },
				{ "key": "Offset", "label": "Offset:", "type": "int", "default": -1, "min": -1, "max": 10000, "step": 5 },
			],
		},
		{
			"id": "CoolCamera", "kind": "item", "category": "camera",
			"label": "Cool Camera", "icon": "❄",
			"nina_type": "NINA.Sequencer.SequenceItem.Camera.CoolCamera, NINA.Sequencer",
			"fields": [
				{ "key": "Temperature", "label": "Temp(°C):", "type": "float", "default": -10.0, "min": -50.0, "max": 35.0, "step": 1.0 },
				{ "key": "Duration", "label": "MinDuration(m):", "type": "float", "default": 5.0, "min": 0.0, "max": 120.0, "step": 1.0 },
			],
		},
		{
			"id": "WarmCamera", "kind": "item", "category": "camera",
			"label": "Warm Camera", "icon": "♨",
			"nina_type": "NINA.Sequencer.SequenceItem.Camera.WarmCamera, NINA.Sequencer",
			"fields": [
				{ "key": "Duration", "label": "MinDuration(m):", "type": "float", "default": 5.0, "min": 0.0, "max": 120.0, "step": 1.0 },
			],
		},
		{
			"id": "DewHeater", "kind": "item", "category": "camera",
			"label": "Camera Dew Heater", "icon": "💧",
			"nina_type": "NINA.Sequencer.SequenceItem.Camera.DewHeater, NINA.Sequencer",
			"fields": [
				{ "key": "OnOff", "label": "Heater ON", "type": "bool", "default": true },
			],
		},
		{
			"id": "SetReadoutMode", "kind": "item", "category": "camera",
			"label": "Set Camera Readout Mode", "icon": "⚙",
			"nina_type": "NINA.Sequencer.SequenceItem.Camera.SetReadoutMode, NINA.Sequencer",
			"fields": [
				{ "key": "Mode", "label": "Mode Index:", "type": "int", "default": 0, "min": 0, "max": 16, "step": 1 },
			],
		},
		{
			"id": "SetUSBLimit", "kind": "item", "category": "camera",
			"label": "Set Camera USB Limit", "icon": "🔌",
			"nina_type": "NINA.Sequencer.SequenceItem.Camera.SetUSBLimit, NINA.Sequencer",
			"fields": [
				{ "key": "USBLimit", "label": "USB Limit:", "type": "int", "default": 40, "min": 0, "max": 100, "step": 5 },
			],
		},

		# --- Filter Wheel ---
		{
			"id": "SwitchFilter", "kind": "item", "category": "filter",
			"label": "Switch Filter", "icon": "◉",
			"nina_type": "NINA.Sequencer.SequenceItem.FilterWheel.SwitchFilter, NINA.Sequencer",
			"fields": [
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Luminance", "options": FILTER_PRESETS },
			],
		},

		# --- Autofocus & Focuser ---
		{
			"id": "RunAutofocus", "kind": "item", "category": "focuser",
			"label": "Run Autofocus", "icon": "⌖",
			"nina_type": "NINA.Sequencer.SequenceItem.Autofocus.RunAutofocus, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "MoveFocuserAbsolute", "kind": "item", "category": "focuser",
			"label": "Move Focuser Absolute", "icon": "↕",
			"nina_type": "NINA.Sequencer.SequenceItem.Focuser.MoveFocuserAbsolute, NINA.Sequencer",
			"fields": [
				{ "key": "Position", "label": "Steps:", "type": "int", "default": 10000, "min": 0, "max": 500000, "step": 50 },
			],
		},
		{
			"id": "MoveFocuserRelative", "kind": "item", "category": "focuser",
			"label": "Move Focuser Relative", "icon": "⇅",
			"nina_type": "NINA.Sequencer.SequenceItem.Focuser.MoveFocuserRelative, NINA.Sequencer",
			"fields": [
				{ "key": "RelativePosition", "label": "Δ Steps:", "type": "int", "default": 50, "min": -100000, "max": 100000, "step": 10 },
			],
		},
		{
			"id": "MoveFocuserByTemperature", "kind": "item", "category": "focuser",
			"label": "Move Focuser By Temperature", "icon": "🌡",
			"nina_type": "NINA.Sequencer.SequenceItem.Focuser.MoveFocuserByTemperature, NINA.Sequencer",
			"fields": [
				{ "key": "Slope", "label": "Slope:", "type": "float", "default": 0.0, "min": -5000.0, "max": 5000.0, "step": 0.5 },
				{ "key": "Intercept", "label": "Intercept:", "type": "float", "default": 10000.0, "min": -500000.0, "max": 500000.0, "step": 10.0 },
				{ "key": "Absolute", "label": "Absolute", "type": "bool", "default": true },
			],
		},

		# --- Telescope & Platesolving ---
		{
			"id": "CenterAndRotate", "kind": "item", "category": "telescope",
			"label": "Slew, Center and Rotate", "icon": "🧭",
			"nina_type": "NINA.Sequencer.SequenceItem.Platesolving.CenterAndRotate, NINA.Sequencer",
			"fields": [
				{ "key": "Inherited", "label": "Inherit Target", "type": "bool", "default": true },
				{ "key": "PositionAngle", "label": "PA°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.5 },
				{ "key": "RA_deg", "label": "RA°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.1 },
				{ "key": "Dec_deg", "label": "Dec°:", "type": "float", "default": 0.0, "min": -90.0, "max": 90.0, "step": 0.1 },
			],
		},
		{
			"id": "Center", "kind": "item", "category": "telescope",
			"label": "Slew and Center", "icon": "⊕",
			"nina_type": "NINA.Sequencer.SequenceItem.Platesolving.Center, NINA.Sequencer",
			"fields": [
				{ "key": "Inherited", "label": "Inherit Target", "type": "bool", "default": true },
				{ "key": "RA_deg", "label": "RA°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.1 },
				{ "key": "Dec_deg", "label": "Dec°:", "type": "float", "default": 0.0, "min": -90.0, "max": 90.0, "step": 0.1 },
			],
		},
		{
			"id": "SolveAndRotate", "kind": "item", "category": "telescope",
			"label": "Solve and Rotate", "icon": "↻",
			"nina_type": "NINA.Sequencer.SequenceItem.Platesolving.SolveAndRotate, NINA.Sequencer",
			"fields": [
				{ "key": "Inherited", "label": "Inherit Target", "type": "bool", "default": true },
				{ "key": "PositionAngle", "label": "PA°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.5 },
			],
		},
		{
			"id": "SolveAndSync", "kind": "item", "category": "telescope",
			"label": "Solve and Sync", "icon": "◎",
			"nina_type": "NINA.Sequencer.SequenceItem.Platesolving.SolveAndSync, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "SlewScopeToRaDec", "kind": "item", "category": "telescope",
			"label": "Slew To RA/Dec (No Solve)", "icon": "↗",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.SlewScopeToRaDec, NINA.Sequencer",
			"fields": [
				{ "key": "Inherited", "label": "Inherit Target", "type": "bool", "default": true },
				{ "key": "RA_deg", "label": "RA°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.1 },
				{ "key": "Dec_deg", "label": "Dec°:", "type": "float", "default": 0.0, "min": -90.0, "max": 90.0, "step": 0.1 },
			],
		},
		{
			"id": "SlewScopeToAltAz", "kind": "item", "category": "telescope",
			"label": "Slew To Alt/Az", "icon": "📐",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.SlewScopeToAltAz, NINA.Sequencer",
			"fields": [
				{ "key": "Alt_deg", "label": "Alt°:", "type": "float", "default": 45.0, "min": 0.0, "max": 90.0, "step": 1.0 },
				{ "key": "Az_deg", "label": "Az°:", "type": "float", "default": 180.0, "min": 0.0, "max": 360.0, "step": 1.0 },
			],
		},
		{
			"id": "UnparkScope", "kind": "item", "category": "telescope",
			"label": "Unpark Scope", "icon": "🔓",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.UnparkScope, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "ParkScope", "kind": "item", "category": "telescope",
			"label": "Park Scope", "icon": "🅿",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.ParkScope, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "FindHome", "kind": "item", "category": "telescope",
			"label": "Find Home (Mount)", "icon": "⌂",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.FindHome, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "SetTracking", "kind": "item", "category": "telescope",
			"label": "Set Mount Tracking", "icon": "⏱",
			"nina_type": "NINA.Sequencer.SequenceItem.Telescope.SetTracking, NINA.Sequencer",
			"fields": [
				{ "key": "TrackingMode", "label": "Rate:", "type": "enum", "default": "Sidereal", "options": TRACKING_MODES },
			],
		},

		# --- Guider & Rotator ---
		{
			"id": "StartGuiding", "kind": "item", "category": "guider",
			"label": "Start Guiding", "icon": "✚",
			"nina_type": "NINA.Sequencer.SequenceItem.Guider.StartGuiding, NINA.Sequencer",
			"fields": [
				{ "key": "ForceCalibration", "label": "Force Calibration", "type": "bool", "default": false },
			],
		},
		{
			"id": "StopGuiding", "kind": "item", "category": "guider",
			"label": "Stop Guiding", "icon": "⏹",
			"nina_type": "NINA.Sequencer.SequenceItem.Guider.StopGuiding, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "Dither", "kind": "item", "category": "guider",
			"label": "Dither Now", "icon": "✥",
			"nina_type": "NINA.Sequencer.SequenceItem.Guider.Dither, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "MoveRotatorMechanical", "kind": "item", "category": "guider",
			"label": "Move Rotator Mechanical", "icon": "⟳",
			"nina_type": "NINA.Sequencer.SequenceItem.Rotator.MoveRotatorMechanical, NINA.Sequencer",
			"fields": [
				{ "key": "MechanicalPosition", "label": "Mech Angle°:", "type": "float", "default": 0.0, "min": 0.0, "max": 360.0, "step": 0.5 },
			],
		},

		# --- Flat Device ---
		{
			"id": "AutoExposureFlat", "kind": "item", "category": "flat",
			"label": "Auto Exposure Flat", "icon": "⬜",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.AutoExposureFlat, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 500, "step": 1 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "MinExposure", "label": "MinExp(s):", "type": "float", "default": 0.1, "min": 0.001, "max": 60.0, "step": 0.1 },
				{ "key": "MaxExposure", "label": "MaxExp(s):", "type": "float", "default": 15.0, "min": 0.01, "max": 120.0, "step": 0.5 },
				{ "key": "HistogramTargetPercentage", "label": "HistTarget:", "type": "float", "default": 0.5, "min": 0.05, "max": 0.95, "step": 0.05 },
				{ "key": "KeepPanelClosed", "label": "Keep Closed", "type": "bool", "default": true },
			],
		},
		{
			"id": "AutoBrightnessFlat", "kind": "item", "category": "flat",
			"label": "Auto Brightness Flat", "icon": "🔆",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.AutoBrightnessFlat, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 500, "step": 1 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "ExposureTime", "label": "Exp(s):", "type": "float", "default": 2.0, "min": 0.01, "max": 60.0, "step": 0.5 },
				{ "key": "MinBrightness", "label": "MinBright:", "type": "int", "default": 0, "min": 0, "max": 65535, "step": 10 },
				{ "key": "MaxBrightness", "label": "MaxBright:", "type": "int", "default": 255, "min": 1, "max": 65535, "step": 10 },
				{ "key": "KeepPanelClosed", "label": "Keep Closed", "type": "bool", "default": true },
			],
		},
		{
			"id": "SkyFlat", "kind": "item", "category": "flat",
			"label": "Sky Flat", "icon": "🌤",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.SkyFlat, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 500, "step": 1 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "MinExposure", "label": "MinExp(s):", "type": "float", "default": 0.1, "min": 0.001, "max": 60.0, "step": 0.1 },
				{ "key": "MaxExposure", "label": "MaxExp(s):", "type": "float", "default": 10.0, "min": 0.01, "max": 120.0, "step": 0.5 },
				{ "key": "ShouldDither", "label": "Dither Flats", "type": "bool", "default": false },
			],
		},
		{
			"id": "TrainedFlatExposure", "kind": "item", "category": "flat",
			"label": "Trained Flat Exposure", "icon": "📋",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.TrainedFlatExposure, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 500, "step": 1 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "KeepPanelClosed", "label": "Keep Closed", "type": "bool", "default": true },
			],
		},
		{
			"id": "TrainedDarkFlatExposure", "kind": "item", "category": "flat",
			"label": "Trained Dark Flat Exposure", "icon": "⬛",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.TrainedDarkFlatExposure, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Count:", "type": "int", "default": 20, "min": 1, "max": 500, "step": 1 },
				{ "key": "Filter", "label": "Filter:", "type": "enum", "default": "Current", "options": FILTER_PRESETS },
				{ "key": "KeepPanelClosed", "label": "Keep Closed", "type": "bool", "default": true },
			],
		},
		{
			"id": "OpenCover", "kind": "item", "category": "flat",
			"label": "Open Flat Panel Cover", "icon": "📂",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.OpenCover, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "CloseCover", "kind": "item", "category": "flat",
			"label": "Close Flat Panel Cover", "icon": "📁",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.CloseCover, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "ToggleLight", "kind": "item", "category": "flat",
			"label": "Toggle Flat Panel Light", "icon": "💡",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.ToggleLight, NINA.Sequencer",
			"fields": [
				{ "key": "OnOff", "label": "Light ON", "type": "bool", "default": true },
			],
		},
		{
			"id": "SetBrightness", "kind": "item", "category": "flat",
			"label": "Set Flat Panel Brightness", "icon": "☀",
			"nina_type": "NINA.Sequencer.SequenceItem.FlatDevice.SetBrightness, NINA.Sequencer",
			"fields": [
				{ "key": "Brightness", "label": "Brightness:", "type": "int", "default": 128, "min": 0, "max": 65535, "step": 10 },
			],
		},

		# --- Observatory Dome ---
		{
			"id": "OpenDomeShutter", "kind": "item", "category": "dome",
			"label": "Open Dome Shutter", "icon": "🏛",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.OpenDomeShutter, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "CloseDomeShutter", "kind": "item", "category": "dome",
			"label": "Close Dome Shutter", "icon": "🔒",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.CloseDomeShutter, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "EnableDomeSynchronization", "kind": "item", "category": "dome",
			"label": "Enable Dome Following", "icon": "🔄",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.EnableDomeSynchronization, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "DisableDomeSynchronization", "kind": "item", "category": "dome",
			"label": "Disable Dome Following", "icon": "⏸",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.DisableDomeSynchronization, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "SynchronizeDome", "kind": "item", "category": "dome",
			"label": "Synchronize Dome Now", "icon": "⟳",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.SynchronizeDome, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "ParkDome", "kind": "item", "category": "dome",
			"label": "Park Dome", "icon": "🅿",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.ParkDome, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "FindHomeDome", "kind": "item", "category": "dome",
			"label": "Find Home Dome", "icon": "⌂",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.FindHomeDome, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "SlewDomeAzimuth", "kind": "item", "category": "dome",
			"label": "Slew Dome Azimuth", "icon": "🧭",
			"nina_type": "NINA.Sequencer.SequenceItem.Dome.SlewDomeAzimuth, NINA.Sequencer",
			"fields": [
				{ "key": "AzimuthDegrees", "label": "Azimuth°:", "type": "float", "default": 180.0, "min": 0.0, "max": 360.0, "step": 1.0 },
			],
		},

		# --- Connect, Switch & Safety ---
		{
			"id": "ConnectAllEquipment", "kind": "item", "category": "connect",
			"label": "Connect All Equipment", "icon": "🔗",
			"nina_type": "NINA.Sequencer.SequenceItem.Connect.ConnectAllEquipment, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "DisconnectAllEquipment", "kind": "item", "category": "connect",
			"label": "Disconnect All Equipment", "icon": "⛓",
			"nina_type": "NINA.Sequencer.SequenceItem.Connect.DisconnectAllEquipment, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "ConnectEquipment", "kind": "item", "category": "connect",
			"label": "Connect Device", "icon": "🔌",
			"nina_type": "NINA.Sequencer.SequenceItem.Connect.ConnectEquipment, NINA.Sequencer",
			"fields": [
				{ "key": "SelectedDevice", "label": "Device:", "type": "string", "default": "Camera", "width": 140 },
			],
		},
		{
			"id": "DisconnectEquipment", "kind": "item", "category": "connect",
			"label": "Disconnect Device", "icon": "🔌",
			"nina_type": "NINA.Sequencer.SequenceItem.Connect.DisconnectEquipment, NINA.Sequencer",
			"fields": [
				{ "key": "SelectedDevice", "label": "Device:", "type": "string", "default": "Camera", "width": 140 },
			],
		},
		{
			"id": "SwitchProfile", "kind": "item", "category": "connect",
			"label": "Switch N.I.N.A. Profile", "icon": "👤",
			"nina_type": "NINA.Sequencer.SequenceItem.Connect.SwitchProfile, NINA.Sequencer",
			"fields": [
				{ "key": "SelectedProfileId", "label": "Profile GUID:", "type": "string", "default": "", "width": 200 },
				{ "key": "Reconnect", "label": "Reconnect", "type": "bool", "default": true },
			],
		},
		{
			"id": "WaitUntilSafe", "kind": "item", "category": "connect",
			"label": "Wait Until Safe (Safety Monitor)", "icon": "🛡",
			"nina_type": "NINA.Sequencer.SequenceItem.SafetyMonitor.WaitUntilSafe, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "SetSwitchValue", "kind": "item", "category": "connect",
			"label": "Set Switch / Powerbox Value", "icon": "⚡",
			"nina_type": "NINA.Sequencer.SequenceItem.Switch.SetSwitchValue, NINA.Sequencer",
			"fields": [
				{ "key": "SwitchIndex", "label": "Switch #:", "type": "int", "default": 0, "min": 0, "max": 64, "step": 1 },
				{ "key": "Value", "label": "Value:", "type": "float", "default": 1.0, "min": -1000.0, "max": 10000.0, "step": 0.5 },
			],
		},

		# --- Utility, Waits & Variables ---
		{
			"id": "Annotation", "kind": "item", "category": "utility",
			"label": "Annotation / Note", "icon": "📝",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.Annotation, NINA.Sequencer",
			"fields": [
				{ "key": "Text", "label": "Note:", "type": "string", "default": "Note...", "width": 320 },
			],
		},
		{
			"id": "MessageBox", "kind": "item", "category": "utility",
			"label": "Message Box Prompt", "icon": "💬",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.MessageBox, NINA.Sequencer",
			"fields": [
				{ "key": "Text", "label": "Prompt:", "type": "string", "default": "Check flat panel and press OK", "width": 280 },
			],
		},
		{
			"id": "ExternalScript", "kind": "item", "category": "utility",
			"label": "Run External Script", "icon": "⌨",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.ExternalScript, NINA.Sequencer",
			"fields": [
				{ "key": "Script", "label": "Command/Script:", "type": "string", "default": "C:\\Scripts\\roof_open.bat", "width": 280 },
			],
		},
		{
			"id": "SaveSequence", "kind": "item", "category": "utility",
			"label": "Save Sequence Progress", "icon": "💾",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.SaveSequence, NINA.Sequencer",
			"fields": [
				{ "key": "FilePath", "label": "Save Path:", "type": "string", "default": "", "width": 260 },
			],
		},
		{
			"id": "WaitForTime", "kind": "item", "category": "utility",
			"label": "Wait For Time / Twilight", "icon": "🕒",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitForTime, NINA.Sequencer",
			"fields": [
				{ "key": "Provider", "label": "Source:", "type": "enum", "default": "Dusk", "options": TIME_PROVIDERS },
				{ "key": "Hours", "label": "Hour:", "type": "int", "default": 22, "min": 0, "max": 23, "step": 1 },
				{ "key": "Minutes", "label": "Min:", "type": "int", "default": 0, "min": 0, "max": 59, "step": 1 },
				{ "key": "MinutesOffset", "label": "Offset(m):", "type": "int", "default": 0, "min": -360, "max": 360, "step": 5 },
			],
		},
		{
			"id": "WaitForTimeSpan", "kind": "item", "category": "utility",
			"label": "Wait For Duration (Seconds)", "icon": "⏳",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitForTimeSpan, NINA.Sequencer",
			"fields": [
				{ "key": "Time", "label": "Seconds:", "type": "float", "default": 30.0, "min": 0.1, "max": 86400.0, "step": 5.0 },
			],
		},
		{
			"id": "WaitForAltitude", "kind": "item", "category": "utility",
			"label": "Wait For Target Altitude", "icon": "📈",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitForAltitude, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": ">=", "options": COMPARATOR_OPTIONS },
				{ "key": "Offset", "label": "Alt°:", "type": "float", "default": 25.0, "min": -90.0, "max": 90.0, "step": 1.0 },
				{ "key": "HasDsoParent", "label": "Inherit Target", "type": "bool", "default": true },
			],
		},
		{
			"id": "WaitUntilAboveHorizon", "kind": "item", "category": "utility",
			"label": "Wait Until Above Custom Horizon", "icon": "⛰",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitUntilAboveHorizon, NINA.Sequencer",
			"fields": [
				{ "key": "Offset", "label": "Offset°:", "type": "float", "default": 0.0, "min": -30.0, "max": 60.0, "step": 1.0 },
				{ "key": "HasDsoParent", "label": "Inherit Target", "type": "bool", "default": true },
			],
		},
		{
			"id": "WaitForMoonAltitude", "kind": "item", "category": "utility",
			"label": "Wait For Moon Altitude", "icon": "🌙",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitForMoonAltitude, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": "<=", "options": COMPARATOR_OPTIONS },
				{ "key": "Offset", "label": "Moon Alt°:", "type": "float", "default": 5.0, "min": -90.0, "max": 90.0, "step": 1.0 },
			],
		},
		{
			"id": "WaitForSunAltitude", "kind": "item", "category": "utility",
			"label": "Wait For Sun Altitude", "icon": "☀",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitForSunAltitude, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": "<=", "options": COMPARATOR_OPTIONS },
				{ "key": "Offset", "label": "Sun Alt°:", "type": "float", "default": -18.0, "min": -90.0, "max": 90.0, "step": 1.0 },
			],
		},
		{
			"id": "WaitUntil", "kind": "item", "category": "utility",
			"label": "Wait Until Expression", "icon": "ƒ",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.WaitUntil, NINA.Sequencer",
			"fields": [
				{ "key": "Predicate", "label": "Expr:", "type": "string", "default": "IsSafe", "width": 220 },
			],
		},
		{
			"id": "Variable", "kind": "item", "category": "utility",
			"label": "Define Variable", "icon": "𝑥",
			"nina_type": "NINA.Sequencer.SequenceItem.Expressions.Variable, NINA.Sequencer",
			"fields": [
				{ "key": "Identifier", "label": "Var:", "type": "string", "default": "expTime", "width": 110 },
				{ "key": "Definition", "label": "=", "type": "string", "default": "180", "width": 130 },
			],
		},
		{
			"id": "GlobalVariable", "kind": "item", "category": "utility",
			"label": "Define Global Variable", "icon": "🌐",
			"nina_type": "NINA.Sequencer.SequenceItem.Expressions.GlobalVariable, NINA.Sequencer",
			"fields": [
				{ "key": "Identifier", "label": "Global:", "type": "string", "default": "subCount", "width": 110 },
				{ "key": "Definition", "label": "=", "type": "string", "default": "20", "width": 130 },
			],
		},
		{
			"id": "Constant", "kind": "item", "category": "utility",
			"label": "Define Constant", "icon": "π",
			"nina_type": "NINA.Sequencer.SequenceItem.Expressions.Constant, NINA.Sequencer",
			"fields": [
				{ "key": "Identifier", "label": "Const:", "type": "string", "default": "minAlt", "width": 110 },
				{ "key": "Definition", "label": "=", "type": "string", "default": "20", "width": 130 },
			],
		},
		{
			"id": "ResetVariable", "kind": "item", "category": "utility",
			"label": "Reset / Assign Variable", "icon": "≔",
			"nina_type": "NINA.Sequencer.SequenceItem.Expressions.ResetVariable, NINA.Sequencer",
			"fields": [
				{ "key": "Variable", "label": "Var:", "type": "string", "default": "expTime", "width": 110 },
				{ "key": "Expression", "label": "New Expr:", "type": "string", "default": "300", "width": 130 },
			],
		},

		# --- Plugin: Sequencer Powerups (WhenPlugin.When) ---
		{
			"id": "PU_OnceSafe", "kind": "container", "category": "powerups",
			"label": "Powerups: Once Safe Container", "icon": "🛡",
			"nina_type": "WhenPlugin.When.OnceSafe, WhenPlugin",
			"strategy": "Sequential", "fields": [],
		},
		{
			"id": "PU_IfContainer", "kind": "container", "category": "powerups",
			"label": "Powerups: If Container", "icon": "❖",
			"nina_type": "WhenPlugin.When.IfContainer, WhenPlugin",
			"strategy": "Sequential",
			"fields": [
				{ "key": "Predicate", "label": "If Expr:", "type": "string", "default": "true", "width": 180 },
			],
		},
		{
			"id": "PU_TemplateByReference", "kind": "container", "category": "powerups",
			"label": "Powerups: Template by Reference", "icon": "🪄",
			"nina_type": "WhenPlugin.When.TemplateByReference, WhenPlugin",
			"strategy": "Sequential",
			"fields": [
				{ "key": "TemplateName", "label": "Template:", "type": "string", "default": "MyTargetTemplate", "width": 200 },
			],
		},
		{
			"id": "PU_SetVariable", "kind": "item", "category": "powerups",
			"label": "Powerups: Set Variable", "icon": "𝑥",
			"nina_type": "WhenPlugin.When.SetVariable, WhenPlugin",
			"fields": [
				{ "key": "Identifier", "label": "Name:", "type": "string", "default": "panelSubs", "width": 110 },
				{ "key": "OriginalDefinition", "label": "Expr:", "type": "string", "default": "20", "width": 130 },
			],
		},
		{
			"id": "PU_WaitIndefinitely", "kind": "item", "category": "powerups",
			"label": "Powerups: Wait Indefinitely", "icon": "∞",
			"nina_type": "WhenPlugin.When.WaitIndefinitely, WhenPlugin",
			"fields": [],
		},
		{
			"id": "PU_AddImagePattern", "kind": "item", "category": "powerups",
			"label": "Powerups: Add Custom File Pattern", "icon": "🏷",
			"nina_type": "WhenPlugin.When.AddImagePattern, WhenPlugin",
			"fields": [
				{ "key": "Key", "label": "Token:", "type": "string", "default": "MOSAIC", "width": 95 },
				{ "key": "Value", "label": "Value:", "type": "string", "default": "Skyframes", "width": 140 },
			],
		},
		{
			"id": "PU_EndSequence", "kind": "item", "category": "powerups",
			"label": "Powerups: End Sequence Immediately", "icon": "⏹",
			"nina_type": "WhenPlugin.When.EndSequence, WhenPlugin",
			"fields": [],
		},
		{
			"id": "PU_ResetSequence", "kind": "item", "category": "powerups",
			"label": "Powerups: Reset Instruction Set", "icon": "↺",
			"nina_type": "WhenPlugin.When.ResetSequence, WhenPlugin",
			"fields": [],
		},

		# --- Plugin: Hocus Focus (Joko.NINA.Plugins.HocusFocus) ---
		{
			"id": "HF_RunAberrationInspector", "kind": "item", "category": "hocus_focus",
			"label": "Hocus Focus: Run Aberration / Tilt Inspector", "icon": "🔬",
			"nina_type": "NINA.Sequencer.SequenceItem.Autofocus.RunAberrationInspector, Joko.NINA.Plugins.HocusFocus",
			"fields": [],
		},
		{
			"id": "HF_RunAutofocus", "kind": "item", "category": "hocus_focus",
			"label": "Hocus Focus: Autofocus Routine", "icon": "✨",
			"nina_type": "NINA.Sequencer.SequenceItem.Autofocus.RunAutofocus, NINA.Sequencer",
			"fields": [],
		},

		# --- Plugin: Ground Station (DaleGhent.NINA.GroundStation) ---
		{
			"id": "GS_SendToPushover", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send to Pushover", "icon": "📲",
			"nina_type": "DaleGhent.NINA.GroundStation.SendToPushover.SendToPushover, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Title", "label": "Title:", "type": "string", "default": "Skyframes Mosaic", "width": 140 },
				{ "key": "Message", "label": "Message:", "type": "string", "default": "Panel completed!", "width": 220 },
			],
		},
		{
			"id": "GS_SendToTelegram", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send to Telegram", "icon": "✈",
			"nina_type": "DaleGhent.NINA.GroundStation.SendToTelegram.SendToTelegram, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Message", "label": "Message:", "type": "string", "default": "N.I.N.A. mosaic update", "width": 240 },
				{ "key": "DoNotNotify", "label": "Silent", "type": "bool", "default": false },
			],
		},
		{
			"id": "GS_SendToDiscord", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send to Discord Webhook", "icon": "💬",
			"nina_type": "DaleGhent.NINA.GroundStation.DiscordWebhook.SendToDiscordWebhook, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Message", "label": "Message:", "type": "string", "default": "Mosaic status update", "width": 180 },
				{ "key": "EmbedTitle", "label": "Embed Title:", "type": "string", "default": "Skyframes VR", "width": 130 },
			],
		},
		{
			"id": "GS_SendToEmail", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send Email", "icon": "✉",
			"nina_type": "DaleGhent.NINA.GroundStation.SendToEmail.SendToEmail, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Recipient", "label": "To:", "type": "string", "default": "", "width": 140 },
				{ "key": "Subject", "label": "Subj:", "type": "string", "default": "N.I.N.A. Sequence Status", "width": 150 },
				{ "key": "Body", "label": "Body:", "type": "string", "default": "Imaging finished.", "width": 160 },
			],
		},
		{
			"id": "GS_SendToSlack", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send to Slack", "icon": "📢",
			"nina_type": "DaleGhent.NINA.GroundStation.Slack.SendToSlack, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Message", "label": "Message:", "type": "string", "default": "Mosaic panel done", "width": 240 },
			],
		},
		{
			"id": "GS_SendToMqtt", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Publish to MQTT", "icon": "📡",
			"nina_type": "DaleGhent.NINA.GroundStation.SendToMqtt.SendToMqtt, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Topic", "label": "Topic:", "type": "string", "default": "observatory/nina/status", "width": 165 },
				{ "key": "Payload", "label": "Payload:", "type": "string", "default": "{\"state\":\"imaging\"}", "width": 165 },
				{ "key": "Retain", "label": "Retain", "type": "bool", "default": false },
			],
		},
		{
			"id": "GS_SendToNtfy", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Send to ntfy.sh", "icon": "🔔",
			"nina_type": "DaleGhent.NINA.GroundStation.NtfySh.SendToNtfySh, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Title", "label": "Title:", "type": "string", "default": "N.I.N.A.", "width": 115 },
				{ "key": "Message", "label": "Message:", "type": "string", "default": "Sequence notification", "width": 190 },
				{ "key": "Tags", "label": "Tags:", "type": "string", "default": "telescope", "width": 100 },
			],
		},
		{
			"id": "GS_SendToTTS", "kind": "item", "category": "ground_station",
			"label": "Ground Station: Text-To-Speech", "icon": "🔊",
			"nina_type": "DaleGhent.NINA.GroundStation.TTS.SendToTTS, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "Message", "label": "Speak:", "type": "string", "default": "Starting next mosaic panel.", "width": 250 },
			],
		},
		{
			"id": "GS_HttpClient", "kind": "item", "category": "ground_station",
			"label": "Ground Station: HTTP Webhook", "icon": "🌐",
			"nina_type": "DaleGhent.NINA.GroundStation.HTTP.HttpClient, DaleGhent.NINA.GroundStation",
			"fields": [
				{ "key": "HttpMethod", "label": "Method:", "type": "enum", "default": "POST", "options": ["GET", "POST", "PUT"] },
				{ "key": "HttpUri", "label": "URL:", "type": "string", "default": "https://example.com/webhook", "width": 200 },
				{ "key": "HttpPostBody", "label": "Body:", "type": "string", "default": "{\"status\":\"ok\"}", "width": 160 },
			],
		},

		# --- Custom / Raw Plugin Block ---
		{
			"id": "CustomRawBlock", "kind": "item", "category": "custom",
			"label": "Custom Plugin Instruction ($type + JSON)", "icon": "🧩",
			"nina_type": "NINA.Sequencer.SequenceItem.Utility.Annotation, NINA.Sequencer",
			"fields": [
				{ "key": "CustomType", "label": "$type:", "type": "string", "default": "MyPlugin.MyInstruction, MyPlugin", "width": 220 },
				{ "key": "ExtraJson", "label": "JSON Props:", "type": "string", "default": "{}", "width": 180 },
			],
		},
	]

	for b in blocks:
		var bid := str(b["id"])
		_block_specs_cache[bid] = b
		if not bool(b.get("internal", false)):
			_block_order_cache.append(bid)

	# --- Loop Conditions Catalog ---
	var conds: Array[Dictionary] = [
		{
			"id": "LoopCondition", "label": "Loop For Iterations", "icon": "🔁",
			"nina_type": "NINA.Sequencer.Conditions.LoopCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Iterations", "label": "Iterations:", "type": "int", "default": 1, "min": 1, "max": 9999, "step": 1 },
			],
		},
		{
			"id": "TimeCondition", "label": "Loop Until Time / Dawn", "icon": "⏰",
			"nina_type": "NINA.Sequencer.Conditions.TimeCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Provider", "label": "Until:", "type": "enum", "default": "Dawn", "options": TIME_PROVIDERS },
				{ "key": "Hours", "label": "Hour:", "type": "int", "default": 4, "min": 0, "max": 23, "step": 1 },
				{ "key": "Minutes", "label": "Min:", "type": "int", "default": 30, "min": 0, "max": 59, "step": 1 },
				{ "key": "MinutesOffset", "label": "Offset(m):", "type": "int", "default": 0, "min": -360, "max": 360, "step": 5 },
			],
		},
		{
			"id": "TimeSpanCondition", "label": "Loop For Duration (HH:MM:SS)", "icon": "⏱",
			"nina_type": "NINA.Sequencer.Conditions.TimeSpanCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Hours", "label": "Hours:", "type": "int", "default": 1, "min": 0, "max": 48, "step": 1 },
				{ "key": "Minutes", "label": "Min:", "type": "int", "default": 30, "min": 0, "max": 59, "step": 5 },
				{ "key": "Seconds", "label": "Sec:", "type": "int", "default": 0, "min": 0, "max": 59, "step": 5 },
			],
		},
		{
			"id": "AltitudeCondition", "label": "Loop While Target Altitude Above", "icon": "📐",
			"nina_type": "NINA.Sequencer.Conditions.AltitudeCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Offset", "label": "Min Alt°:", "type": "float", "default": 20.0, "min": 0.0, "max": 89.0, "step": 1.0 },
				{ "key": "HasDsoParent", "label": "Inherit Target", "type": "bool", "default": true },
			],
		},
		{
			"id": "AboveHorizonCondition", "label": "Loop While Above Custom Horizon", "icon": "⛰",
			"nina_type": "NINA.Sequencer.Conditions.AboveHorizonCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Offset", "label": "Offset°:", "type": "float", "default": 0.0, "min": -20.0, "max": 60.0, "step": 1.0 },
				{ "key": "HasDsoParent", "label": "Inherit Target", "type": "bool", "default": true },
			],
		},
		{
			"id": "SafetyMonitorCondition", "label": "Loop While Safe (Safety Monitor)", "icon": "🛡",
			"nina_type": "NINA.Sequencer.Conditions.SafetyMonitorCondition, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "LoopWhileUnsafe", "label": "Loop While Unsafe", "icon": "⚠",
			"nina_type": "NINA.Sequencer.Conditions.LoopWhileUnsafe, NINA.Sequencer",
			"fields": [],
		},
		{
			"id": "MoonAltitudeCondition", "label": "Loop By Moon Altitude", "icon": "🌙",
			"nina_type": "NINA.Sequencer.Conditions.MoonAltitudeCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": "<=", "options": COMPARATOR_OPTIONS },
				{ "key": "Offset", "label": "Moon Alt°:", "type": "float", "default": 15.0, "min": -90.0, "max": 90.0, "step": 1.0 },
			],
		},
		{
			"id": "MoonIlluminationCondition", "label": "Loop By Moon Illumination %", "icon": "🌕",
			"nina_type": "NINA.Sequencer.Conditions.MoonIlluminationCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": "<=", "options": COMPARATOR_OPTIONS },
				{ "key": "UserMoonIllumination", "label": "Illum %:", "type": "float", "default": 50.0, "min": 0.0, "max": 100.0, "step": 5.0 },
			],
		},
		{
			"id": "SunAltitudeCondition", "label": "Loop By Sun Altitude", "icon": "☀",
			"nina_type": "NINA.Sequencer.Conditions.SunAltitudeCondition, NINA.Sequencer",
			"fields": [
				{ "key": "Comparator", "label": "Cmp:", "type": "enum", "default": "<=", "options": COMPARATOR_OPTIONS },
				{ "key": "Offset", "label": "Sun Alt°:", "type": "float", "default": -18.0, "min": -90.0, "max": 90.0, "step": 1.0 },
			],
		},
		{
			"id": "LoopWhile", "label": "Loop While Expression (N.I.N.A. / Powerups)", "icon": "ƒ",
			"nina_type": "NINA.Sequencer.Conditions.LoopWhile, NINA.Sequencer",
			"fields": [
				{ "key": "Predicate", "label": "While Expr:", "type": "string", "default": "Altitude > 20", "width": 200 },
			],
		},
	]
	for c in conds:
		var cid := str(c["id"])
		_condition_specs_cache[cid] = c
		_condition_order_cache.append(cid)

	# --- Triggers Catalog (Built-in + Ground Station) ---
	var trigs: Array[Dictionary] = [
		{
			"id": "MeridianFlipTrigger", "label": "Meridian Flip", "icon": "🔄",
			"nina_type": "NINA.Sequencer.Trigger.MeridianFlip.MeridianFlipTrigger, NINA.Sequencer",
			"runner_item": "", "fields": [],
		},
		{
			"id": "ProgrammableMeridianFlipTrigger", "label": "Programmable Meridian Flip", "icon": "🔄",
			"nina_type": "NINA.Sequencer.Trigger.MeridianFlip.ProgrammableMeridianFlipTrigger, NINA.Sequencer",
			"runner_item": "", "fields": [],
		},
		{
			"id": "CenterAfterDriftTrigger", "label": "Center After Drift", "icon": "⊕",
			"nina_type": "NINA.Sequencer.Trigger.Platesolving.CenterAfterDriftTrigger, NINA.Sequencer",
			"runner_item": "Center",
			"fields": [
				{ "key": "DistanceArcMinutes", "label": "Max Drift('):", "type": "float", "default": 2.0, "min": 0.1, "max": 120.0, "step": 0.5 },
				{ "key": "AfterExposures", "label": "Check/N Exp:", "type": "int", "default": 3, "min": 1, "max": 200, "step": 1 },
			],
		},
		{
			"id": "RestoreGuiding", "label": "Restore Guiding", "icon": "✚",
			"nina_type": "NINA.Sequencer.Trigger.Guider.RestoreGuiding, NINA.Sequencer",
			"runner_item": "StartGuiding", "fields": [],
		},
		{
			"id": "DitherAfterExposures", "label": "Dither After Exposures", "icon": "✥",
			"nina_type": "NINA.Sequencer.Trigger.Guider.DitherAfterExposures, NINA.Sequencer",
			"runner_item": "Dither",
			"fields": [
				{ "key": "AfterExposures", "label": "Every N Exp:", "type": "int", "default": 3, "min": 1, "max": 500, "step": 1 },
			],
		},
		{
			"id": "AutofocusAfterHFRIncreaseTrigger", "label": "AF After HFR Increase", "icon": "⌖",
			"nina_type": "NINA.Sequencer.Trigger.Autofocus.AutofocusAfterHFRIncreaseTrigger, NINA.Sequencer",
			"runner_item": "RunAutofocus",
			"fields": [
				{ "key": "Amount", "label": "HFR +%:", "type": "float", "default": 8.0, "min": 1.0, "max": 100.0, "step": 1.0 },
				{ "key": "SampleSize", "label": "Samples:", "type": "int", "default": 5, "min": 3, "max": 50, "step": 1 },
			],
		},
		{
			"id": "AutofocusAfterFilterChange", "label": "AF After Filter Change", "icon": "⌖",
			"nina_type": "NINA.Sequencer.Trigger.Autofocus.AutofocusAfterFilterChange, NINA.Sequencer",
			"runner_item": "RunAutofocus", "fields": [],
		},
		{
			"id": "AutofocusAfterTemperatureChangeTrigger", "label": "AF After Temperature Change", "icon": "🌡",
			"nina_type": "NINA.Sequencer.Trigger.Autofocus.AutofocusAfterTemperatureChangeTrigger, NINA.Sequencer",
			"runner_item": "RunAutofocus",
			"fields": [
				{ "key": "Amount", "label": "Δ Temp(°C):", "type": "float", "default": 1.5, "min": 0.1, "max": 30.0, "step": 0.5 },
			],
		},
		{
			"id": "AutofocusAfterTimeTrigger", "label": "AF After Time Elapsed", "icon": "⏲",
			"nina_type": "NINA.Sequencer.Trigger.Autofocus.AutofocusAfterTimeTrigger, NINA.Sequencer",
			"runner_item": "RunAutofocus",
			"fields": [
				{ "key": "Amount", "label": "Every(min):", "type": "float", "default": 60.0, "min": 5.0, "max": 720.0, "step": 5.0 },
			],
		},
		{
			"id": "AutofocusAfterExposures", "label": "AF After # Exposures", "icon": "⌖",
			"nina_type": "NINA.Sequencer.Trigger.Autofocus.AutofocusAfterExposures, NINA.Sequencer",
			"runner_item": "RunAutofocus",
			"fields": [
				{ "key": "AfterExposures", "label": "Every N Exp:", "type": "int", "default": 15, "min": 1, "max": 500, "step": 1 },
			],
		},
		{
			"id": "SynchronizeDomeTrigger", "label": "Synchronize Dome", "icon": "🏛",
			"nina_type": "NINA.Sequencer.Trigger.Dome.SynchronizeDomeTrigger, NINA.Sequencer",
			"runner_item": "SynchronizeDome", "fields": [],
		},
		{
			"id": "ReconnectOnDownloadFailure", "label": "Reconnect Camera On Download Failure", "icon": "🔌",
			"nina_type": "NINA.Sequencer.Trigger.Connect.ReconnectOnDownloadFailure, NINA.Sequencer",
			"runner_item": "", "fields": [],
		},
		{
			"id": "ReconnectTrigger", "label": "Reconnect Device On Disconnect", "icon": "🔌",
			"nina_type": "NINA.Sequencer.Trigger.Connect.ReconnectTrigger, NINA.Sequencer",
			"runner_item": "",
			"fields": [
				{ "key": "SelectedDevice", "label": "Device:", "type": "string", "default": "Camera", "width": 130 },
			],
		},
		{
			"id": "TriggerOnUnsafe", "label": "Trigger On Unsafe (Safety Monitor)", "icon": "⚠",
			"nina_type": "NINA.Sequencer.Trigger.SafetyMonitor.TriggerOnUnsafe, NINA.Sequencer",
			"runner_item": "ParkScope", "fields": [],
		},
		{
			"id": "GS_FailuresToPushoverTrigger", "label": "Ground Station: Failures to Pushover", "icon": "📲",
			"nina_type": "DaleGhent.NINA.GroundStation.FailuresToPushoverTrigger.FailuresToPushoverTrigger, DaleGhent.NINA.GroundStation",
			"runner_item": "", "fields": [],
		},
		{
			"id": "GS_FailuresToTelegramTrigger", "label": "Ground Station: Failures to Telegram", "icon": "✈",
			"nina_type": "DaleGhent.NINA.GroundStation.FailuresToTelegramTrigger.FailuresToTelegramTrigger, DaleGhent.NINA.GroundStation",
			"runner_item": "", "fields": [],
		},
		{
			"id": "GS_FailuresToDiscordTrigger", "label": "Ground Station: Failures to Discord", "icon": "💬",
			"nina_type": "DaleGhent.NINA.GroundStation.DiscordWebhook.FailuresToDiscordWebhookTrigger, DaleGhent.NINA.GroundStation",
			"runner_item": "", "fields": [],
		},
		{
			"id": "GS_FailuresToEmailTrigger", "label": "Ground Station: Failures to Email", "icon": "✉",
			"nina_type": "DaleGhent.NINA.GroundStation.FailuresToEmailTrigger.FailuresToEmailTrigger, DaleGhent.NINA.GroundStation",
			"runner_item": "", "fields": [],
		},
		{
			"id": "GS_FailuresToMqttTrigger", "label": "Ground Station: Failures to MQTT", "icon": "📡",
			"nina_type": "DaleGhent.NINA.GroundStation.FailuresToMqttTrigger.FailuresToMqttTrigger, DaleGhent.NINA.GroundStation",
			"runner_item": "", "fields": [],
		},
	]
	for tr in trigs:
		var tid := str(tr["id"])
		_trigger_specs_cache[tid] = tr
		_trigger_order_cache.append(tid)


static func get_block_spec(type_id: String) -> Dictionary:
	_ensure_catalog()
	return _block_specs_cache.get(type_id, {})


static func get_condition_spec(cond_id: String) -> Dictionary:
	_ensure_catalog()
	return _condition_specs_cache.get(cond_id, {})


static func get_trigger_spec(trig_id: String) -> Dictionary:
	_ensure_catalog()
	return _trigger_specs_cache.get(trig_id, {})


static func get_addable_block_ids(category_filter: String = "all") -> Array[String]:
	_ensure_catalog()
	if category_filter == "" or category_filter == "all":
		return _block_order_cache.duplicate()
	var out: Array[String] = []
	for bid in _block_order_cache:
		var spec: Dictionary = _block_specs_cache[bid]
		if str(spec.get("category", "")) == category_filter:
			out.append(bid)
	return out


static func get_all_condition_ids() -> Array[String]:
	_ensure_catalog()
	return _condition_order_cache.duplicate()


static func get_all_trigger_ids() -> Array[String]:
	_ensure_catalog()
	return _trigger_order_cache.duplicate()


# --- Editable Node Constructors ---

static func create_block(type_id: String, param_overrides: Dictionary = {}, custom_name: String = "") -> Dictionary:
	_ensure_catalog()
	var spec: Dictionary = _block_specs_cache.get(type_id, _block_specs_cache["Annotation"])
	var params := {}
	for f in spec.get("fields", []):
		params[str(f["key"])] = f["default"]
	for k in param_overrides.keys():
		params[str(k)] = param_overrides[k]

	var kind := str(spec.get("kind", "item"))
	var node := {
		"uid": next_uid(kind),
		"kind": kind,
		"type_id": type_id,
		"name": custom_name if custom_name != "" else str(spec.get("label", type_id)),
		"enabled": true,
		"expanded": true,
		"error_behavior": 0,
		"attempts": 1,
		"params": params,
	}
	if kind == "container":
		node["strategy"] = str(spec.get("strategy", "Sequential"))
		node["conditions"] = []
		node["triggers"] = []
		node["items"] = []
		if type_id == "DeepSkyObjectContainer":
			node["panel_id"] = ""
			node["target"] = {
				"target_name": custom_name if custom_name != "" else "DSO Target",
				"ra_deg": 0.0,
				"dec_deg": 0.0,
				"pa_deg": 0.0,
			}
	return node


static func create_condition(cond_id: String, param_overrides: Dictionary = {}) -> Dictionary:
	_ensure_catalog()
	var spec: Dictionary = _condition_specs_cache.get(cond_id, _condition_specs_cache["LoopCondition"])
	var params := {}
	for f in spec.get("fields", []):
		params[str(f["key"])] = f["default"]
	for k in param_overrides.keys():
		params[str(k)] = param_overrides[k]
	return {
		"uid": next_uid("cond"),
		"kind": "condition",
		"type_id": cond_id,
		"name": str(spec.get("label", cond_id)),
		"enabled": true,
		"params": params,
	}


static func create_trigger(trig_id: String, param_overrides: Dictionary = {}) -> Dictionary:
	_ensure_catalog()
	var spec: Dictionary = _trigger_specs_cache.get(trig_id, _trigger_specs_cache["MeridianFlipTrigger"])
	var params := {}
	for f in spec.get("fields", []):
		params[str(f["key"])] = f["default"]
	for k in param_overrides.keys():
		params[str(k)] = param_overrides[k]
	return {
		"uid": next_uid("trig"),
		"kind": "trigger",
		"type_id": trig_id,
		"name": str(spec.get("label", trig_id)),
		"enabled": true,
		"params": params,
	}


static func clone_node_with_fresh_uids(node: Dictionary) -> Dictionary:
	var c := node.duplicate(true)
	_reseed_uids_recursive(c)
	return c


static func _reseed_uids_recursive(node: Dictionary) -> void:
	node["uid"] = next_uid(str(node.get("kind", "node")))
	for arr_key in ["conditions", "triggers", "items"]:
		if node.has(arr_key) and typeof(node[arr_key]) == TYPE_ARRAY:
			for child in node[arr_key]:
				if typeof(child) == TYPE_DICTIONARY:
					_reseed_uids_recursive(child)


# --- Sequence Builders from Skyframes Mosaic Plan ---

static func build_sequence_from_plan(plan: Dictionary, preset_id: String = "full_osc") -> Dictionary:
	var mosaic_name := str(plan.get("name", "Skyframes Mosaic")).strip_edges()
	if mosaic_name == "":
		mosaic_name = "Skyframes Mosaic"

	if preset_id == "simple":
		return _build_simple_target_set(plan, mosaic_name)

	var root := create_block("SequenceRootContainer", {}, "%s (Skyframes N.I.N.A. Sequence)" % mosaic_name)
	var start_area := create_block("StartAreaContainer", {}, "Sequence Start Area")
	var target_area := create_block("TargetAreaContainer", {}, "Sequence Target Area")
	var end_area := create_block("EndAreaContainer", {}, "Sequence End Area")

	# Start Area defaults
	var start_items: Array = start_area["items"]
	start_items.append(create_block("Annotation", {
		"Text": "Generated by Skyframes VR | Mosaic: %s | %d active panels" % [mosaic_name, _count_enabled_panels(plan)]
	}, "Skyframes Session Header"))
	if preset_id == "full_dome":
		start_items.append(create_block("WaitUntilSafe"))
		start_items.append(create_block("CoolCamera", { "Temperature": -10.0, "Duration": 5.0 }))
		start_items.append(create_block("UnparkScope"))
		start_items.append(create_block("OpenDomeShutter"))
		start_items.append(create_block("EnableDomeSynchronization"))
	else:
		start_items.append(create_block("CoolCamera", { "Temperature": -10.0, "Duration": 5.0 }))
		start_items.append(create_block("UnparkScope"))
	start_items.append(create_block("SetTracking", { "TrackingMode": "Sidereal" }))

	# Target Area global triggers & safety conditions
	var tgt_trigs: Array = target_area["triggers"]
	tgt_trigs.append(create_trigger("MeridianFlipTrigger"))
	tgt_trigs.append(create_trigger("RestoreGuiding"))
	if preset_id == "full_dome":
		(target_area["conditions"] as Array).append(create_condition("SafetyMonitorCondition"))
		tgt_trigs.append(create_trigger("SynchronizeDomeTrigger"))

	# Mosaic Panel DSO Containers
	var tgt_items: Array = target_area["items"]
	var panels: Array = plan.get("panels", [])
	if panels.is_empty():
		var fallback_dso := _build_panel_dso_node(mosaic_name, {
			"id": "P1", "label": "Panel 1",
			"ra_deg": float(plan.get("center_ra_deg", 0.0)),
			"dec_deg": float(plan.get("center_dec_deg", 0.0)),
			"pa_deg": float(plan.get("pa_deg", 0.0)),
		}, preset_id)
		tgt_items.append(fallback_dso)
	else:
		for p in panels:
			if typeof(p) != TYPE_DICTIONARY or not bool(p.get("enabled", true)):
				continue
			tgt_items.append(_build_panel_dso_node(mosaic_name, p, preset_id))

	# End Area defaults
	var end_items: Array = end_area["items"]
	end_items.append(create_block("StopGuiding"))
	if preset_id == "full_dome":
		end_items.append(create_block("DisableDomeSynchronization"))
		end_items.append(create_block("ParkScope"))
		end_items.append(create_block("CloseDomeShutter"))
		end_items.append(create_block("ParkDome"))
		end_items.append(create_block("WarmCamera", { "Duration": 5.0 }))
	else:
		end_items.append(create_block("WarmCamera", { "Duration": 5.0 }))
		end_items.append(create_block("ParkScope"))

	var root_items: Array = root["items"]
	root_items.append(start_area)
	root_items.append(target_area)
	root_items.append(end_area)
	return root


static func _build_simple_target_set(plan: Dictionary, mosaic_name: String) -> Dictionary:
	var root := create_block("SequentialContainer", {}, "%s (Skyframes Mosaic)" % mosaic_name)
	var items: Array = root["items"]
	var panels: Array = plan.get("panels", [])
	if panels.is_empty():
		items.append(_build_panel_dso_node(mosaic_name, {
			"id": "P1", "label": "Panel 1",
			"ra_deg": float(plan.get("center_ra_deg", 0.0)),
			"dec_deg": float(plan.get("center_dec_deg", 0.0)),
			"pa_deg": float(plan.get("pa_deg", 0.0)),
		}, "simple"))
	else:
		for p in panels:
			if typeof(p) != TYPE_DICTIONARY or not bool(p.get("enabled", true)):
				continue
			items.append(_build_panel_dso_node(mosaic_name, p, "simple"))
	return root


static func _build_panel_dso_node(mosaic_name: String, p: Dictionary, preset_id: String) -> Dictionary:
	var pid := str(p.get("id", "P1"))
	var plabel := str(p.get("label", pid))
	var ra_deg := float(p.get("ra_deg", 0.0))
	var dec_deg := float(p.get("dec_deg", 0.0))
	var pa_deg := float(p.get("pa_deg", 0.0))
	var title := "%s - %s" % [mosaic_name, plabel]

	var dso := create_block("DeepSkyObjectContainer", {}, title)
	dso["panel_id"] = pid
	dso["target"] = {
		"target_name": title,
		"ra_deg": ra_deg,
		"dec_deg": dec_deg,
		"pa_deg": snapped(pa_deg, 0.1),
	}

	var dso_items: Array = dso["items"]
	var ann := create_block("Annotation", {
		"Text": _format_panel_annotation_text(pid, ra_deg, dec_deg, pa_deg),
	}, "Panel Metadata")
	ann["is_panel_annotation"] = true
	dso_items.append(ann)

	dso_items.append(create_block("CenterAndRotate", {
		"Inherited": true,
		"PositionAngle": snapped(pa_deg, 0.1),
		"RA_deg": ra_deg,
		"Dec_deg": dec_deg,
	}))

	if preset_id == "simple":
		dso_items.append(create_block("SmartExposure", {
			"Iterations": 20, "ExposureTime": 180.0, "Filter": "Current",
			"ImageType": "LIGHT", "Binning": "1x1", "Gain": -1, "Offset": -1, "DitherEvery": 3,
		}, "Smart Exposure (Lights)"))
		return dso

	dso_items.append(create_block("StartGuiding", { "ForceCalibration": false }))
	dso_items.append(create_block("RunAutofocus"))

	var dso_trigs: Array = dso["triggers"]
	dso_trigs.append(create_trigger("AutofocusAfterHFRIncreaseTrigger", { "Amount": 8.0, "SampleSize": 5 }))

	if preset_id == "full_lrgb":
		dso_trigs.append(create_trigger("AutofocusAfterFilterChange"))
		for flt in [
			{ "f": "Luminance", "n": 24, "t": 120.0 },
			{ "f": "Red", "n": 12, "t": 120.0 },
			{ "f": "Green", "n": 12, "t": 120.0 },
			{ "f": "Blue", "n": 12, "t": 120.0 },
		]:
			dso_items.append(create_block("SmartExposure", {
				"Iterations": int(flt["n"]), "ExposureTime": float(flt["t"]), "Filter": str(flt["f"]),
				"ImageType": "LIGHT", "Binning": "1x1", "Gain": -1, "Offset": -1, "DitherEvery": 3,
			}, "Smart Exposure (%s)" % str(flt["f"])))
	elif preset_id == "full_sho":
		dso_trigs.append(create_trigger("AutofocusAfterFilterChange"))
		for flt in ["Ha", "OIII", "SII"]:
			dso_items.append(create_block("SmartExposure", {
				"Iterations": 15, "ExposureTime": 300.0, "Filter": flt,
				"ImageType": "LIGHT", "Binning": "1x1", "Gain": -1, "Offset": -1, "DitherEvery": 3,
			}, "Smart Exposure (%s)" % flt))
	else:
		dso_items.append(create_block("SmartExposure", {
			"Iterations": 20, "ExposureTime": 180.0, "Filter": "Current",
			"ImageType": "LIGHT", "Binning": "1x1", "Gain": -1, "Offset": -1, "DitherEvery": 3,
		}, "Smart Exposure (Lights)"))

	return dso


static func _format_panel_annotation_text(panel_id: String, ra_deg: float, dec_deg: float, pa_deg: float) -> String:
	return "Exported from Skyframes VR | Panel %s | RA %s Dec %s | PA %.1f deg" % [
		panel_id if panel_id != "" else "Target",
		AstroMath.format_ra_hms(ra_deg),
		AstroMath.format_dec_dms(dec_deg),
		pa_deg,
	]


static func _count_enabled_panels(plan: Dictionary) -> int:
	var cnt := 0
	for p in plan.get("panels", []):
		if typeof(p) == TYPE_DICTIONARY and bool(p.get("enabled", true)):
			cnt += 1
	return maxi(1, cnt)


# --- Bulk Mosaic Sync: Apply One Panel's Blocks / Conditions / Triggers to All Mosaic Panels ---

static func apply_panel_to_all_dso_panels(root_node: Dictionary, source_uid: String) -> int:
	var all_dsos: Array[Dictionary] = []
	_collect_dso_nodes(root_node, all_dsos)
	var src: Dictionary = {}
	for d in all_dsos:
		if str(d.get("uid", "")) == source_uid:
			src = d
			break
	if src.is_empty():
		return 0

	var updated_count := 0
	for dst in all_dsos:
		if str(dst.get("uid", "")) == source_uid:
			continue
		var tgt: Dictionary = dst.get("target", {})
		var dst_ra := float(tgt.get("ra_deg", 0.0))
		var dst_dec := float(tgt.get("dec_deg", 0.0))
		var dst_pa := float(tgt.get("pa_deg", 0.0))
		var dst_pid := str(dst.get("panel_id", ""))

		var new_conds: Array = []
		for c in src.get("conditions", []):
			if typeof(c) == TYPE_DICTIONARY:
				new_conds.append(clone_node_with_fresh_uids(c))
		dst["conditions"] = new_conds

		var new_trigs: Array = []
		for tr in src.get("triggers", []):
			if typeof(tr) == TYPE_DICTIONARY:
				new_trigs.append(clone_node_with_fresh_uids(tr))
		dst["triggers"] = new_trigs

		var new_items: Array = []
		for it in src.get("items", []):
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var cloned := clone_node_with_fresh_uids(it)
			_adapt_cloned_item_to_target(cloned, dst_pid, dst_ra, dst_dec, dst_pa)
			new_items.append(cloned)
		dst["items"] = new_items
		updated_count += 1

	return updated_count


static func _collect_dso_nodes(node: Dictionary, out_dsos: Array[Dictionary]) -> void:
	if str(node.get("type_id", "")) == "DeepSkyObjectContainer":
		out_dsos.append(node)
	for child in node.get("items", []):
		if typeof(child) == TYPE_DICTIONARY:
			_collect_dso_nodes(child, out_dsos)


static func _adapt_cloned_item_to_target(node: Dictionary, panel_id: String, ra_deg: float, dec_deg: float, pa_deg: float) -> void:
	var tid := str(node.get("type_id", ""))
	var params: Dictionary = node.get("params", {})
	if tid == "Annotation":
		var txt := str(params.get("Text", ""))
		if bool(node.get("is_panel_annotation", false)) or txt.begins_with("Exported from Skyframes VR | Panel"):
			params["Text"] = _format_panel_annotation_text(panel_id, ra_deg, dec_deg, pa_deg)
	elif tid in ["CenterAndRotate", "Center", "SolveAndRotate", "SlewScopeToRaDec"]:
		if bool(params.get("Inherited", true)):
			if params.has("RA_deg"):
				params["RA_deg"] = ra_deg
			if params.has("Dec_deg"):
				params["Dec_deg"] = dec_deg
			if params.has("PositionAngle"):
				params["PositionAngle"] = snapped(pa_deg, 0.1)
	for child in node.get("items", []):
		if typeof(child) == TYPE_DICTIONARY:
			_adapt_cloned_item_to_target(child, panel_id, ra_deg, dec_deg, pa_deg)


# --- Sequence Telemetry & Dynamic Height Estimation ---

static func compute_sequence_stats(root_node: Dictionary) -> Dictionary:
	var stats := {
		"dso_count": 0,
		"block_count": 0,
		"condition_count": 0,
		"trigger_count": 0,
		"total_exposures": 0,
		"total_exposure_sec": 0.0,
		"visible_rows": 1,
	}
	_accumulate_stats(root_node, 1, stats)
	return stats


static func _accumulate_stats(node: Dictionary, loop_mult: int, stats: Dictionary) -> void:
	if not bool(node.get("enabled", true)):
		stats["visible_rows"] = int(stats["visible_rows"]) + 1
		return

	var tid := str(node.get("type_id", ""))
	var kind := str(node.get("kind", "item"))
	stats["visible_rows"] = int(stats["visible_rows"]) + 1

	if kind == "container":
		if tid == "DeepSkyObjectContainer":
			stats["dso_count"] = int(stats["dso_count"]) + 1
			stats["visible_rows"] = int(stats["visible_rows"]) + 1
		if not (tid in ["SequenceRootContainer", "StartAreaContainer", "TargetAreaContainer", "EndAreaContainer"]):
			stats["block_count"] = int(stats["block_count"]) + 1

		var local_mult := loop_mult
		var conds: Array = node.get("conditions", [])
		var trigs: Array = node.get("triggers", [])
		var items: Array = node.get("items", [])

		for c in conds:
			if typeof(c) == TYPE_DICTIONARY and bool(c.get("enabled", true)):
				stats["condition_count"] = int(stats["condition_count"]) + 1
				if str(c.get("type_id", "")) == "LoopCondition":
					local_mult *= maxi(1, int((c.get("params", {}) as Dictionary).get("Iterations", 1)))
		for tr in trigs:
			if typeof(tr) == TYPE_DICTIONARY and bool(tr.get("enabled", true)):
				stats["trigger_count"] = int(stats["trigger_count"]) + 1

		if bool(node.get("expanded", true)):
			stats["visible_rows"] = int(stats["visible_rows"]) + conds.size() + trigs.size() + 1
			for child in items:
				if typeof(child) == TYPE_DICTIONARY:
					_accumulate_stats(child, local_mult, stats)
	else:
		stats["block_count"] = int(stats["block_count"]) + 1
		var p: Dictionary = node.get("params", {})
		if tid in ["SmartExposure", "TakeManyExposures"]:
			var iters := maxi(1, int(p.get("Iterations", 1))) * loop_mult
			var exp_s := maxf(0.0, float(p.get("ExposureTime", 0.0)))
			stats["total_exposures"] = int(stats["total_exposures"]) + iters
			stats["total_exposure_sec"] = float(stats["total_exposure_sec"]) + float(iters) * exp_s
		elif tid in ["TakeExposure", "TakeSubframeExposure"]:
			var exp_s := maxf(0.0, float(p.get("ExposureTime", 0.0)))
			stats["total_exposures"] = int(stats["total_exposures"]) + loop_mult
			stats["total_exposure_sec"] = float(stats["total_exposure_sec"]) + float(loop_mult) * exp_s


static func format_duration_hms(total_sec: float) -> String:
	var s := maxi(0, int(round(total_sec)))
	var h := s / 3600
	var m := (s % 3600) / 60
	var rem_s := s % 60
	if h > 0:
		return "%dh %02dm" % [h, m]
	if m > 0:
		return "%dm %02ds" % [m, rem_s]
	return "%ds" % rem_s


# --- N.I.N.A. 3.x Newtonsoft.Json Compiler ---

static func compile_to_nina_dict(root_node: Dictionary) -> Dictionary:
	_ensure_catalog()
	var next_id := [1]
	var alloc_id := func() -> String:
		var s := str(next_id[0])
		next_id[0] += 1
		return s
	return _compile_container(root_node, "", alloc_id, Vector3.ZERO)


static func _make_input_coordinates_dict(ra_deg: float, dec_deg: float, alloc_id: Callable) -> Dictionary:
	var hms := AstroMath.ra_to_hms_dict(ra_deg)
	var dms := AstroMath.dec_to_dms_dict(dec_deg)
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Astrometry.InputCoordinates, NINA.Astrometry",
		"RAHours": int(hms["hours"]),
		"RAMinutes": int(hms["minutes"]),
		"RASeconds": snapped(float(hms["seconds"]), 0.01),
		"NegativeDec": bool(dms["negative"]),
		"DecDegrees": int(dms["degrees"]),
		"DecMinutes": int(dms["minutes"]),
		"DecSeconds": snapped(float(dms["seconds"]), 0.01),
	}


static func _make_topocentric_coordinates_dict(alt_deg: float, az_deg: float, alloc_id: Callable) -> Dictionary:
	var alt_dms := AstroMath.dec_to_dms_dict(clampf(alt_deg, 0.0, 90.0))
	var az_dms := AstroMath.dec_to_dms_dict(clampf(AstroMath.wrap_deg_360(az_deg), 0.0, 360.0))
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Astrometry.InputTopocentricCoordinates, NINA.Astrometry",
		"AzDegrees": int(absf(az_deg)),
		"AzMinutes": int(az_dms["minutes"]),
		"AzSeconds": snapped(float(az_dms["seconds"]), 0.01),
		"AltDegrees": int(alt_dms["degrees"]),
		"AltMinutes": int(alt_dms["minutes"]),
		"AltSeconds": snapped(float(alt_dms["seconds"]), 0.01),
	}


static func _make_binning_dict(bin_str: String, alloc_id: Callable) -> Dictionary:
	var bx := 1
	var by := 1
	var parts := bin_str.to_lower().split("x")
	if parts.size() >= 2:
		bx = clampi(parts[0].to_int(), 1, 8)
		by = clampi(parts[1].to_int(), 1, 8)
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Core.Model.Equipment.BinningMode, NINA.Core",
		"X": bx,
		"Y": by,
	}


static func _make_filter_info_variant(filter_name: String, alloc_id: Callable) -> Variant:
	var clean := filter_name.strip_edges()
	if clean == "" or clean == "Current" or clean == "None":
		return null
	var pos := maxi(0, FILTER_PRESETS.find(clean) - 1)
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Core.Model.Equipment.FilterInfo, NINA.Core",
		"_name": clean,
		"_focusOffset": 0,
		"_position": pos,
		"_autoFocusExposureTime": -1.0,
		"_autoFocusFilter": false,
		"FlatWizardFilterSettings": {
			"$id": alloc_id.call(),
			"$type": "NINA.Core.Model.Equipment.FlatWizardFilterSettings, NINA.Core",
			"FlatWizardMode": 0,
			"HistogramMeanTarget": 0.5,
			"HistogramTolerance": 0.1,
			"MaxFlatExposureTime": 30.0,
			"MinFlatExposureTime": 0.01,
			"MaxAbsoluteFlatDeviceBrightness": 255,
			"MinAbsoluteFlatDeviceBrightness": 0,
			"Gain": -1,
			"Offset": -1,
			"Binning": _make_binning_dict("1x1", alloc_id),
		},
		"_autoFocusBinning": _make_binning_dict("1x1", alloc_id),
		"_autoFocusGain": -1,
		"_autoFocusOffset": -1,
	}


static func _make_datetime_provider_dict(provider_key: String, alloc_id: Callable) -> Dictionary:
	var cls_name := "TimeProvider"
	match provider_key:
		"Sunset": cls_name = "SunsetProvider"
		"CivilDusk": cls_name = "CivilDuskProvider"
		"NauticalDusk": cls_name = "NauticalDuskProvider"
		"Dusk": cls_name = "DuskProvider"
		"Meridian": cls_name = "MeridianProvider"
		"Dawn": cls_name = "DawnProvider"
		"NauticalDawn": cls_name = "NauticalDawnProvider"
		"CivilDawn": cls_name = "CivilDawnProvider"
		"Sunrise": cls_name = "SunriseProvider"
		_: cls_name = "TimeProvider"
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Sequencer.Utility.DateTimeProvider.%s, NINA.Sequencer" % cls_name,
	}


static func _comparator_to_int(cmp_str: String) -> int:
	# NINA ComparisonOperatorEnum: LESS_THAN=0, LESS_THAN_OR_EQUAL=1, EQUALS=2, GREATER_THAN_OR_EQUAL=3, GREATER_THAN=4
	match cmp_str:
		"<": return 0
		"<=": return 1
		"==": return 2
		">=": return 3
		">": return 4
	return 1


static func _make_wait_loop_data(offset_deg: float, cmp_str: String, ctx_coords: Vector3, alloc_id: Callable) -> Dictionary:
	return {
		"$id": alloc_id.call(),
		"$type": "NINA.Sequencer.SequenceItem.Utility.WaitLoopData, NINA.Sequencer",
		"Coordinates": _make_input_coordinates_dict(ctx_coords.x, ctx_coords.y, alloc_id),
		"Offset": offset_deg,
		"Comparator": _comparator_to_int(cmp_str),
	}


static func _compile_container(node: Dictionary, parent_id: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	var tid := str(node.get("type_id", "SequentialContainer"))
	var spec: Dictionary = _block_specs_cache.get(tid, _block_specs_cache["SequentialContainer"])
	var cid: String = alloc_id.call()

	var local_ctx := ctx_coords
	var target_dict: Dictionary = {}
	if tid == "DeepSkyObjectContainer":
		var tgt: Dictionary = node.get("target", {})
		var ra := float(tgt.get("ra_deg", 0.0))
		var dec := float(tgt.get("dec_deg", 0.0))
		var pa: float = snappedf(AstroMath.wrap_deg_360(float(tgt.get("pa_deg", 0.0))), 0.1)
		var tname := str(tgt.get("target_name", node.get("name", "DSO Target")))
		local_ctx = Vector3(ra, dec, pa)
		target_dict = {
			"$id": alloc_id.call(),
			"$type": "NINA.Astrometry.InputTarget, NINA.Astrometry",
			"Expanded": true,
			"TargetName": tname,
			"PositionAngle": pa,
			"InputCoordinates": _make_input_coordinates_dict(ra, dec, alloc_id),
		}

	var cond_id: String = alloc_id.call()
	var items_id: String = alloc_id.call()
	var trig_id: String = alloc_id.call()

	var cond_vals: Array = []
	for c in node.get("conditions", []):
		if typeof(c) == TYPE_DICTIONARY and bool(c.get("enabled", true)):
			cond_vals.append(_compile_condition(c, cid, alloc_id, local_ctx))

	var item_vals: Array = []
	for it in node.get("items", []):
		if typeof(it) == TYPE_DICTIONARY and bool(it.get("enabled", true)):
			if str(it.get("kind", "item")) == "container":
				item_vals.append(_compile_container(it, cid, alloc_id, local_ctx))
			else:
				item_vals.append(_compile_item(it, cid, alloc_id, local_ctx))

	var trig_vals: Array = []
	for tr in node.get("triggers", []):
		if typeof(tr) == TYPE_DICTIONARY and bool(tr.get("enabled", true)):
			trig_vals.append(_compile_trigger(tr, cid, alloc_id, local_ctx))

	var strat_type := PAR_STRATEGY_TYPE if str(node.get("strategy", spec.get("strategy", "Sequential"))) == "Parallel" else SEQ_STRATEGY_TYPE
	var out := {
		"$id": cid,
		"$type": str(spec.get("nina_type", "NINA.Sequencer.Container.SequentialContainer, NINA.Sequencer")),
		"Strategy": { "$type": strat_type },
		"Name": str(node.get("name", spec.get("label", tid))),
		"Conditions": {
			"$id": cond_id,
			"$type": COL_CONDITIONS_TYPE,
			"$values": cond_vals,
		},
		"IsExpanded": bool(node.get("expanded", true)),
		"Items": {
			"$id": items_id,
			"$type": COL_ITEMS_TYPE,
			"$values": item_vals,
		},
		"Triggers": {
			"$id": trig_id,
			"$type": COL_TRIGGERS_TYPE,
			"$values": trig_vals,
		},
		"Parent": { "$ref": parent_id } if parent_id != "" else null,
		"ErrorBehavior": int(node.get("error_behavior", 0)),
		"Attempts": maxi(1, int(node.get("attempts", 1))),
	}

	if tid == "DeepSkyObjectContainer":
		out["Target"] = target_dict
		out["ExposureInfoListExpanded"] = false
		out["ExposureInfoList"] = {
			"$id": alloc_id.call(),
			"$type": COL_EXPOSURE_INFO_TYPE,
			"$values": [],
		}
	var p: Dictionary = node.get("params", {})
	if tid in ["ConditionalContainer", "PU_IfContainer"]:
		out["Predicate"] = str(p.get("Predicate", "true"))
	elif tid == "LinkedTemplateContainer":
		out["TemplatePath"] = str(p.get("TemplatePath", ""))
	elif tid == "PU_TemplateByReference":
		out["TemplateName"] = str(p.get("TemplateName", ""))

	return out


static func _compile_condition(cond: Dictionary, parent_id: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	var cid_type := str(cond.get("type_id", "LoopCondition"))
	var spec: Dictionary = _condition_specs_cache.get(cid_type, _condition_specs_cache["LoopCondition"])
	var p: Dictionary = cond.get("params", {})
	var id_str: String = alloc_id.call()
	var out := {
		"$id": id_str,
		"$type": str(spec["nina_type"]),
		"Parent": { "$ref": parent_id },
	}
	match cid_type:
		"LoopCondition":
			out["CompletedIterations"] = 0
			out["Iterations"] = maxi(1, int(p.get("Iterations", 1)))
		"TimeCondition":
			out["Hours"] = clampi(int(p.get("Hours", 4)), 0, 23)
			out["Minutes"] = clampi(int(p.get("Minutes", 0)), 0, 59)
			out["MinutesOffset"] = int(p.get("MinutesOffset", 0))
			out["Seconds"] = 0
			out["SelectedProvider"] = _make_datetime_provider_dict(str(p.get("Provider", "Dawn")), alloc_id)
		"TimeSpanCondition":
			out["Hours"] = maxi(0, int(p.get("Hours", 1)))
			out["Minutes"] = clampi(int(p.get("Minutes", 0)), 0, 59)
			out["Seconds"] = clampi(int(p.get("Seconds", 0)), 0, 59)
		"AltitudeCondition", "AboveHorizonCondition":
			out["HasDsoParent"] = bool(p.get("HasDsoParent", true))
			out["Data"] = _make_wait_loop_data(float(p.get("Offset", 20.0)), ">=", ctx_coords, alloc_id)
		"MoonAltitudeCondition", "SunAltitudeCondition":
			out["Data"] = _make_wait_loop_data(float(p.get("Offset", 0.0)), str(p.get("Comparator", "<=")), ctx_coords, alloc_id)
		"MoonIlluminationCondition":
			out["UserMoonIllumination"] = clampf(float(p.get("UserMoonIllumination", 50.0)), 0.0, 100.0)
			out["Comparator"] = _comparator_to_int(str(p.get("Comparator", "<=")))
		"LoopWhile":
			out["Predicate"] = str(p.get("Predicate", "true"))
	return out


static func _make_trigger_runner(runner_item_type: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	var r_id: String = alloc_id.call()
	var r_cond_id: String = alloc_id.call()
	var r_items_id: String = alloc_id.call()
	var r_trig_id: String = alloc_id.call()
	var inner_items: Array = []
	if runner_item_type != "" and _block_specs_cache.has(runner_item_type):
		var dummy := create_block(runner_item_type)
		inner_items.append(_compile_item(dummy, r_id, alloc_id, ctx_coords))
	return {
		"$id": r_id,
		"$type": "NINA.Sequencer.Container.SequentialContainer, NINA.Sequencer",
		"Strategy": { "$type": SEQ_STRATEGY_TYPE },
		"Name": null,
		"Conditions": { "$id": r_cond_id, "$type": COL_CONDITIONS_TYPE, "$values": [] },
		"IsExpanded": true,
		"Items": { "$id": r_items_id, "$type": COL_ITEMS_TYPE, "$values": inner_items },
		"Triggers": { "$id": r_trig_id, "$type": COL_TRIGGERS_TYPE, "$values": [] },
		"Parent": null,
		"ErrorBehavior": 0,
		"Attempts": 1,
	}


static func _compile_trigger(trig: Dictionary, parent_id: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	var tid := str(trig.get("type_id", "MeridianFlipTrigger"))
	var spec: Dictionary = _trigger_specs_cache.get(tid, _trigger_specs_cache["MeridianFlipTrigger"])
	var p: Dictionary = trig.get("params", {})
	var id_str: String = alloc_id.call()
	var out := {
		"$id": id_str,
		"$type": str(spec["nina_type"]),
		"Parent": { "$ref": parent_id },
		"TriggerRunner": _make_trigger_runner(str(spec.get("runner_item", "")), alloc_id, ctx_coords),
	}
	match tid:
		"CenterAfterDriftTrigger":
			out["Coordinates"] = _make_input_coordinates_dict(ctx_coords.x, ctx_coords.y, alloc_id)
			out["DistanceArcMinutes"] = maxf(0.1, float(p.get("DistanceArcMinutes", 2.0)))
			out["AfterExposures"] = maxi(1, int(p.get("AfterExposures", 3)))
		"DitherAfterExposures", "AutofocusAfterExposures":
			out["AfterExposures"] = maxi(1, int(p.get("AfterExposures", 3)))
		"AutofocusAfterHFRIncreaseTrigger":
			out["Amount"] = maxf(0.5, float(p.get("Amount", 8.0)))
			out["SampleSize"] = maxi(3, int(p.get("SampleSize", 5)))
		"AutofocusAfterTemperatureChangeTrigger", "AutofocusAfterTimeTrigger":
			out["Amount"] = maxf(0.1, float(p.get("Amount", 2.0)))
		"ReconnectTrigger":
			out["SelectedDevice"] = str(p.get("SelectedDevice", "Camera"))
	return out


static func _compile_item(item: Dictionary, parent_id: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	var tid := str(item.get("type_id", "Annotation"))
	var spec: Dictionary = _block_specs_cache.get(tid, _block_specs_cache["Annotation"])
	var p: Dictionary = item.get("params", {})
	var err_b := int(item.get("error_behavior", 0))
	var att := maxi(1, int(item.get("attempts", 1)))

	# Special immutable composite containers in N.I.N.A. 3.x: SmartExposure, TakeManyExposures, and Flat wizards!
	if tid == "SmartExposure":
		return _compile_smart_exposure(item, p, parent_id, alloc_id, ctx_coords)
	if tid == "TakeManyExposures":
		return _compile_take_many_exposures(item, p, parent_id, alloc_id)
	if tid in ["AutoExposureFlat", "AutoBrightnessFlat", "SkyFlat", "TrainedFlatExposure", "TrainedDarkFlatExposure"]:
		return _compile_flat_container(item, tid, spec, p, parent_id, alloc_id)

	var id_str: String = alloc_id.call()
	var nina_type := str(spec.get("nina_type", "NINA.Sequencer.SequenceItem.Utility.Annotation, NINA.Sequencer"))
	if tid == "CustomRawBlock":
		var custom_t := str(p.get("CustomType", "")).strip_edges()
		if custom_t != "":
			nina_type = custom_t

	var out := {
		"$id": id_str,
		"$type": nina_type,
		"Name": str(item.get("name", spec.get("label", tid))),
		"Parent": { "$ref": parent_id },
		"ErrorBehavior": err_b,
		"Attempts": att,
	}

	match tid:
		"TakeExposure":
			out["ExposureTime"] = maxf(0.0, float(p.get("ExposureTime", 60.0)))
			out["Gain"] = int(p.get("Gain", -1))
			out["Offset"] = int(p.get("Offset", -1))
			out["Binning"] = _make_binning_dict(str(p.get("Binning", "1x1")), alloc_id)
			out["ImageType"] = str(p.get("ImageType", "LIGHT"))
			out["ExposureCount"] = 0
		"TakeSubframeExposure":
			out["ROI"] = clampf(float(p.get("ROI", 0.5)), 0.05, 1.0)
			out["ExposureTime"] = maxf(0.0, float(p.get("ExposureTime", 10.0)))
			out["Gain"] = int(p.get("Gain", -1))
			out["Offset"] = int(p.get("Offset", -1))
			out["Binning"] = _make_binning_dict(str(p.get("Binning", "1x1")), alloc_id)
			out["ImageType"] = str(p.get("ImageType", "SNAPSHOT"))
			out["ExposureCount"] = 0
		"CoolCamera":
			out["Temperature"] = float(p.get("Temperature", -10.0))
			out["Duration"] = maxf(0.0, float(p.get("Duration", 5.0)))
		"WarmCamera":
			out["Duration"] = maxf(0.0, float(p.get("Duration", 5.0)))
		"DewHeater", "ToggleLight":
			out["OnOff"] = bool(p.get("OnOff", true))
		"SetReadoutMode":
			out["Mode"] = maxi(0, int(p.get("Mode", 0)))
		"SetUSBLimit":
			out["USBLimit"] = clampi(int(p.get("USBLimit", 40)), 0, 100)
		"SwitchFilter":
			out["Filter"] = _make_filter_info_variant(str(p.get("Filter", "Luminance")), alloc_id)
		"MoveFocuserAbsolute":
			out["Position"] = maxi(0, int(p.get("Position", 10000)))
		"MoveFocuserRelative":
			out["RelativePosition"] = int(p.get("RelativePosition", 50))
		"MoveFocuserByTemperature":
			out["Slope"] = float(p.get("Slope", 0.0))
			out["Intercept"] = float(p.get("Intercept", 10000.0))
			out["Absolute"] = bool(p.get("Absolute", true))
		"CenterAndRotate":
			var inh := bool(p.get("Inherited", true))
			var ra := ctx_coords.x if inh else float(p.get("RA_deg", 0.0))
			var dec := ctx_coords.y if inh else float(p.get("Dec_deg", 0.0))
			var pa := ctx_coords.z if inh else float(p.get("PositionAngle", 0.0))
			out["Inherited"] = inh
			out["PositionAngle"] = snapped(AstroMath.wrap_deg_360(pa), 0.1)
			out["Coordinates"] = _make_input_coordinates_dict(ra, dec, alloc_id)
		"Center", "SlewScopeToRaDec":
			var inh_c := bool(p.get("Inherited", true))
			var ra_c := ctx_coords.x if inh_c else float(p.get("RA_deg", 0.0))
			var dec_c := ctx_coords.y if inh_c else float(p.get("Dec_deg", 0.0))
			out["Inherited"] = inh_c
			out["Coordinates"] = _make_input_coordinates_dict(ra_c, dec_c, alloc_id)
		"SolveAndRotate":
			var inh_r := bool(p.get("Inherited", true))
			var pa_r := ctx_coords.z if inh_r else float(p.get("PositionAngle", 0.0))
			out["Inherited"] = inh_r
			out["PositionAngle"] = snapped(AstroMath.wrap_deg_360(pa_r), 0.1)
		"SlewScopeToAltAz":
			out["Coordinates"] = _make_topocentric_coordinates_dict(float(p.get("Alt_deg", 45.0)), float(p.get("Az_deg", 180.0)), alloc_id)
		"SetTracking":
			var trk_idx := maxi(0, TRACKING_MODES.find(str(p.get("TrackingMode", "Sidereal"))))
			out["TrackingMode"] = trk_idx
		"StartGuiding":
			out["ForceCalibration"] = bool(p.get("ForceCalibration", false))
		"MoveRotatorMechanical":
			out["MechanicalPosition"] = snapped(AstroMath.wrap_deg_360(float(p.get("MechanicalPosition", 0.0))), 0.1)
		"SetBrightness":
			out["Brightness"] = maxi(0, int(p.get("Brightness", 128)))
		"SlewDomeAzimuth":
			out["AzimuthDegrees"] = snapped(AstroMath.wrap_deg_360(float(p.get("AzimuthDegrees", 180.0))), 0.1)
		"ConnectEquipment", "DisconnectEquipment":
			out["SelectedDevice"] = str(p.get("SelectedDevice", "Camera"))
		"SwitchProfile":
			out["SelectedProfileId"] = str(p.get("SelectedProfileId", ""))
			out["Reconnect"] = bool(p.get("Reconnect", true))
		"SetSwitchValue":
			out["SwitchIndex"] = maxi(0, int(p.get("SwitchIndex", 0)))
			out["Value"] = float(p.get("Value", 1.0))
		"Annotation", "MessageBox":
			out["Text"] = str(p.get("Text", ""))
		"ExternalScript":
			out["Script"] = str(p.get("Script", ""))
		"SaveSequence":
			out["FilePath"] = str(p.get("FilePath", ""))
		"WaitForTime":
			out["Hours"] = clampi(int(p.get("Hours", 22)), 0, 23)
			out["Minutes"] = clampi(int(p.get("Minutes", 0)), 0, 59)
			out["MinutesOffset"] = int(p.get("MinutesOffset", 0))
			out["Seconds"] = 0
			out["SelectedProvider"] = _make_datetime_provider_dict(str(p.get("Provider", "Dusk")), alloc_id)
		"WaitForTimeSpan":
			out["Time"] = maxf(0.0, float(p.get("Time", 30.0)))
		"WaitForAltitude":
			out["HasDsoParent"] = bool(p.get("HasDsoParent", true))
			out["AboveOrBelow"] = str(p.get("Comparator", ">="))
			out["Data"] = _make_wait_loop_data(float(p.get("Offset", 25.0)), str(p.get("Comparator", ">=")), ctx_coords, alloc_id)
		"WaitUntilAboveHorizon":
			out["HasDsoParent"] = bool(p.get("HasDsoParent", true))
			out["Data"] = _make_wait_loop_data(float(p.get("Offset", 0.0)), ">=", ctx_coords, alloc_id)
		"WaitForMoonAltitude", "WaitForSunAltitude":
			out["Data"] = _make_wait_loop_data(float(p.get("Offset", 0.0)), str(p.get("Comparator", "<=")), ctx_coords, alloc_id)
		"WaitUntil":
			out["Predicate"] = str(p.get("Predicate", "true"))
		"Variable", "GlobalVariable", "Constant":
			out["Identifier"] = str(p.get("Identifier", "var1"))
			out["Definition"] = str(p.get("Definition", "0"))
		"ResetVariable":
			out["Variable"] = str(p.get("Variable", "var1"))
			out["Expression"] = str(p.get("Expression", "0"))
		"PU_SetVariable":
			out["Identifier"] = str(p.get("Identifier", "var1"))
			out["OriginalDefinition"] = str(p.get("OriginalDefinition", "0"))
		"PU_WaitIndefinitely":
			out["Time"] = 0
		"PU_AddImagePattern":
			out["Key"] = str(p.get("Key", "MOSAIC"))
			out["Value"] = str(p.get("Value", "Skyframes"))
		"GS_SendToPushover":
			out["Title"] = str(p.get("Title", "Skyframes Mosaic"))
			out["Message"] = str(p.get("Message", ""))
			out["Priority"] = 0
			out["NotificationSound"] = 0
		"GS_SendToTelegram":
			out["Message"] = str(p.get("Message", ""))
			out["DoNotNotify"] = bool(p.get("DoNotNotify", false))
		"GS_SendToDiscord":
			out["Message"] = str(p.get("Message", ""))
			out["EmbedTitle"] = str(p.get("EmbedTitle", ""))
			out["EmbedText"] = ""
		"GS_SendToEmail":
			out["Recipient"] = str(p.get("Recipient", ""))
			out["Subject"] = str(p.get("Subject", ""))
			out["Body"] = str(p.get("Body", ""))
		"GS_SendToSlack", "GS_SendToTTS":
			out["Message"] = str(p.get("Message", ""))
		"GS_SendToMqtt":
			out["Topic"] = str(p.get("Topic", "observatory/nina/status"))
			out["Payload"] = str(p.get("Payload", ""))
			out["QoS"] = 0
			out["Retain"] = bool(p.get("Retain", false))
		"GS_SendToNtfy":
			out["Title"] = str(p.get("Title", "N.I.N.A."))
			out["Message"] = str(p.get("Message", ""))
			out["Tags"] = str(p.get("Tags", ""))
			out["Priority"] = 3
		"GS_HttpClient":
			var m_str := str(p.get("HttpMethod", "POST"))
			out["HttpMethod"] = 1 if m_str == "POST" else (2 if m_str == "PUT" else 0)
			out["HttpUri"] = str(p.get("HttpUri", ""))
			out["HttpPostContentType"] = "application/json"
			out["HttpPostBody"] = str(p.get("HttpPostBody", ""))
			out["HttpClientDescription"] = str(item.get("name", "Webhook"))
			out["HttpAuthUsername"] = ""
		"CustomRawBlock":
			var extra_str := str(p.get("ExtraJson", "{}")).strip_edges()
			if extra_str != "":
				var parsed = JSON.parse_string(extra_str)
				if typeof(parsed) == TYPE_DICTIONARY:
					for ek in (parsed as Dictionary).keys():
						var eks := str(ek)
						if eks not in ["$id", "$type", "Parent"]:
							out[eks] = parsed[ek]

	return out


static func _compile_smart_exposure(item: Dictionary, p: Dictionary, parent_id: String, alloc_id: Callable, ctx_coords: Vector3) -> Dictionary:
	## Compiles N.I.N.A. 3.x SmartExposure with its mandatory internal 4-child layout:
	## Items=[SwitchFilter, TakeExposure], Conditions=[LoopCondition], Triggers=[DitherAfterExposures].
	var se_id: String = alloc_id.call()
	var cond_col_id: String = alloc_id.call()
	var loop_id: String = alloc_id.call()
	var items_col_id: String = alloc_id.call()
	var sw_id: String = alloc_id.call()
	var te_id: String = alloc_id.call()
	var trig_col_id: String = alloc_id.call()
	var dith_trig_id: String = alloc_id.call()

	var err_b := int(item.get("error_behavior", 0))
	var att := maxi(1, int(item.get("attempts", 1)))
	var iters := maxi(1, int(p.get("Iterations", 20)))
	var dither_every := maxi(0, int(p.get("DitherEvery", 3)))

	return {
		"$id": se_id,
		"$type": "NINA.Sequencer.SequenceItem.Imaging.SmartExposure, NINA.Sequencer",
		"ErrorBehavior": err_b,
		"Attempts": att,
		"Iterations": iters,
		"Strategy": { "$type": SEQ_STRATEGY_TYPE },
		"Name": str(item.get("name", "Smart Exposure")),
		"Conditions": {
			"$id": cond_col_id,
			"$type": COL_CONDITIONS_TYPE,
			"$values": [
				{
					"$id": loop_id,
					"$type": "NINA.Sequencer.Conditions.LoopCondition, NINA.Sequencer",
					"CompletedIterations": 0,
					"Iterations": iters,
					"Parent": { "$ref": se_id },
				},
			],
		},
		"IsExpanded": false,
		"Items": {
			"$id": items_col_id,
			"$type": COL_ITEMS_TYPE,
			"$values": [
				{
					"$id": sw_id,
					"$type": "NINA.Sequencer.SequenceItem.FilterWheel.SwitchFilter, NINA.Sequencer",
					"Filter": _make_filter_info_variant(str(p.get("Filter", "Current")), alloc_id),
					"Name": "Switch Filter",
					"Parent": { "$ref": se_id },
					"ErrorBehavior": err_b,
					"Attempts": att,
				},
				{
					"$id": te_id,
					"$type": "NINA.Sequencer.SequenceItem.Imaging.TakeExposure, NINA.Sequencer",
					"ExposureTime": maxf(0.0, float(p.get("ExposureTime", 180.0))),
					"Gain": int(p.get("Gain", -1)),
					"Offset": int(p.get("Offset", -1)),
					"Binning": _make_binning_dict(str(p.get("Binning", "1x1")), alloc_id),
					"ImageType": str(p.get("ImageType", "LIGHT")),
					"ExposureCount": 0,
					"Name": "Take Exposure",
					"Parent": { "$ref": se_id },
					"ErrorBehavior": err_b,
					"Attempts": att,
				},
			],
		},
		"Triggers": {
			"$id": trig_col_id,
			"$type": COL_TRIGGERS_TYPE,
			"$values": [
				{
					"$id": dith_trig_id,
					"$type": "NINA.Sequencer.Trigger.Guider.DitherAfterExposures, NINA.Sequencer",
					"AfterExposures": dither_every,
					"Name": "Dither After Exposures",
					"Parent": { "$ref": se_id },
					"TriggerRunner": _make_trigger_runner("Dither", alloc_id, ctx_coords),
				},
			],
		},
		"Parent": { "$ref": parent_id },
	}


static func _compile_take_many_exposures(item: Dictionary, p: Dictionary, parent_id: String, alloc_id: Callable) -> Dictionary:
	var tm_id: String = alloc_id.call()
	var cond_col_id: String = alloc_id.call()
	var loop_id: String = alloc_id.call()
	var items_col_id: String = alloc_id.call()
	var te_id: String = alloc_id.call()
	var trig_col_id: String = alloc_id.call()
	var err_b := int(item.get("error_behavior", 0))
	var att := maxi(1, int(item.get("attempts", 1)))
	var iters := maxi(1, int(p.get("Iterations", 10)))

	return {
		"$id": tm_id,
		"$type": "NINA.Sequencer.SequenceItem.Imaging.TakeManyExposures, NINA.Sequencer",
		"ErrorBehavior": err_b,
		"Attempts": att,
		"Strategy": { "$type": SEQ_STRATEGY_TYPE },
		"Name": str(item.get("name", "Take Many Exposures")),
		"Conditions": {
			"$id": cond_col_id,
			"$type": COL_CONDITIONS_TYPE,
			"$values": [
				{
					"$id": loop_id,
					"$type": "NINA.Sequencer.Conditions.LoopCondition, NINA.Sequencer",
					"CompletedIterations": 0,
					"Iterations": iters,
					"Parent": { "$ref": tm_id },
				},
			],
		},
		"IsExpanded": false,
		"Items": {
			"$id": items_col_id,
			"$type": COL_ITEMS_TYPE,
			"$values": [
				{
					"$id": te_id,
					"$type": "NINA.Sequencer.SequenceItem.Imaging.TakeExposure, NINA.Sequencer",
					"ExposureTime": maxf(0.0, float(p.get("ExposureTime", 120.0))),
					"Gain": int(p.get("Gain", -1)),
					"Offset": int(p.get("Offset", -1)),
					"Binning": _make_binning_dict(str(p.get("Binning", "1x1")), alloc_id),
					"ImageType": str(p.get("ImageType", "LIGHT")),
					"ExposureCount": 0,
					"Name": "Take Exposure",
					"Parent": { "$ref": tm_id },
					"ErrorBehavior": err_b,
					"Attempts": att,
				},
			],
		},
		"Triggers": {
			"$id": trig_col_id,
			"$type": COL_TRIGGERS_TYPE,
			"$values": [],
		},
		"Parent": { "$ref": parent_id },
	}


static func _compile_flat_container(item: Dictionary, tid: String, spec: Dictionary, p: Dictionary, parent_id: String, alloc_id: Callable) -> Dictionary:
	var fc_id: String = alloc_id.call()
	var cond_col_id: String = alloc_id.call()
	var loop_id: String = alloc_id.call()
	var items_col_id: String = alloc_id.call()
	var sw_id: String = alloc_id.call()
	var te_id: String = alloc_id.call()
	var trig_col_id: String = alloc_id.call()
	var err_b := int(item.get("error_behavior", 0))
	var att := maxi(1, int(item.get("attempts", 1)))
	var iters := maxi(1, int(p.get("Iterations", 20)))

	var out := {
		"$id": fc_id,
		"$type": str(spec["nina_type"]),
		"ErrorBehavior": err_b,
		"Attempts": att,
		"Strategy": { "$type": SEQ_STRATEGY_TYPE },
		"Name": str(item.get("name", spec.get("label", tid))),
		"Conditions": {
			"$id": cond_col_id,
			"$type": COL_CONDITIONS_TYPE,
			"$values": [
				{
					"$id": loop_id,
					"$type": "NINA.Sequencer.Conditions.LoopCondition, NINA.Sequencer",
					"CompletedIterations": 0,
					"Iterations": iters,
					"Parent": { "$ref": fc_id },
				},
			],
		},
		"IsExpanded": false,
		"Items": {
			"$id": items_col_id,
			"$type": COL_ITEMS_TYPE,
			"$values": [
				{
					"$id": sw_id,
					"$type": "NINA.Sequencer.SequenceItem.FilterWheel.SwitchFilter, NINA.Sequencer",
					"Filter": _make_filter_info_variant(str(p.get("Filter", "Current")), alloc_id),
					"Name": "Switch Filter",
					"Parent": { "$ref": fc_id },
					"ErrorBehavior": err_b,
					"Attempts": att,
				},
				{
					"$id": te_id,
					"$type": "NINA.Sequencer.SequenceItem.Imaging.TakeExposure, NINA.Sequencer",
					"ExposureTime": float(p.get("ExposureTime", 1.0)),
					"Gain": -1,
					"Offset": -1,
					"Binning": _make_binning_dict("1x1", alloc_id),
					"ImageType": "DARK" if tid == "TrainedDarkFlatExposure" else "FLAT",
					"ExposureCount": 0,
					"Name": "Take Exposure",
					"Parent": { "$ref": fc_id },
					"ErrorBehavior": err_b,
					"Attempts": att,
				},
			],
		},
		"Triggers": { "$id": trig_col_id, "$type": COL_TRIGGERS_TYPE, "$values": [] },
		"Parent": { "$ref": parent_id },
	}
	if p.has("KeepPanelClosed"):
		out["KeepPanelClosed"] = bool(p["KeepPanelClosed"])
	if p.has("MinExposure"):
		out["MinExposure"] = float(p["MinExposure"])
	if p.has("MaxExposure"):
		out["MaxExposure"] = float(p["MaxExposure"])
	if p.has("MinBrightness"):
		out["MinBrightness"] = int(p["MinBrightness"])
	if p.has("MaxBrightness"):
		out["MaxBrightness"] = int(p["MaxBrightness"])
	if p.has("HistogramTargetPercentage"):
		out["HistogramTargetPercentage"] = float(p["HistogramTargetPercentage"])
		out["HistogramTolerancePercentage"] = 0.1
	if tid == "SkyFlat":
		out["ShouldDither"] = bool(p.get("ShouldDither", false))
		out["DitherPixels"] = 5.0
		out["DitherSettleTime"] = 5.0
	return out


# --- N.I.N.A. JSON Parser -> Editable Skyframes Sequence Tree ---

static func parse_nina_dict_to_tree(data: Dictionary) -> Dictionary:
	## Parses an external N.I.N.A. 2.x/3.x Advanced Sequencer .json Dictionary back into an editable tree!
	_ensure_catalog()
	var t_str := str(data.get("$type", ""))
	if t_str == "":
		return {}
	return _parse_entity(data)


static func _extract_values_array(col_variant: Variant) -> Array:
	if typeof(col_variant) == TYPE_DICTIONARY:
		var v = (col_variant as Dictionary).get("$values", [])
		return v if typeof(v) == TYPE_ARRAY else []
	elif typeof(col_variant) == TYPE_ARRAY:
		return col_variant
	return []


static func _coords_dict_to_radec(ic: Dictionary) -> Vector2:
	var ra_h := float(ic.get("RAHours", 0.0)) + float(ic.get("RAMinutes", 0.0)) / 60.0 + float(ic.get("RASeconds", 0.0)) / 3600.0
	var raw_d := float(ic.get("DecDegrees", 0.0))
	var neg := bool(ic.get("NegativeDec", raw_d < 0.0))
	var dec_abs := absf(raw_d) + absf(float(ic.get("DecMinutes", 0.0))) / 60.0 + absf(float(ic.get("DecSeconds", 0.0))) / 3600.0
	var dec_deg := -dec_abs if neg else dec_abs
	return Vector2(AstroMath.wrap_deg_360(ra_h * 15.0), clampf(dec_deg, -90.0, 90.0))


static func _find_block_id_by_nina_type(t_str: String) -> String:
	var cls_only := t_str.split(",")[0].strip_edges()
	for bid in _block_specs_cache.keys():
		var spec_t := str((_block_specs_cache[bid] as Dictionary).get("nina_type", ""))
		if spec_t.split(",")[0].strip_edges() == cls_only:
			return str(bid)
	return ""


static func _find_cond_id_by_nina_type(t_str: String) -> String:
	var cls_only := t_str.split(",")[0].strip_edges()
	for cid in _condition_specs_cache.keys():
		var spec_t := str((_condition_specs_cache[cid] as Dictionary).get("nina_type", ""))
		if spec_t.split(",")[0].strip_edges() == cls_only:
			return str(cid)
	return ""


static func _find_trig_id_by_nina_type(t_str: String) -> String:
	var cls_only := t_str.split(",")[0].strip_edges()
	for tid in _trigger_specs_cache.keys():
		var spec_t := str((_trigger_specs_cache[tid] as Dictionary).get("nina_type", ""))
		if spec_t.split(",")[0].strip_edges() == cls_only:
			return str(tid)
	return ""


static func _parse_entity(d: Dictionary) -> Dictionary:
	var t_str := str(d.get("$type", ""))
	var bid := _find_block_id_by_nina_type(t_str)

	# Composite immutable items (SmartExposure, TakeManyExposures, Flat wizards) parse as compact editable items!
	if bid == "SmartExposure":
		var se := create_block("SmartExposure", {}, str(d.get("Name", "Smart Exposure")))
		var sp: Dictionary = se["params"]
		var conds := _extract_values_array(d.get("Conditions", {}))
		if conds.size() > 0 and typeof(conds[0]) == TYPE_DICTIONARY:
			sp["Iterations"] = int((conds[0] as Dictionary).get("Iterations", d.get("Iterations", 20)))
		var sub_items := _extract_values_array(d.get("Items", {}))
		for si in sub_items:
			if typeof(si) != TYPE_DICTIONARY:
				continue
			var sit := str(si.get("$type", ""))
			if sit.contains("SwitchFilter"):
				var fobj = si.get("Filter", null)
				sp["Filter"] = str((fobj as Dictionary).get("_name", "Current")) if typeof(fobj) == TYPE_DICTIONARY else "Current"
			elif sit.contains("TakeExposure"):
				sp["ExposureTime"] = float(si.get("ExposureTime", 180.0))
				sp["Gain"] = int(si.get("Gain", -1))
				sp["Offset"] = int(si.get("Offset", -1))
				sp["ImageType"] = str(si.get("ImageType", "LIGHT"))
				var bobj = si.get("Binning", {})
				if typeof(bobj) == TYPE_DICTIONARY:
					sp["Binning"] = "%dx%d" % [int(bobj.get("X", 1)), int(bobj.get("Y", 1))]
		var trigs := _extract_values_array(d.get("Triggers", {}))
		if trigs.size() > 0 and typeof(trigs[0]) == TYPE_DICTIONARY:
			sp["DitherEvery"] = int((trigs[0] as Dictionary).get("AfterExposures", 0))
		return se

	if bid == "TakeManyExposures":
		var tm := create_block("TakeManyExposures", {}, str(d.get("Name", "Take Many Exposures")))
		var tp: Dictionary = tm["params"]
		var conds_tm := _extract_values_array(d.get("Conditions", {}))
		if conds_tm.size() > 0 and typeof(conds_tm[0]) == TYPE_DICTIONARY:
			tp["Iterations"] = int((conds_tm[0] as Dictionary).get("Iterations", 10))
		var items_tm := _extract_values_array(d.get("Items", {}))
		for si in items_tm:
			if typeof(si) == TYPE_DICTIONARY and str(si.get("$type", "")).contains("TakeExposure"):
				tp["ExposureTime"] = float(si.get("ExposureTime", 120.0))
				tp["Gain"] = int(si.get("Gain", -1))
				tp["Offset"] = int(si.get("Offset", -1))
				tp["ImageType"] = str(si.get("ImageType", "LIGHT"))
		return tm

	# Check if d is a container (has Items collection)
	var is_cont := d.has("Items") and not (bid in ["AutoExposureFlat", "AutoBrightnessFlat", "SkyFlat", "TrainedFlatExposure", "TrainedDarkFlatExposure"])
	if is_cont:
		var use_bid := bid if (bid != "" and str((_block_specs_cache[bid] as Dictionary).get("kind", "")) == "container") else "SequentialContainer"
		var cont := create_block(use_bid, {}, str(d.get("Name", use_bid)) if d.get("Name", null) != null else use_bid)
		cont["expanded"] = bool(d.get("IsExpanded", true))
		cont["error_behavior"] = int(d.get("ErrorBehavior", 0))
		cont["attempts"] = maxi(1, int(d.get("Attempts", 1)))
		if use_bid == "DeepSkyObjectContainer" and typeof(d.get("Target", null)) == TYPE_DICTIONARY:
			var tgt_d: Dictionary = d["Target"]
			var rd := _coords_dict_to_radec(tgt_d.get("InputCoordinates", {}))
			var pa := float(tgt_d.get("PositionAngle", tgt_d.get("Rotation", 0.0)))
			var tname := str(tgt_d.get("TargetName", cont["name"]))
			cont["target"] = {
				"target_name": tname,
				"ra_deg": rd.x,
				"dec_deg": rd.y,
				"pa_deg": AstroMath.wrap_deg_360(pa),
			}
			cont["name"] = tname

		var c_arr: Array = cont["conditions"]
		for raw_c in _extract_values_array(d.get("Conditions", {})):
			if typeof(raw_c) == TYPE_DICTIONARY:
				var cid := _find_cond_id_by_nina_type(str(raw_c.get("$type", "")))
				if cid != "":
					var cnode := create_condition(cid)
					var cp: Dictionary = cnode["params"]
					for k in cp.keys():
						if raw_c.has(k):
							cp[k] = raw_c[k]
					if raw_c.has("Data") and typeof(raw_c["Data"]) == TYPE_DICTIONARY and cp.has("Offset"):
						cp["Offset"] = float((raw_c["Data"] as Dictionary).get("Offset", cp["Offset"]))
					c_arr.append(cnode)

		var tr_arr: Array = cont["triggers"]
		for raw_tr in _extract_values_array(d.get("Triggers", {})):
			if typeof(raw_tr) == TYPE_DICTIONARY:
				var trid := _find_trig_id_by_nina_type(str(raw_tr.get("$type", "")))
				if trid != "":
					var tnode := create_trigger(trid)
					var trp: Dictionary = tnode["params"]
					for k in trp.keys():
						if raw_tr.has(k):
							trp[k] = raw_tr[k]
					tr_arr.append(tnode)

		var it_arr: Array = cont["items"]
		for raw_it in _extract_values_array(d.get("Items", {})):
			if typeof(raw_it) == TYPE_DICTIONARY:
				it_arr.append(_parse_entity(raw_it))
		return cont

	# Leaf instruction item
	if bid == "":
		var raw_copy := d.duplicate(true)
		raw_copy.erase("$id")
		raw_copy.erase("$type")
		raw_copy.erase("Parent")
		return create_block("CustomRawBlock", {
			"CustomType": t_str,
			"ExtraJson": JSON.stringify(raw_copy),
		}, str(d.get("Name", t_str.split(",")[0])))

	var item := create_block(bid, {}, str(d.get("Name", "")) if d.get("Name", null) != null else "")
	item["error_behavior"] = int(d.get("ErrorBehavior", 0))
	item["attempts"] = maxi(1, int(d.get("Attempts", 1)))
	var ip: Dictionary = item["params"]
	for k in ip.keys():
		if d.has(k) and typeof(d[k]) != TYPE_DICTIONARY:
			ip[k] = d[k]
	if d.has("Coordinates") and typeof(d["Coordinates"]) == TYPE_DICTIONARY:
		var c_d: Dictionary = d["Coordinates"]
		if c_d.has("RAHours") or c_d.has("DecDegrees"):
			var rd_i := _coords_dict_to_radec(c_d)
			if ip.has("RA_deg"): ip["RA_deg"] = rd_i.x
			if ip.has("Dec_deg"): ip["Dec_deg"] = rd_i.y
	if d.has("PositionAngle") and ip.has("PositionAngle"):
		ip["PositionAngle"] = float(d["PositionAngle"])
	elif d.has("Rotation") and ip.has("PositionAngle"):
		ip["PositionAngle"] = float(d["Rotation"])
	if bid == "SwitchFilter":
		var fo = d.get("Filter", null)
		ip["Filter"] = str((fo as Dictionary).get("_name", "Current")) if typeof(fo) == TYPE_DICTIONARY else "Current"
	return item
