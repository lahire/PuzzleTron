extends SceneTree

## Curates a pre-verified Public Domain / CC0 painting manifest from Wikimedia Commons.
##
## Headless execution:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path K:\Incremental\Puzzle\PuzzleTron --script res://tools/build_remote_manifest.gd
##
## Outputs `res://assets/paintings/remote_manifest.json` without downloading image binaries.
## Uses only built-in Godot 4 APIs (HTTPClient over TLS + FileAccess/JSON/RegEx).

const WIKIMEDIA_HOST := "commons.wikimedia.org"
const WIKIMEDIA_PORT := 443
const WIKIMEDIA_API_PATH := "/w/api.php"
const USER_AGENT := "PuzzleTron/1.0 (https://github.com/lahire/PuzzleTron; educational open-source puzzle game)"
const MAXLAG_SECONDS := 5
const MIN_REQUEST_DELAY_MS := 1050
const MIN_REQUEST_INTERVAL_SEC := 1.05
const REQUEST_TIMEOUT_MS := 30000
const MAX_RETRIES := 3
const CATEGORY_PAGE_LIMIT := 50
const DEFAULT_TARGET := 550
const MAX_DECOMPRESSED_BYTES := 33554432

const CATALOG_PATH := "res://assets/paintings/paintings_catalog.json"
const OUTPUT_PATH := "res://assets/paintings/remote_manifest.json"

const MIN_WIDTH := 600
const MIN_HEIGHT := 450
const MIN_ASPECT_RATIO := 0.75
const MAX_ASPECT_RATIO := 1.85
const ALLOWED_MIMES: Array[String] = ["image/jpeg", "image/png"]
const REQUIRED_UPLOAD_PREFIX := "https://upload.wikimedia.org/"

const FORBIDDEN_LICENSE_TERMS: Array[String] = [
	"cc-by",
	"cc by",
	"cc_by",
	"creative commons attribution",
	"by-sa",
	"by-nc",
	"by-nd",
	"share-alike",
	"share alike",
	"sharealike",
	"non-commercial",
	"non commercial",
	"noncommercial",
	"no-derivatives",
	"no derivatives",
	"gfdl",
	"gnu free documentation",
	"copyright",
	"fair use",
	"fair-use",
	"trademark",
	"personality rights",
	"personality-rights",
	"insignia",
	"all rights reserved",
]

const BENIGN_RESTRICTION_VALUES: Array[String] = ["", "none", "no", "false", "n/a"]

const CURATED_CATEGORIES: Array = [
	["Category:Paintings_in_the_Metropolitan_Museum_of_Art", "Metropolitan Museum of Art"],
	["Category:Paintings_in_the_Art_Institute_of_Chicago", "Art Institute of Chicago"],
	["Category:Paintings_in_the_Rijksmuseum", "Rijksmuseum"],
	["Category:Paintings_in_the_Louvre", "Louvre Museum"],
	["Category:Paintings_in_the_National_Gallery,_London", "National Gallery, London"],
	["Category:Impressionist_paintings", "Impressionism"],
	["Category:Ukiyo-e_prints", "Ukiyo-e"],
	["Category:Dutch_Golden_Age_paintings", "Dutch Golden Age"],
	["Category:Renaissance_paintings", "Renaissance"],
	["Category:Romantic_paintings", "Romanticism"],
]

const HTML_NAMED_ENTITIES: Dictionary = {
	"amp": "&",
	"lt": "<",
	"gt": ">",
	"quot": "\"",
	"apos": "'",
	"nbsp": " ",
	"ndash": "\u2013",
	"mdash": "\u2014",
	"lsquo": "\u2018",
	"rsquo": "\u2019",
	"sbquo": "\u201a",
	"ldquo": "\u201c",
	"rdquo": "\u201d",
	"bdquo": "\u201e",
	"laquo": "\u00ab",
	"raquo": "\u00bb",
	"hellip": "\u2026",
	"copy": "\u00a9",
	"reg": "\u00ae",
	"trade": "\u2122",
	"deg": "\u00b0",
	"times": "\u00d7",
	"divide": "\u00f7",
	"plusmn": "\u00b1",
	"middot": "\u00b7",
	"bull": "\u2022",
	"sect": "\u00a7",
	"para": "\u00b6",
	"euro": "\u20ac",
	"pound": "\u00a3",
	"yen": "\u00a5",
	"cent": "\u00a2",
	"iexcl": "\u00a1",
	"iquest": "\u00bf",
	"agrave": "\u00e0",
	"aacute": "\u00e1",
	"acirc": "\u00e2",
	"atilde": "\u00e3",
	"auml": "\u00e4",
	"aring": "\u00e5",
	"aelig": "\u00e6",
	"ccedil": "\u00e7",
	"egrave": "\u00e8",
	"eacute": "\u00e9",
	"ecirc": "\u00ea",
	"euml": "\u00eb",
	"igrave": "\u00ec",
	"iacute": "\u00ed",
	"icirc": "\u00ee",
	"iuml": "\u00ef",
	"eth": "\u00f0",
	"ntilde": "\u00f1",
	"ograve": "\u00f2",
	"oacute": "\u00f3",
	"ocirc": "\u00f4",
	"otilde": "\u00f5",
	"ouml": "\u00f6",
	"oslash": "\u00f8",
	"ugrave": "\u00f9",
	"uacute": "\u00fa",
	"ucirc": "\u00fb",
	"uuml": "\u00fc",
	"yacute": "\u00fd",
	"thorn": "\u00fe",
	"yuml": "\u00ff",
	"Agrave": "\u00c0",
	"Aacute": "\u00c1",
	"Acirc": "\u00c2",
	"Atilde": "\u00c3",
	"Auml": "\u00c4",
	"Aring": "\u00c5",
	"AElig": "\u00c6",
	"Ccedil": "\u00c7",
	"Egrave": "\u00c8",
	"Eacute": "\u00c9",
	"Ecirc": "\u00ca",
	"Euml": "\u00cb",
	"Igrave": "\u00cc",
	"Iacute": "\u00cd",
	"Icirc": "\u00ce",
	"Iuml": "\u00cf",
	"ETH": "\u00d0",
	"Ntilde": "\u00d1",
	"Ograve": "\u00d2",
	"Oacute": "\u00d3",
	"Ocirc": "\u00d4",
	"Otilde": "\u00d5",
	"Ouml": "\u00d6",
	"Oslash": "\u00d8",
	"Ugrave": "\u00d9",
	"Uacute": "\u00da",
	"Ucirc": "\u00db",
	"Uuml": "\u00dc",
	"Yacute": "\u00dd",
	"THORN": "\u00de",
	"szlig": "\u00df",
	"OElig": "\u0152",
	"oelig": "\u0153",
	"Scaron": "\u0160",
	"scaron": "\u0161",
	"Yuml": "\u0178",
	"prime": "\u2032",
	"Prime": "\u2033",
	"minus": "\u2212",
}

const HTTP_MONTHS: Dictionary = {
	"jan": 1, "feb": 2, "mar": 3, "apr": 4,
	"may": 5, "jun": 6, "jul": 7, "aug": 8,
	"sep": 9, "oct": 10, "nov": 11, "dec": 12,
}

var _re_tag_break: RegEx
var _re_html_tag: RegEx
var _re_html_entity: RegEx
var _re_qs_leak: RegEx
var _re_whitespace: RegEx
var _re_punct: RegEx
var _re_file_ext: RegEx
var _re_http_date: RegEx


func _initialize() -> void:
	_compile_regexes()

	var options := _parse_cli_args()
	var target: int = int(options["target"])
	var dry_run: bool = bool(options["dry_run"])

	if target <= 0:
		push_error("[ERROR] --target must be a positive integer.")
		quit(1)
		return

	var client := WikimediaClient.new()
	var result := _curate_manifest(target, CATALOG_PATH, client)
	var manifest: Array = result["manifest"]
	var stats: Dictionary = result["stats"]
	var collection_counts: Dictionary = result["collection_counts"]

	if dry_run:
		print("[DRY-RUN] No file written (would write %d entries to %s)." % [manifest.size(), OUTPUT_PATH])
	else:
		var write_err := _write_json_atomic(OUTPUT_PATH, manifest)
		if write_err != OK:
			push_error("[ERROR] Failed to write %s (err=%d)." % [OUTPUT_PATH, write_err])
			quit(1)
			return
		print("[OK] Wrote %d entries atomically to %s" % [manifest.size(), OUTPUT_PATH])

	print("\n--- Curation Summary ---")
	print("Accepted:               %d / %d" % [manifest.size(), target])
	print("Rejected (license):     %d" % int(stats["rejected_license"]))
	print("Rejected (aspect/size): %d" % int(stats["rejected_aspect_size"]))
	print("Rejected (mime):        %d" % int(stats["rejected_mime"]))
	print("Rejected (metadata):    %d" % int(stats["rejected_metadata"]))
	print("Duplicates skipped:     %d" % int(stats["duplicates_skipped"]))
	print("Per collection:")
	for pair in CURATED_CATEGORIES:
		var col_name: String = pair[1]
		print("  - %s: %d" % [col_name, int(collection_counts.get(col_name, 0))])

	quit(0)


func _compile_regexes() -> void:
	_re_tag_break = RegEx.new()
	_re_tag_break.compile("(?i)<\\s*(?:br|/p|/div|/li|/tr)\\b[^>]*>")

	_re_html_tag = RegEx.new()
	_re_html_tag.compile("<[^>]+>")

	_re_html_entity = RegEx.new()
	_re_html_entity.compile("&(?:#(\\d+)|#[xX]([0-9a-fA-F]+)|([a-zA-Z][a-zA-Z0-9]+));")

	_re_qs_leak = RegEx.new()
	_re_qs_leak.compile("(?i)\\s*(?:date|title|label|institution|wga|creator|artist|author|credit)\\s*QS:.*$")

	_re_whitespace = RegEx.new()
	_re_whitespace.compile("\\s+")

	_re_punct = RegEx.new()
	_re_punct.compile("[^\\p{L}\\p{N}_\\s]")

	_re_file_ext = RegEx.new()
	_re_file_ext.compile("(?i)\\.(?:jpe?g|png|webp|tiff?|gif|svg)$")

	_re_http_date = RegEx.new()
	_re_http_date.compile("(?i)^(?:[A-Za-z]{3},\\s*)?(\\d{1,2})\\s+([A-Za-z]{3})\\s+(\\d{4})\\s+(\\d{2}):(\\d{2}):(\\d{2})\\s+(?:GMT|UTC)$")


func _parse_cli_args() -> Dictionary:
	var target := DEFAULT_TARGET
	var dry_run := false
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var arg: String = args[i]
		if arg == "--dry-run":
			dry_run = true
		elif arg == "--target" and i + 1 < args.size():
			i += 1
			if args[i].is_valid_int():
				target = int(args[i])
		elif arg.begins_with("--target="):
			var val := arg.substr(9)
			if val.is_valid_int():
				target = int(val)
		i += 1
	return {"target": target, "dry_run": dry_run}


static func _safe_str(v: Variant) -> String:
	if v == null:
		return ""
	return str(v)


func _unescape_html(text: String) -> String:
	if not text.contains("&"):
		return text
	var matches := _re_html_entity.search_all(text)
	if matches.is_empty():
		return text

	var out := ""
	var last_idx := 0
	for m: RegExMatch in matches:
		var start := m.get_start()
		var end := m.get_end()
		out += text.substr(last_idx, start - last_idx)

		var replacement := m.get_string(0)
		var dec_str := m.get_string(1)
		var hex_str := m.get_string(2)
		var named_str := m.get_string(3)

		if not dec_str.is_empty():
			if dec_str.length() <= 7:
				var code := int(dec_str)
				if code > 0 and code <= 0x10FFFF and not (code >= 0xD800 and code <= 0xDFFF):
					replacement = String.chr(code)
		elif not hex_str.is_empty():
			if hex_str.length() <= 6:
				var code := ("0x" + hex_str).hex_to_int()
				if code > 0 and code <= 0x10FFFF and not (code >= 0xD800 and code <= 0xDFFF):
					replacement = String.chr(code)
		elif not named_str.is_empty():
			if HTML_NAMED_ENTITIES.has(named_str):
				replacement = HTML_NAMED_ENTITIES[named_str]

		out += replacement
		last_idx = end

	out += text.substr(last_idx)
	return out


func _clean_wikimedia_metadata(text: String) -> String:
	var cleaned := text.replace("\u00A0", " ")
	cleaned = _re_qs_leak.sub(cleaned, "", true)
	cleaned = _re_whitespace.sub(cleaned, " ", true).strip_edges()
	if cleaned.length() >= 8 and cleaned.length() % 2 == 0:
		var half_len := cleaned.length() / 2
		var first_half := cleaned.substr(0, half_len)
		if first_half == cleaned.substr(half_len) and (first_half.contains(" ") or first_half.to_lower().begins_with("unknown")):
			cleaned = first_half.strip_edges()
	return cleaned


func _clean_html_text(raw: Variant) -> String:
	if raw == null:
		return ""
	var text := str(raw)
	text = _re_tag_break.sub(text, " ", true)
	text = _re_html_tag.sub(text, "", true)
	text = _unescape_html(text)
	return _clean_wikimedia_metadata(text)


func _clean_file_title(page_title: String) -> String:
	var cleaned := page_title.strip_edges()
	if cleaned.to_lower().begins_with("file:"):
		cleaned = cleaned.substr(5)
	cleaned = _re_file_ext.sub(cleaned, "", false)
	cleaned = cleaned.replace("_", " ")
	cleaned = _re_whitespace.sub(cleaned, " ", true)
	return cleaned.strip_edges()


func _normalize_title(title: String) -> String:
	var lowered := title.to_lower()
	var no_punct := _re_punct.sub(lowered, " ", true)
	var collapsed := _re_whitespace.sub(no_punct, " ", true)
	return collapsed.strip_edges()


func _normalize_commons_url(url: String) -> String:
	if url.is_empty():
		return ""
	var decoded := url.strip_edges().uri_decode()
	if decoded.begins_with("http://"):
		decoded = "https://" + decoded.substr(7)
	var marker := "/wiki/File:"
	var idx := decoded.find(marker)
	if idx != -1:
		var prefix := decoded.substr(0, idx)
		var rest := decoded.substr(idx + marker.length())
		decoded = "%s/wiki/File:%s" % [prefix, rest.replace(" ", "_")]
	return decoded.to_lower()


func _extmeta_value(extmetadata: Dictionary, key: String) -> String:
	var entry: Variant = extmetadata.get(key, null)
	if entry is Dictionary:
		return _clean_html_text(entry.get("value", ""))
	return ""


func _is_strict_public_domain(extmetadata: Dictionary) -> Array:
	var license_short := _extmeta_value(extmetadata, "LicenseShortName")
	var license_code := _extmeta_value(extmetadata, "License")
	var license_norm := license_short.strip_edges().to_lower()
	var license_code_norm := license_code.strip_edges().to_lower()

	var is_whitelisted := (
		license_norm == "public domain"
		or license_norm == "cc0"
		or license_norm.begins_with("pd-")
		or license_norm.begins_with("cc0")
	)
	if not is_whitelisted:
		return [false, license_short]

	var usage_terms_norm := _extmeta_value(extmetadata, "UsageTerms").to_lower()
	var restrictions_norm := _extmeta_value(extmetadata, "Restrictions").to_lower()
	var copyrighted_raw := _extmeta_value(extmetadata, "Copyrighted").to_lower()
	var attribution_req_raw := _extmeta_value(extmetadata, "AttributionRequired").to_lower()

	if not copyrighted_raw.is_empty() and copyrighted_raw != "false":
		return [false, license_short]

	if attribution_req_raw in ["true", "yes", "1"]:
		return [false, license_short]

	if not (restrictions_norm in BENIGN_RESTRICTION_VALUES):
		return [false, license_short]

	var combined_fields: Array[String] = [
		license_norm,
		license_code_norm,
		usage_terms_norm,
		restrictions_norm,
	]
	for field_text in combined_fields:
		for forbidden in FORBIDDEN_LICENSE_TERMS:
			if field_text.contains(forbidden):
				return [false, license_short]

	return [true, license_short]


func _load_existing_dedup_sets(catalog_path: String) -> Dictionary:
	var urls := {}
	var titles := {}
	var ids := {}

	if not FileAccess.file_exists(catalog_path):
		return {"urls": urls, "titles": titles, "ids": ids}

	var file := FileAccess.open(catalog_path, FileAccess.READ)
	if file == null:
		push_warning("[WARN] Could not open catalog %s for deduplication." % catalog_path)
		return {"urls": urls, "titles": titles, "ids": ids}

	var text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Array):
		push_warning("[WARN] Could not parse catalog %s as JSON array." % catalog_path)
		return {"urls": urls, "titles": titles, "ids": ids}

	var data: Array = json.data
	for entry in data:
		if not (entry is Dictionary):
			continue
		var pid := _safe_str(entry.get("id", "")).strip_edges()
		if not pid.is_empty():
			ids[pid] = true
		var norm_url := _normalize_commons_url(_safe_str(entry.get("commons_url", "")))
		if not norm_url.is_empty():
			urls[norm_url] = true
		var norm_title := _normalize_title(_safe_str(entry.get("title", "")))
		if not norm_title.is_empty():
			titles[norm_title] = true

	return {"urls": urls, "titles": titles, "ids": ids}


func _derive_thumb_240(thumb_1024_url: String) -> String:
	if thumb_1024_url.contains("/thumb/"):
		var last_slash := thumb_1024_url.rfind("/")
		if last_slash != -1:
			var prefix := thumb_1024_url.substr(0, last_slash)
			var filename := thumb_1024_url.substr(last_slash + 1)
			if filename.begins_with("1024px-"):
				return "%s/240px-%s" % [prefix, filename.substr(7)]
	return thumb_1024_url


static func _quote_wiki_title(title_with_underscores: String) -> String:
	return title_with_underscores.uri_encode().replace("%3A", ":").replace("%2F", "/")


func _build_manifest_entry(
	page: Dictionary,
	collection: String,
	seen_urls: Dictionary,
	seen_titles: Dictionary,
	seen_ids: Dictionary,
	stats: Dictionary
) -> Dictionary:
	var imageinfo_raw: Variant = page.get("imageinfo", null)
	if not (imageinfo_raw is Array) or imageinfo_raw.is_empty():
		stats["rejected_metadata"] += 1
		return {}

	var info_raw: Variant = imageinfo_raw[0]
	if not (info_raw is Dictionary):
		stats["rejected_metadata"] += 1
		return {}
	var info: Dictionary = info_raw

	var mime := _safe_str(info.get("mime", "")).strip_edges().to_lower()
	if not (mime in ALLOWED_MIMES):
		stats["rejected_mime"] += 1
		return {}

	var extmeta_raw: Variant = info.get("extmetadata", null)
	if not (extmeta_raw is Dictionary):
		stats["rejected_license"] += 1
		return {}
	var extmetadata: Dictionary = extmeta_raw

	# Strict Public Domain / CC0 check before dimensions or text extraction.
	var lic_check := _is_strict_public_domain(extmetadata)
	if not bool(lic_check[0]):
		stats["rejected_license"] += 1
		return {}
	var license_label: String = lic_check[1]

	var w_val: Variant = info.get("width", null)
	var h_val: Variant = info.get("height", null)
	if (typeof(w_val) != TYPE_INT and typeof(w_val) != TYPE_FLOAT) or (typeof(h_val) != TYPE_INT and typeof(h_val) != TYPE_FLOAT):
		stats["rejected_aspect_size"] += 1
		return {}
	var w_f := float(w_val)
	var h_f := float(h_val)
	if not is_finite(w_f) or not is_finite(h_f):
		stats["rejected_aspect_size"] += 1
		return {}
	var width := int(w_f)
	var height := int(h_f)

	if width < MIN_WIDTH or height < MIN_HEIGHT or height <= 0:
		stats["rejected_aspect_size"] += 1
		return {}

	var aspect := float(width) / float(height)
	if aspect < MIN_ASPECT_RATIO or aspect > MAX_ASPECT_RATIO:
		stats["rejected_aspect_size"] += 1
		return {}

	var image_url := _safe_str(info.get("thumburl", "")).strip_edges()
	if image_url.is_empty() and width < 1024:
		image_url = _safe_str(info.get("url", "")).strip_edges()
	if not image_url.begins_with(REQUIRED_UPLOAD_PREFIX):
		stats["rejected_metadata"] += 1
		return {}
	var thumb_url := _derive_thumb_240(image_url)

	var artist := _extmeta_value(extmetadata, "Artist")
	var object_name := _extmeta_value(extmetadata, "ObjectName")
	var page_title := _safe_str(page.get("title", "")).strip_edges()
	var title := object_name if not object_name.is_empty() else _clean_file_title(page_title)
	if title.is_empty() or artist.is_empty():
		stats["rejected_metadata"] += 1
		return {}

	var date_str := _extmeta_value(extmetadata, "DateTimeOriginal")
	var credit := _extmeta_value(extmetadata, "Credit")

	var commons_url := _safe_str(info.get("descriptionurl", "")).strip_edges()
	if commons_url.begins_with("http://"):
		commons_url = "https://" + commons_url.substr(7)
	if commons_url.is_empty() and not page_title.is_empty():
		var encoded_title := _quote_wiki_title(page_title.replace(" ", "_"))
		commons_url = "https://commons.wikimedia.org/wiki/" + encoded_title
	if commons_url.is_empty():
		stats["rejected_metadata"] += 1
		return {}

	var pageid_val: Variant = page.get("pageid", null)
	var pageid_type := typeof(pageid_val)
	if pageid_type != TYPE_INT and pageid_type != TYPE_FLOAT:
		stats["rejected_metadata"] += 1
		return {}
	var pageid_f := float(pageid_val)
	if not is_finite(pageid_f) or pageid_f <= 0.0 or floorf(pageid_f) != pageid_f:
		stats["rejected_metadata"] += 1
		return {}
	var pageid := int(pageid_f)
	var entry_id := "wm_%d" % pageid

	var norm_url := _normalize_commons_url(commons_url)
	var norm_title := _normalize_title(title)

	if (
		(not norm_url.is_empty() and seen_urls.has(norm_url))
		or (not norm_title.is_empty() and seen_titles.has(norm_title))
		or seen_ids.has(entry_id)
	):
		stats["duplicates_skipped"] += 1
		return {}

	if not norm_url.is_empty():
		seen_urls[norm_url] = true
	if not norm_title.is_empty():
		seen_titles[norm_title] = true
	seen_ids[entry_id] = true

	return {
		"id": entry_id,
		"title": title,
		"artist": artist,
		"date": date_str,
		"credit": credit,
		"license": license_label,
		"source": "Wikimedia Commons",
		"collection": collection,
		"commons_url": commons_url,
		"image_url": image_url,
		"thumb_url": thumb_url,
		"width": width,
		"height": height,
		"mime": mime,
	}


func _write_json_atomic(res_path: String, payload: Array) -> Error:
	var abs_out := ProjectSettings.globalize_path(res_path)
	var parent_dir := abs_out.get_base_dir()
	var dir_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err

	var abs_tmp := abs_out + ".tmp"
	var fh := FileAccess.open(abs_tmp, FileAccess.WRITE)
	if fh == null:
		return FileAccess.get_open_error()

	var json_str := JSON.stringify(payload, "  ", false) + "\n"
	fh.store_string(json_str)
	fh.flush()
	fh.close()

	var rename_err := DirAccess.rename_absolute(abs_tmp, abs_out)
	if rename_err == OK:
		return OK

	# On Windows, DirAccess.rename_absolute fails when the target file already exists.
	# Swap via a backup file so the previous manifest is preserved if replacement fails.
	if FileAccess.file_exists(abs_out):
		var abs_bak := abs_out + ".bak"
		if FileAccess.file_exists(abs_bak):
			DirAccess.remove_absolute(abs_bak)
		var bak_err := DirAccess.rename_absolute(abs_out, abs_bak)
		if bak_err == OK:
			rename_err = DirAccess.rename_absolute(abs_tmp, abs_out)
			if rename_err == OK:
				if FileAccess.file_exists(abs_bak):
					DirAccess.remove_absolute(abs_bak)
				return OK
			DirAccess.rename_absolute(abs_bak, abs_out)

	if FileAccess.file_exists(abs_tmp):
		DirAccess.remove_absolute(abs_tmp)
	return rename_err


func _curate_manifest(target: int, catalog_path: String, client: WikimediaClient) -> Dictionary:
	var dedup := _load_existing_dedup_sets(catalog_path)
	var seen_urls: Dictionary = dedup["urls"]
	var seen_titles: Dictionary = dedup["titles"]
	var seen_ids: Dictionary = dedup["ids"]

	var manifest: Array = []
	var stats: Dictionary = {
		"rejected_license": 0,
		"rejected_aspect_size": 0,
		"rejected_mime": 0,
		"rejected_metadata": 0,
		"duplicates_skipped": 0,
	}
	var collection_counts: Dictionary = {}
	var category_states: Array = []

	for pair in CURATED_CATEGORIES:
		var cat: String = pair[0]
		var col: String = pair[1]
		collection_counts[col] = 0
		category_states.append({
			"category": cat,
			"collection": col,
			"continue_params": {},
			"seen_continues": {},
			"exhausted": false,
		})

	while manifest.size() < target:
		var any_active := false
		for state in category_states:
			if manifest.size() >= target:
				break
			if bool(state["exhausted"]):
				continue

			any_active = true
			var params: Dictionary = {
				"action": "query",
				"generator": "categorymembers",
				"gcmtitle": state["category"],
				"gcmtype": "file",
				"gcmlimit": str(CATEGORY_PAGE_LIMIT),
				"prop": "imageinfo",
				"iiprop": "url|size|mime|extmetadata",
				"iiurlwidth": "1024",
			}
			var cont_params: Dictionary = state["continue_params"]
			for ck in cont_params.keys():
				params[ck] = cont_params[ck]

			var data: Variant = client.query(params, _re_http_date)
			if data == null or not (data is Dictionary):
				state["exhausted"] = true
				continue

			var query_raw: Variant = data.get("query", null)
			var pages_raw: Variant = query_raw.get("pages", null) if query_raw is Dictionary else null
			if pages_raw is Dictionary:
				var pages: Dictionary = pages_raw
				for page_val in pages.values():
					if manifest.size() >= target:
						break
					if not (page_val is Dictionary):
						continue
					var record := _build_manifest_entry(
						page_val,
						state["collection"],
						seen_urls,
						seen_titles,
						seen_ids,
						stats
					)
					if not record.is_empty():
						manifest.append(record)
						collection_counts[state["collection"]] += 1

			var cont_raw: Variant = data.get("continue", null)
			if cont_raw is Dictionary and not cont_raw.is_empty():
				var cont_dict: Dictionary = cont_raw
				var next_continue := {}
				for k in cont_dict.keys():
					next_continue[_safe_str(k)] = _safe_str(cont_dict[k])
				var token_key := JSON.stringify(next_continue, "", true)
				var seen_continues: Dictionary = state["seen_continues"]
				if seen_continues.has(token_key):
					print("[WARN] Token continue repetido en %s; deteniendo paginación." % state["category"])
					state["exhausted"] = true
				else:
					seen_continues[token_key] = true
					state["continue_params"] = next_continue
			else:
				state["exhausted"] = true

		if not any_active:
			break

	return {
		"manifest": manifest,
		"stats": stats,
		"collection_counts": collection_counts,
	}


class WikimediaClient:
	var _http: HTTPClient

	func _init() -> void:
		_http = HTTPClient.new()

	func _ensure_connected() -> bool:
		var st := _http.get_status()
		if st == HTTPClient.STATUS_CONNECTED:
			_http.poll()
			st = _http.get_status()
			if st == HTTPClient.STATUS_CONNECTED:
				return true

		_http.close()
		var tls_opts := TLSOptions.client()
		var err := _http.connect_to_host(WIKIMEDIA_HOST, WIKIMEDIA_PORT, tls_opts)
		if err != OK:
			return false

		var start_ms := Time.get_ticks_msec()
		while true:
			var poll_err := _http.poll()
			if poll_err != OK:
				return false
			st = _http.get_status()
			if st == HTTPClient.STATUS_CONNECTED:
				return true
			if (
				st != HTTPClient.STATUS_CONNECTING
				and st != HTTPClient.STATUS_RESOLVING
			):
				return false
			if Time.get_ticks_msec() - start_ms > REQUEST_TIMEOUT_MS:
				return false
			OS.delay_msec(10)

		return false

	static func _get_header_ci(headers: Dictionary, target_name: String) -> String:
		var target_lower := target_name.to_lower()
		for key in headers.keys():
			if str(key).to_lower() == target_lower:
				return str(headers[key])
		return ""

	static func _parse_retry_after(headers: Dictionary, re_http_date: RegEx) -> float:
		var raw := _get_header_ci(headers, "Retry-After").strip_edges()
		if raw.is_empty():
			return 0.0
		if raw.is_valid_float() or raw.is_valid_int():
			var secs := float(raw)
			if is_finite(secs):
				return maxf(0.0, secs)
			return 0.0

		var m := re_http_date.search(raw)
		if m != null:
			var day := int(m.get_string(1))
			var mon_name := m.get_string(2).to_lower()
			var year := int(m.get_string(3))
			var hour := int(m.get_string(4))
			var minute := int(m.get_string(5))
			var second := int(m.get_string(6))
			if (
				HTTP_MONTHS.has(mon_name)
				and day >= 1 and day <= 31
				and hour >= 0 and hour <= 23
				and minute >= 0 and minute <= 59
				and second >= 0 and second <= 59
			):
				var dt := {
					"year": year,
					"month": int(HTTP_MONTHS[mon_name]),
					"day": day,
					"hour": hour,
					"minute": minute,
					"second": second,
				}
				var target_unix := Time.get_unix_time_from_datetime_dict(dt)
				if target_unix > 0:
					var now_unix := Time.get_unix_time_from_system()
					var delta := float(target_unix) - now_unix
					if is_finite(delta):
						return maxf(0.0, delta)
		return 0.0

	static func _decode_body(raw_bytes: PackedByteArray, content_encoding: String) -> Dictionary:
		if raw_bytes.is_empty():
			return {"ok": true, "text": ""}

		var working := raw_bytes
		var parts := Array(content_encoding.to_lower().split(",", false))
		parts.reverse()
		for part in parts:
			var enc := str(part).strip_edges()
			if enc == "gzip":
				var decomp := working.decompress_dynamic(MAX_DECOMPRESSED_BYTES, FileAccess.COMPRESSION_GZIP)
				if decomp.is_empty():
					return {"ok": false, "error": "gzip decompression failed"}
				working = decomp
			elif enc == "deflate":
				var decomp := working.decompress_dynamic(MAX_DECOMPRESSED_BYTES, FileAccess.COMPRESSION_DEFLATE)
				if decomp.is_empty():
					return {"ok": false, "error": "deflate decompression failed"}
				working = decomp

		return {"ok": true, "text": working.get_string_from_utf8()}

	func _perform_get(path: String) -> Dictionary:
		if not _ensure_connected():
			_http.close()
			OS.delay_msec(MIN_REQUEST_DELAY_MS)
			return {"ok": false, "transient": true, "error": "TLS connection failed"}

		var req_headers := PackedStringArray([
			"User-Agent: " + USER_AGENT,
			"Accept: application/json",
			"Accept-Encoding: gzip",
		])

		var err := _http.request(HTTPClient.METHOD_GET, path, req_headers)
		if err != OK:
			_http.close()
			OS.delay_msec(MIN_REQUEST_DELAY_MS)
			return {"ok": false, "transient": true, "error": "HTTP request send failed (%d)" % err}

		var start_ms := Time.get_ticks_msec()
		while _http.get_status() == HTTPClient.STATUS_REQUESTING:
			var poll_err := _http.poll()
			if poll_err != OK:
				_http.close()
				OS.delay_msec(MIN_REQUEST_DELAY_MS)
				return {"ok": false, "transient": true, "error": "HTTP poll error waiting for headers (%d)" % poll_err}
			if Time.get_ticks_msec() - start_ms > REQUEST_TIMEOUT_MS:
				_http.close()
				OS.delay_msec(MIN_REQUEST_DELAY_MS)
				return {"ok": false, "transient": true, "error": "Request timeout waiting for headers"}
			OS.delay_msec(10)

		var st := _http.get_status()
		if st != HTTPClient.STATUS_BODY and st != HTTPClient.STATUS_CONNECTED:
			_http.close()
			OS.delay_msec(MIN_REQUEST_DELAY_MS)
			return {"ok": false, "transient": true, "error": "Unexpected HTTPClient status (%d)" % st}

		if not _http.has_response():
			_http.close()
			OS.delay_msec(MIN_REQUEST_DELAY_MS)
			return {"ok": false, "transient": true, "error": "No HTTP response received"}

		var status_code := _http.get_response_code()
		var resp_headers := _http.get_response_headers_as_dictionary()

		var body_bytes := PackedByteArray()
		while _http.get_status() == HTTPClient.STATUS_BODY:
			if Time.get_ticks_msec() - start_ms > REQUEST_TIMEOUT_MS:
				_http.close()
				OS.delay_msec(MIN_REQUEST_DELAY_MS)
				return {"ok": false, "transient": true, "error": "Timeout reading response body"}
			var poll_err := _http.poll()
			if poll_err != OK:
				_http.close()
				OS.delay_msec(MIN_REQUEST_DELAY_MS)
				return {"ok": false, "transient": true, "error": "HTTP poll error reading body (%d)" % poll_err}
			var chunk := _http.read_response_body_chunk()
			if chunk.size() > 0:
				if body_bytes.size() + chunk.size() > MAX_DECOMPRESSED_BYTES:
					_http.close()
					OS.delay_msec(MIN_REQUEST_DELAY_MS)
					return {"ok": false, "transient": true, "error": "Response body exceeded maximum allowed size"}
				body_bytes.append_array(chunk)
			else:
				OS.delay_msec(5)

		var end_status := _http.get_status()
		var stream_ok := (end_status == HTTPClient.STATUS_CONNECTED or end_status == HTTPClient.STATUS_DISCONNECTED)

		# Mandatory >= 1.05s polite pause after every completed request before starting the next.
		OS.delay_msec(MIN_REQUEST_DELAY_MS)

		if not stream_ok:
			_http.close()
			return {"ok": false, "transient": true, "error": "Connection broken while reading body (%d)" % end_status}

		return {
			"ok": true,
			"status": status_code,
			"headers": resp_headers,
			"body_bytes": body_bytes,
		}

	static func _sleep_remaining_backoff(wait_sec: float) -> void:
		var extra_ms := int(ceil((wait_sec - MIN_REQUEST_INTERVAL_SEC) * 1000.0))
		if extra_ms > 0:
			OS.delay_msec(extra_ms)

	func query(params: Dictionary, re_http_date: RegEx) -> Variant:
		var full_params := params.duplicate()
		full_params["format"] = "json"
		full_params["maxlag"] = str(MAXLAG_SECONDS)

		var query_parts := PackedStringArray()
		var keys := full_params.keys()
		keys.sort()
		for k in keys:
			query_parts.append("%s=%s" % [str(k).uri_encode(), str(full_params[k]).uri_encode()])
		var path := "%s?%s" % [WIKIMEDIA_API_PATH, "&".join(query_parts)]

		for attempt in range(MAX_RETRIES + 1):
			var resp := _perform_get(path)
			if not bool(resp["ok"]):
				if attempt >= MAX_RETRIES:
					print("[WARN] Error de red tras %d reintentos (%s); omitiendo lote." % [MAX_RETRIES, str(resp["error"])])
					return null
				var wait_sec := maxf(2.0 * pow(2.0, float(attempt)), MIN_REQUEST_INTERVAL_SEC)
				print("[WAIT] Error transitorio (%s); reintentando en %.1fs..." % [str(resp["error"]), wait_sec])
				_sleep_remaining_backoff(wait_sec)
				continue

			var status_code: int = int(resp["status"])
			var resp_headers: Dictionary = resp["headers"]
			var retry_after := _parse_retry_after(resp_headers, re_http_date)

			if status_code == 429 or status_code == 503:
				if attempt >= MAX_RETRIES:
					print("[WARN] HTTP %d tras %d reintentos; omitiendo lote." % [status_code, MAX_RETRIES])
					return null
				var wait_sec := maxf(retry_after, maxf(2.0 * pow(2.0, float(attempt)), MIN_REQUEST_INTERVAL_SEC))
				print("[WAIT] HTTP %d (Retry-After=%.1fs); esperando %.1fs..." % [status_code, retry_after, wait_sec])
				_sleep_remaining_backoff(wait_sec)
				continue

			if status_code < 200 or status_code >= 300:
				print("[WARN] HTTP %d no recuperable en consulta API; omitiendo lote." % status_code)
				return null

			var content_encoding := _get_header_ci(resp_headers, "Content-Encoding")
			var decoded := _decode_body(resp["body_bytes"], content_encoding)
			if not bool(decoded["ok"]):
				if attempt >= MAX_RETRIES:
					print("[WARN] Error de compresión tras %d reintentos (%s); omitiendo lote." % [MAX_RETRIES, str(decoded["error"])])
					return null
				var wait_sec := maxf(2.0 * pow(2.0, float(attempt)), MIN_REQUEST_INTERVAL_SEC)
				print("[WAIT] Error de compresión (%s); reintentando en %.1fs..." % [str(decoded["error"]), wait_sec])
				_sleep_remaining_backoff(wait_sec)
				continue

			var json := JSON.new()
			var parse_err := json.parse(str(decoded["text"]))
			if parse_err != OK:
				if attempt >= MAX_RETRIES:
					print("[WARN] Error JSON tras %d reintentos (%s); omitiendo lote." % [MAX_RETRIES, json.get_error_message()])
					return null
				var wait_sec := maxf(2.0 * pow(2.0, float(attempt)), MIN_REQUEST_INTERVAL_SEC)
				print("[WAIT] Error JSON (%s); reintentando en %.1fs..." % [json.get_error_message(), wait_sec])
				_sleep_remaining_backoff(wait_sec)
				continue

			if not (json.data is Dictionary):
				print("[WARN] Respuesta API inesperada (JSON no es objeto); omitiendo lote.")
				return null

			var data: Dictionary = json.data
			var api_error_raw: Variant = data.get("error", null)
			if api_error_raw is Dictionary:
				var api_error: Dictionary = api_error_raw
				var err_code := "" if api_error.get("code", null) == null else str(api_error.get("code", ""))
				if err_code == "maxlag":
					if attempt >= MAX_RETRIES:
						print("[WARN] Error maxlag tras %d reintentos; omitiendo lote." % MAX_RETRIES)
						return null
					var wait_sec := maxf(retry_after, maxf(2.0 * pow(2.0, float(attempt)), MIN_REQUEST_INTERVAL_SEC))
					print("[WAIT] API maxlag; esperando %.1fs antes de reintentar..." % wait_sec)
					_sleep_remaining_backoff(wait_sec)
					continue
				var err_info := "" if api_error.get("info", null) == null else str(api_error.get("info", ""))
				print("[WARN] Error API Wikimedia (%s): %s" % [err_code, err_info])
				return null

			return data

		return null
