class_name Themes
extends RefCounted
# The van's looks: a theme picks a finish for every surface, and the worktop, fronts, lining and textile settings
# override it per surface. Scanned textures are Poly Haven's (textures.json, tools/fetch_textures.py), the rest come
# from tools/van_textures.py; `size` is metres per texture repeat (u, v), `grain_v` that the grain or boards run along v.

const AS_THEME := "as theme"
const PROCEDURAL := {
	"carpet": {"size": Vector2(0.25, 0.25)},
	"cladding": {"size": Vector2(0.76, 0.76)},
	"weave": {"size": Vector2(0.04, 0.04)},
}
const WHITE := Color(1, 1, 1)

# Panel finishes. `rough` scales the scan's roughness (or is the roughness, untextured); `edge` "ply" shows the
# plies on cut edges, "solid" the face's own wood; `lime` whitens toward a limewash; `saturation` below 1 tones down
# scans that came out orange.
const WOODS := {
	"birch ply": {"tex": "silver_oak_veneer_01", "tint": WHITE, "rough": 1.0, "edge": "ply"},
	"honey birch": {"tex": "silver_oak_veneer_01", "tint": Color(1.0, 0.86, 0.66), "rough": 0.75, "edge": "ply"},
	"knotty pine": {"tex": "coated_pine_02", "tint": WHITE, "saturation": 0.7, "rough": 1.3, "edge": "solid"},
	"dark pine": {"tex": "coated_pine", "tint": WHITE, "saturation": 0.8, "rough": 1.3, "edge": "solid"},
	"limed oak": {"tex": "white_oak_veneer", "tint": WHITE, "rough": 1.0, "edge": "solid", "lime": 0.3},
	"oak": {"tex": "oak_veneer_01", "tint": WHITE, "rough": 0.9, "edge": "solid"},
	"smoked oak": {"tex": "oak_veneer_01", "tint": Color(0.5, 0.37, 0.28), "rough": 1.0, "edge": "solid"},
	"white laminate": {"tex": "", "tint": Color(0.92, 0.92, 0.9), "rough": 0.6, "edge": "solid"},
}

const PINE_BOARDS := {"tex": "coated_pine_02", "saturation": 0.7, "rough": 1.3}
# Walls (and arches, door cards) and ceiling.
const LININGS := {
	"carpet, white ceiling": {"wall": {"tex": "carpet", "rough": 1.0, "bump": 0.8}, "ceiling": {"tex": "cladding", "rough": 0.7, "bump": 0.6}},
	"felt, pine ceiling": {"wall": {"tex": "carpet", "tint": Color(0.95, 0.86, 0.76), "rough": 1.0, "bump": 0.8}, "ceiling": PINE_BOARDS},
	"pine boards": {"wall": PINE_BOARDS, "ceiling": PINE_BOARDS},
	"cedar boards": {"wall": {"tex": "japanese_cedar_planks", "saturation": 0.55, "rough": 1.2}, "ceiling": {"tex": "japanese_cedar_planks", "saturation": 0.55, "rough": 1.2}},
	"white boards": {"wall": {"tex": "white_planks_clean"}, "ceiling": {"tex": "white_planks_clean"}},
	"dark pine boards": {"wall": {"tex": "stained_pine"}, "ceiling": {"tex": "stained_pine"}},
}

const LINEN := {"tex": "terlenka"}
const TEXTILES := {
	"blue cotton": {"blanket": {"tex": "weave", "tint": Color(0.35, 0.45, 0.62)}, "pillow": {"tex": "weave", "tint": Color(0.97, 0.97, 0.95)}},
	"white cotton": {"blanket": {"tex": "weave", "tint": Color(0.93, 0.93, 0.91)}, "pillow": {"tex": "weave", "tint": Color(0.97, 0.97, 0.95)}},
	"red check": {"blanket": {"tex": "fabric_pattern_07"}, "pillow": LINEN},
	"wool check": {"blanket": {"tex": "wool_boucle"}, "pillow": LINEN},
	"teddy check": {"blanket": {"tex": "curly_teddy_checkered"}, "pillow": LINEN},
	"grey wool": {"blanket": {"tex": "poly_wool_herringbone"}, "pillow": LINEN},
}

const HARDWARE := {
	"black": {"colour": Color(0.11, 0.11, 0.12), "metallic": 0.0, "rough": 0.7},
	"black iron": {"colour": Color(0.06, 0.06, 0.06), "metallic": 0.7, "rough": 0.45},
	"brushed steel": {"colour": Color(0.78, 0.78, 0.78), "metallic": 1.0, "rough": 0.35},
	"brass": {"colour": Color(0.8, 0.62, 0.32), "metallic": 1.0, "rough": 0.35},
}

const THEMES := {
	"birch ply": {"carcass": "birch ply", "fronts": "birch ply", "worktop": "birch ply", "lining": "carpet, white ceiling", "textiles": "blue cotton", "hardware": "black"},
	"góral pine": {"carcass": "knotty pine", "fronts": "knotty pine", "worktop": "knotty pine", "lining": "pine boards", "textiles": "red check", "hardware": "black iron"},
	"honey birch": {"carcass": "honey birch", "fronts": "honey birch", "worktop": "oak", "lining": "felt, pine ceiling", "textiles": "wool check", "hardware": "brass"},
	"scandi limed": {"carcass": "limed oak", "fronts": "limed oak", "worktop": "oak", "lining": "white boards", "textiles": "grey wool", "hardware": "black iron"},
	"smoked oak": {"carcass": "smoked oak", "fronts": "smoked oak", "worktop": "smoked oak", "lining": "cedar boards", "textiles": "teddy check", "hardware": "black iron"},
	"white laminate": {"carcass": "white laminate", "fronts": "white laminate", "worktop": "oak", "lining": "carpet, white ceiling", "textiles": "white cotton", "hardware": "brushed steel"},
}
const DEFAULT := "birch ply"

# Setting key -> the theme's entry it overrides and the finishes it offers.
const OVERRIDES := {
	"worktop_finish": {"part": "worktop", "label": "worktop", "options": WOODS},
	"fronts_finish": {"part": "fronts", "label": "cabinet fronts", "options": WOODS},
	"lining": {"part": "lining", "label": "walls and ceiling", "options": LININGS},
	"textiles": {"part": "textiles", "label": "bedding", "options": TEXTILES},
}


static func schema() -> Array:
	var out: Array = [{"key": "theme", "group": "look", "label": "theme", "type": "choice", "options": THEMES.keys(), "default": DEFAULT}]
	for key in OVERRIDES:
		var o: Dictionary = OVERRIDES[key]
		out.append({"key": key, "group": "look", "label": o.label, "type": "choice", "options": [AS_THEME] + o.options.keys(), "default": AS_THEME})
	return out


# Surface -> finish for settings `v`: carcass, fronts, worktop (WOODS), wall, ceiling (LININGS), blanket, pillow
# (TEXTILES) and hardware.
static func resolve(v: Dictionary) -> Dictionary:
	var parts: Dictionary = THEMES.get(v.get("theme", DEFAULT), THEMES[DEFAULT]).duplicate()
	for key in OVERRIDES:
		var choice: String = v.get(key, AS_THEME)
		if OVERRIDES[key].options.has(choice):
			parts[OVERRIDES[key].part] = choice
	return {
		"carcass": WOODS[parts.carcass], "fronts": WOODS[parts.fronts], "worktop": WOODS[parts.worktop],
		"wall": LININGS[parts.lining].wall, "ceiling": LININGS[parts.lining].ceiling,
		"blanket": TEXTILES[parts.textiles].blanket, "pillow": TEXTILES[parts.textiles].pillow,
		"hardware": HARDWARE[parts.hardware],
	}
