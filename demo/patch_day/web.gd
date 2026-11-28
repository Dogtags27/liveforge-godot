extends RefCounted
## Browser and phone helpers for Patch Day's web build: touch detection, full screen, landscape
## lock, keeping the screen awake, and vibration. In web builds these call the small `PatchDay` helper
## that export_presets.cfg puts in the page's <head>; elsewhere full screen toggles the desktop window
## and the rest does nothing.
## Browsers only allow full screen, orientation lock and wake lock in response to a tap, so call them
## from a button press. The page helper retries a refused full-screen request on the next tap.

const C := preload("res://demo/patch_day/pd_const.gd")

## Set once any touch arrives (touch laptops, tablets): the touch controls then appear.
static var touch_seen := false


static func is_web() -> bool:
	return OS.has_feature("web")


static var _mobile := -1


## A phone or tablet browser (or `-- --touch` for testing touch controls on a desktop). Cached.
static func is_mobile() -> bool:
	if _mobile < 0:
		_mobile = 1 if (OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.has_feature("mobile")
				or C.has_user_flag("--touch") or (is_web() and bool(_js("PatchDay.isTouch()")))) else 0
	return _mobile == 1


## Show the on-screen joystick and dash button.
static func touch_mode() -> bool:
	return is_mobile() or touch_seen


static func is_ios() -> bool:
	return OS.has_feature("web_ios") or (is_web() and bool(_js("PatchDay.isIOS()")))


## Running as an installed home-screen app (already full screen).
static func is_standalone() -> bool:
	return is_web() and bool(_js("PatchDay.isStandalone()"))


## True where a full-screen request can work (not iPhone Safari, which has no full-screen API).
static func can_fullscreen() -> bool:
	if is_web():
		return bool(_js("PatchDay.canFullscreen()"))
	return not OS.has_feature("mobile")


static func is_fullscreen() -> bool:
	if is_web():
		return bool(_js("PatchDay.isFullscreen()"))
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


## Full screen + landscape lock (call from a tap). Desktop: toggles the window.
static func set_fullscreen(on: bool) -> void:
	if is_web():
		_js("PatchDay.fullscreen()" if on else "PatchDay.exitFullscreen()")
	elif not OS.has_feature("mobile"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)


## Keeps the phone screen from dimming while playing (Screen Wake Lock API, where supported).
static func keep_awake() -> void:
	if is_web():
		_js("PatchDay.keepAwake()")


## The public demo's Live Ops dashboard is reachable from this page (the page helper checks once).
static func has_live_ops() -> bool:
	return is_web() and bool(_js("PatchDay.liveOps"))


## Opens the Live Ops dashboard in a new window (call from a tap).
static func open_live_ops() -> void:
	if is_web():
		_js("PatchDay.openLiveOps()")


## True once after the Live Ops dashboard changed something: refresh flags now.
static func take_refresh() -> bool:
	return is_web() and bool(_js("PatchDay.takeRefresh()"))


## True when the page is driven by browser automation (navigator.webdriver), e.g. a headless test tool.
static func is_automated() -> bool:
	return is_web() and bool(_js("navigator.webdriver === true"))


## A short buzz (Android browsers; iPhones ignore it).
static func vibrate(ms: int) -> void:
	if is_web():
		_js("PatchDay.vibrate(%d)" % ms)


static func _js(code: String) -> Variant:
	var bridge := Engine.get_singleton("JavaScriptBridge") if Engine.has_singleton("JavaScriptBridge") else null
	if bridge == null:
		return null
	return bridge.call("eval", "(typeof PatchDay !== 'undefined') ? (%s) : null" % code, true)
