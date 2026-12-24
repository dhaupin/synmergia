## WebStreamUrl -- the one URL law for web-only stream fetches (models, audio).
##
## THE ABSOLUTE-URL LAW (found in live web frames, 2026-12-23): HTTPRequest
## refuses a bare path with ERR_INVALID_PARAMETER (31, "Error parsing URL")
## before any request leaves the page. The terrain tile fetch prefixes
## window.location.origin (globe_clipmap._web_origin); the model and audio
## streams route through this class for the same rule. A blank origin keeps
## the relative path (the headless test shape), never invents a host.
extends RefCounted
class_name WebStreamUrl


## Prefix a stream path with the page origin; a trailing slash is trimmed and
## a blank origin keeps the path.
static func absolute(rel_url: String, origin: String) -> String:
	var base: String = origin.strip_edges().rstrip("/")
	if base.is_empty():
		return rel_url
	return base + rel_url


## The page origin on web (the scheme + host HTTPRequest needs); "" off-web.
static func page_origin() -> String:
	if not OS.has_feature("web"):
		return ""
	var o = JavaScriptBridge.eval("window.location.origin", true)
	return str(o) if o != null else ""
