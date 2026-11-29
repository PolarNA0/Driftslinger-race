extends Control

# Shown on the Settings screen so a player can tell which build they are running
# (and a bug report can name it). Keep in step with the release tag.
const VERSION := "1.7"

# The shell around the game: a full-screen, tabbed menu (Play / Garage / Editor /
# Account, with Settings in the top bar), the track editor, the leaderboard, run
# history, accounts, and the overlays for pause / crash / finish / replay-done.
#
# The simulation lives in Game (a Node2D) which draws itself through Renderer2D;
# this Control sits above it and owns only the interface. Background taps that
# miss a button reach _unhandled_input and drive the one-button mechanic, so the
# buttons never accidentally swing the car.

var game: Game
var audio: GameAudio

var shell: MenuShell                 # the full-screen frame (top bar, tabs, content)
var tab_pages := {}                  # tab name -> Control
var tab_cols := []                   # the scroll columns inside tab pages, for resize
var mode_bar: HBoxContainer
var play_track_label: Label
var play_best_label: Label
var play_cta_label: Label
var medals_label: Label
var track_section: VBoxContainer     # the track chooser, hidden in endless
var car_preview: TextureRect
var car_name_label: Label
var acct_overview: VBoxContainer     # the account tab's summary, rebuilt on sign in/out
var acct_form: VBoxContainer         # the sign-in form, shown on demand
var settings_col: VBoxContainer
var key_buttons := {}                # "play"/"reset"/"pause" -> the rebind button
var key_capturing := ""              # which binding a key press will capture, "" for none
var input_key := KEY_SPACE           # the bound play key on a desktop keyboard
var reset_key := KEY_R               # restarts the current run
var pause_key := KEY_ESCAPE          # pauses and resumes the current run
var _drift_sources := {}

var menu_seed := 1
var menu_mode := "speedrun"
var ghost_mode := "off"
var car_skin := 0
var audio_master := 0.85
var audio_music := 0.65
var audio_sfx := 0.9
var haptics_on := true
var reduced_motion := false
var tutorial_done := false

var editor: TrackEditor           # the full-screen track editor overlay
var editor_list: VBoxContainer    # the Editor tab's track rows
var custom_section: VBoxContainer # "My tracks" on the Play tab
var custom_list: VBoxContainer    # the custom-track rows on the Play tab

var dlg_root: Control             # the shared prompt/confirm dialog
var dlg_title: Label
var dlg_body: Label
var dlg_input: LineEdit
var dlg_ok: Button
var dlg_cancel: Button
var dlg_accept: Callable = Callable()

var board_seed := 1
var board_mode := "speedrun"   # "speedrun" ranks times, "endless" ranks distances
var board_page_no := 1
var _board_cache := {}
var _boards_loading := {}
var watching: Variant = null   # {kind, seed, name, time, label, tag, sub}

var acct_mode := "login"
var overlay := ""              # the modal overlay currently shown, "" for none

var layer: CanvasLayer
var ui_root: Control

# --- nodes -------------------------------------------------------------------
var hud_mode: Label
var hud_dist: Label
var hud_sub: Label
var hud_pb_delta: Label
var hud_wr_delta: Label
var hint_label: Label
var run_pb_time: Variant = null
var run_pb_dist: Variant = null
var run_wr_time: Variant = null
var run_wr_dist: Variant = null
var btn_pause: Button
var btn_restart_round: Button
var watch_badge: PanelContainer
var watch_label: Label

var overlays := {}             # name -> Control (full-rect root)
var overlay_cards := []        # the card columns, so a resize can re-widen them
var overlay_panels := []       # the sheet panels, so a resize can centre them
var mode_buttons := {}         # "speedrun"/"endless" -> Button
var ghost_buttons := {}        # "off"/"self" -> Button
var track_buttons := []        # one per track, in order
var track_pb_labels := {}      # track number -> the Label under it showing the best
var track_medals := {}         # track number -> the MedalIcon in the chip corner
var daily_section: Control
var daily_title: Label
var daily_sub: Label
var daily_button: Button
var daily_challenge: Dictionary = {}
var car_buttons := []
var lb_title: Label
var lb_note: Label
var lb_rows: VBoxContainer
var lb_page_label: Label
var lb_prev: Button
var lb_next: Button
var hist_sub: Label
var hist_rows: VBoxContainer
var acct_title: Label
var acct_user: LineEdit
var acct_email: LineEdit
var acct_pass: LineEdit
var acct_error: Label
var acct_submit: Button
var acct_toggle: Button
var dead_tag: Label
var dead_dist: Label
var dead_sub: Label
var finish_tag: Label
var finish_time: Label
var finish_sub: Label
var finish_pb_delta: Label
var finish_wr_delta: Label
var finish_rank: Label
var btn_watch: Button
var btn_finish_wr: Button
var btn_finish_lb: Button
var finish_medal: Label
var settings_master: HSlider
var settings_music: HSlider
var settings_sfx: HSlider
var settings_haptics: Button
var settings_motion: Button
var replay_tag: Label
var replay_sub: Label


func _ready() -> void:
	menu_seed = int(Storage.get_pref("track", 1))
	# A built-in track number, or one of the player's own tracks. A custom id whose
	# track has been deleted falls back to track 1 rather than loading nothing.
	if not Tracks.is_menu_track(menu_seed) and not CustomTracks.has(menu_seed):
		menu_seed = 1
	menu_mode = str(Storage.get_pref("mode", "speedrun"))
	if menu_mode != "endless":
		menu_mode = "speedrun"
	ghost_mode = str(Storage.get_pref("ghostMode", "off"))
	# The baked-record ghost is gone; an old preference for it falls back to off.
	if not ["off", "self"].has(ghost_mode):
		ghost_mode = "off"
	car_skin = int(Storage.get_pref("carSkin", 0))
	if car_skin < 0 or car_skin >= Renderer2D.CAR_MODELS.size():
		car_skin = 0
	audio_master = clampf(float(Storage.get_pref("audioMaster", 0.85)), 0.0, 1.0)
	audio_music = clampf(float(Storage.get_pref("audioMusic", 0.65)), 0.0, 1.0)
	audio_sfx = clampf(float(Storage.get_pref("audioSfx", 0.9)), 0.0, 1.0)
	haptics_on = bool(Storage.get_pref("haptics", true))
	reduced_motion = bool(Storage.get_pref("reducedMotion", false))
	tutorial_done = bool(Storage.get_pref("tutorialDone", false))
	Haptics.enabled = haptics_on
	# The desktop keys, rebindable in Settings. Space to play, R to reset, Esc to
	# pause. The defaults live here so a fresh install has them without a pref write.
	input_key = int(Storage.get_pref("inputKey", KEY_SPACE))
	reset_key = int(Storage.get_pref("resetKey", KEY_R))
	pause_key = int(Storage.get_pref("pauseKey", KEY_ESCAPE))

	game = Game.new()
	add_child(game)
	game.changed.connect(_on_game_change)
	game.ticked.connect(_on_tick)
	game.car_skin = car_skin
	game.reduced_motion = reduced_motion

	audio = GameAudio.new()
	add_child(audio)
	audio.attach_game(game)
	audio.set_volumes(audio_master, audio_music, audio_sfx)
	game.sfx.connect(_on_sfx)
	# A custom track id resolves to its op list, and a daily seed to today's
	# track plus its modifier; a built-in track needs no provider.
	game.opts_provider = func(seed: int) -> Dictionary:
		if Daily.is_daily(seed):
			return Daily.opts(Daily.challenge_for_seed(seed))
		return CustomTracks.opts_for_id(seed)

	layer = CanvasLayer.new()
	add_child(layer)
	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = UiTheme.build()
	layer.add_child(ui_root)

	_build_hud()
	_build_shell()
	_build_dialog()
	_build_board()
	_build_history()
	_build_dead()
	_build_finish()
	_build_replay_done()
	_build_pause()
	_build_tutorial()

	_to_menu()
	if not tutorial_done and DisplayServer.get_name() != "headless":
		_show_only("tutorial")
	_boot_account()

	# A screenshot hook for headless visual checks: `--shot <path> [--shot-menu]`
	# saves one frame and quits. Default shows a run in progress; `--shot-menu`
	# shows the menu instead. `--shot-tab <garage|editor|play|account|settings>` opens a tab.
	get_viewport().size_changed.connect(_layout_cards)
	_layout_cards()

	if OS.get_cmdline_user_args().has("--shot"):
		_capture_after(1.0)


func _capture_after(secs: float) -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--shot-tab"):
		var which: String = args[args.find("--shot-tab") + 1]
		match which:
			"garage", "play", "account", "editor":
				_to_menu()
				shell.select(which)
			"settings":
				_to_menu()
				_open_settings()
			_: _to_menu()
	elif args.has("--shot-overlay"):
		var which: String = args[args.find("--shot-overlay") + 1]
		match which:
			"tracks": _show_tracks()
			"board": _show_leaderboard(menu_seed)
			"history": _show_history()
			"account": _to_menu(); shell.select("account")
			"tutorial": _show_tutorial()
			"editor":
				# The editor is the one screen whose whole point is how it looks, so it
				# needs a headless shot like the menu has. A new track has no pieces,
				# which is exactly the empty canvas a player first sees.
				var t: Variant = CustomTracks.new_track()
				if t != null:
					_open_editor(int(t["id"]))
			_: _to_menu()
	elif not args.has("--shot-menu"):
		_start_run(menu_seed)
	await get_tree().create_timer(secs).timeout
	var img := get_viewport().get_texture().get_image()
	var path: String = args[args.find("--shot") + 1] if args.size() > args.find("--shot") + 1 else "user://shot.png"
	img.save_png(path)
	print("saved ", path, " ", img.get_width(), "x", img.get_height())
	get_tree().quit()


# =============================================================================
# Small helpers
# =============================================================================

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UiTheme.font_for_size(size))
	l.add_theme_font_size_override("font_size", size)
	return l


func _tap(b: Button) -> void:
	b.pressed.connect(func():
		if audio != null:
			audio.play("ui_click"))


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	_tap(b)
	b.pressed.connect(cb)
	return b


# A primary action (Race, Try again): drawn in the signal accent, so the thing a
# player most likely wants is the thing that stands out.
func _primary_button(text: String, cb: Callable) -> Button:
	var b := _button(text, cb)
	b.theme_type_variation = "PrimaryButton"
	return b


# A quiet secondary action (Back, Exit, the top-corner icons).
func _ghost_button(text: String, cb: Callable) -> Button:
	var b := _button(text, cb)
	b.theme_type_variation = "GhostButton"
	return b


# The round restart button: a ghost chip at the bottom centre carrying a drawn
# retry icon. The icon is geometry rather than a character because the theme font
# has no rotation arrow (see retry_icon.gd), and a missing glyph reads as a box.
func _round_icon_button(cb: Callable) -> Button:
	var size := 52.0
	var b := Button.new()
	b.theme_type_variation = "GhostButton"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(size, size)
	b.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	b.offset_left = -size / 2.0
	b.offset_right = size / 2.0
	b.offset_top = -size - 22.0
	b.offset_bottom = -22.0
	_tap(b)
	b.pressed.connect(cb)
	var icon := RetryIcon.new()
	icon.color = UiTheme.INK
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 13
	icon.offset_top = 13
	icon.offset_right = -13
	icon.offset_bottom = -13
	b.add_child(icon)
	ui_root.add_child(b)
	return b


func _row(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


func _col(sep: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


# A modal overlay: dim background, a centred card, and a returned column to fill.
#
# The card sits in a ScrollContainer, so an overlay taller than a short screen
# scrolls instead of running its bottom controls off the display where they cannot
# be pressed. That was the bug with the old menu: the card wanted 851px on an
# 820px-tall viewport and the account buttons below the fold were unreachable.
func _new_overlay(name: String, title: String = "", height_frac: float = 0.82) -> VBoxContainer:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.visible = false
	ui_root.add_child(root)
	overlays[name] = root

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.62)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	# A bottom sheet, not a floating dialog: it is reachable with a thumb, has a
	# drag handle, and scrolls internally when the content is tall.
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Sheet"
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0 - height_frac
	panel.anchor_bottom = 1.0
	panel.offset_left = 12
	panel.offset_right = -12
	panel.offset_top = 0
	panel.offset_bottom = 0
	root.add_child(panel)
	overlay_panels.append(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)

	var outer := _col(10)
	margin.add_child(outer)
	var handle := ColorRect.new()
	handle.color = UiTheme.SURFACE_EDGE
	handle.custom_minimum_size = Vector2(36, 4)
	handle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	handle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(handle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# When the Android keyboard raises it shrinks the viewport, and without this the
	# focused LineEdit stays where it was and ends up behind the keyboard - which
	# reads as "the keyboard does not show up". See "The on-screen keyboard".
	scroll.follow_focus = true
	outer.add_child(scroll)

	var inner := MarginContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	var col := _col(10)
	col.custom_minimum_size = Vector2(280, 0)
	inner.add_child(col)
	overlay_cards.append(col)
	if title != "":
		col.add_child(_card_title(title))
	return col


# Cards are sized for a phone portrait window by default, but on a wide desktop
# window the 420px logical card would float in a sea of background, so the width
# tracks the viewport between a floor (never narrower than a phone card) and a
# ceiling (never a full-width slab on an ultrawide monitor).
func _layout_cards() -> void:
	var vw := get_viewport_rect().size.x
	# Modal cards keep a phone-ish width so a dialog reads as a dialog.
	var w := clampf(vw * 0.46, 280.0, 520.0)
	for c in overlay_cards:
		c.custom_minimum_size = Vector2(w, 0)
	for p in overlay_panels:
		var left := maxf(12.0, (vw - w) * 0.5)
		p.offset_left = left
		p.offset_right = -left
	# Tab content is a full-width column on a phone and a capped centred column on a
	# desktop, so a wide window does not stretch controls edge to edge.
	var tw := clampf(vw - 28.0, 280.0, 720.0)
	for c in tab_cols:
		c.custom_minimum_size = Vector2(tw, 0)


# The heading of an overlay card: accent, a touch larger, and separated from the
# body so a card reads as a titled panel rather than a stack of rows.
func _card_title(text: String) -> Label:
	return _style_title(_label(text, 26))


# --- Prompt / confirm dialog -------------------------------------------------
# One modal serves both renaming (a text field) and deleting (a yes/no). It sits
# above everything, including the track editor, so a rename from the Editor tab
# works whether the editor is open or not.

func _build_dialog() -> void:
	dlg_root = Control.new()
	dlg_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	dlg_root.visible = false
	dlg_root.mouse_filter = Control.MOUSE_FILTER_STOP
	ui_root.add_child(dlg_root)

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.66)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	dlg_root.add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The dialog's LineEdit is in here, so it needs the same follow_focus as the
	# overlays; see the note in `_new_overlay`.
	scroll.follow_focus = true
	dlg_root.add_child(scroll)

	var centre := CenterContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(centre)

	var panel := PanelContainer.new()
	centre.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var col := _col(10)
	col.custom_minimum_size = Vector2(300, 0)
	margin.add_child(col)

	dlg_title = _style_title(_label("", 22))
	col.add_child(dlg_title)
	dlg_body = _label("", 14)
	dlg_body.add_theme_color_override("font_color", UiTheme.INK_DIM)
	dlg_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(dlg_body)
	dlg_input = LineEdit.new()
	dlg_input.max_length = CustomTracks.MAX_NAME
	col.add_child(dlg_input)
	var row := _row(8)
	col.add_child(row)
	dlg_cancel = _button("Cancel", _close_dialog)
	dlg_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dlg_cancel)
	dlg_ok = _primary_button("OK", _accept_dialog)
	dlg_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dlg_ok)
	dlg_input.text_submitted.connect(func(_t): _accept_dialog())


func _ask_text(title: String, value: String, cb: Callable) -> void:
	dlg_title.text = title
	dlg_body.visible = false
	dlg_input.visible = true
	dlg_input.text = value
	dlg_input.grab_focus()
	dlg_input.select_all()
	dlg_ok.text = "Save"
	dlg_accept = cb
	dlg_root.visible = true


func _confirm(title: String, body: String, cb: Callable, ok_label: String = "Delete") -> void:
	dlg_title.text = title
	dlg_body.text = body
	dlg_body.visible = true
	dlg_input.visible = false
	dlg_ok.text = ok_label
	dlg_accept = cb
	dlg_root.visible = true


func _accept_dialog() -> void:
	var cb := dlg_accept
	_close_dialog()
	if cb.is_valid():
		if dlg_input.visible:
			cb.call(dlg_input.text)
		else:
			cb.call()


func _close_dialog() -> void:
	dlg_root.visible = false
	dlg_accept = Callable()


# Accent-colour a heading label (used for the cards whose heading text changes at
# runtime: the account card and the run-end tags).
func _style_title(l: Label) -> Label:
	l.add_theme_color_override("font_color", UiTheme.INK)
	l.add_theme_font_override("font", UiTheme.font_weight(700))
	l.custom_minimum_size = Vector2(0, 36)
	return l


func _show_only(name: String) -> void:
	for key in overlays:
		overlays[key].visible = (key == name)
	# "menu" is not a card any more: it is the full-screen shell, shown whenever no
	# modal overlay is up.
	if shell != null:
		shell.visible = (name == "menu")
	overlay = name


func _hide_overlays() -> void:
	for key in overlays:
		overlays[key].visible = false
	if shell != null:
		shell.visible = false
	overlay = ""


func _show_round_button(on: bool) -> void:
	btn_restart_round.visible = on


func _show_watch_badge(text: String) -> void:
	watch_label.text = text
	watch_badge.visible = true


func _hide_watch_badge() -> void:
	watch_badge.visible = false


func _player_name() -> String:
	var who := Account.current_account()
	return who if who != "" else "You"


# =============================================================================
# HUD
# =============================================================================

func _hud_shadow(l: Label, strength: int = 3) -> void:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", strength)


func _hud_mark(text: String) -> Label:
	var l := _label(text, 12)
	l.add_theme_font_override("font", UiTheme.font_weight(600))
	l.add_theme_color_override("font_color", UiTheme.HUD_DIM)
	_hud_shadow(l)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build_hud() -> void:
	var top := _col(1)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 20
	top.offset_right = -92
	top.offset_top = 16
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(top)

	hud_mode = _label("SPEEDRUN", 10)
	hud_mode.add_theme_font_override("font", UiTheme.font_weight(600))
	hud_mode.add_theme_color_override("font_color", UiTheme.HUD_DIM)
	hud_mode.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hud_shadow(hud_mode)
	hud_mode.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(hud_mode)

	hud_dist = _label("0.000s", 32)
	hud_dist.add_theme_font_override("font", UiTheme.font_weight(700))
	hud_dist.add_theme_color_override("font_color", UiTheme.HUD_INK)
	_hud_shadow(hud_dist, 4)
	hud_dist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(hud_dist)

	hud_sub = _label("best --", 12)
	hud_sub.add_theme_color_override("font_color", UiTheme.HUD_DIM)
	_hud_shadow(hud_sub)
	hud_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(hud_sub)

	# The deltas are a live comparison, not a second score, so they sit directly
	# under the clock as one small cluster instead of a dashboard row.
	var marks := _row(10)
	marks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(marks)
	hud_pb_delta = _hud_mark("PB --")
	marks.add_child(hud_pb_delta)
	hud_wr_delta = _hud_mark("WR --")
	marks.add_child(hud_wr_delta)

	# Name the input the player actually has: a phone taps the screen, a desktop
	# holds the mouse or Space. A touch-first hint on a laptop reads as "I need a
	# touchscreen".
	hint_label = _label("", 16)
	hint_label.add_theme_color_override("font_color", UiTheme.HUD_INK)
	_hud_shadow(hint_label, 4)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.anchor_left = 0.05
	hint_label.anchor_right = 0.95
	hint_label.anchor_top = 0.5
	hint_label.anchor_bottom = 0.5
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(hint_label)

	btn_pause = _ghost_button("II", _on_pause)
	btn_pause.focus_mode = Control.FOCUS_NONE
	_anchor(btn_pause, Control.PRESET_TOP_RIGHT, 16, 44)
	btn_restart_round = _round_icon_button(_on_restart_round)
	btn_restart_round.visible = false

	watch_badge = PanelContainer.new()
	watch_badge.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	watch_badge.offset_left = 14
	watch_badge.offset_right = -14
	watch_badge.offset_bottom = -22
	watch_badge.visible = false
	ui_root.add_child(watch_badge)
	var wb := _row(8)
	watch_badge.add_child(wb)
	watch_label = _label("", 15)
	watch_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wb.add_child(watch_label)
	wb.add_child(_button("Exit", _to_menu))
	wb.add_child(_button("×", func(): watch_badge.visible = false))


# Pin a square button to a top corner. `inset` is the gap from the corner; on the
# right the offsets are measured inward from the right edge, so both are negative.
func _anchor(b: Button, preset: int, inset: float, size: float) -> void:
	b.custom_minimum_size = Vector2(size, size)
	b.set_anchors_preset(preset)
	if preset == Control.PRESET_TOP_RIGHT:
		b.offset_right = -inset
		b.offset_left = -inset - size
	else:
		b.offset_left = inset
		b.offset_right = inset + size
	b.offset_top = inset
	b.offset_bottom = inset + size
	ui_root.add_child(b)


# =============================================================================
# Menu: the full-screen tabbed shell
# =============================================================================

func _build_shell() -> void:
	shell = MenuShell.new()
	ui_root.add_child(shell)
	shell.tab_changed.connect(_on_tab)
	shell.settings_pressed.connect(_open_settings)
	shell.visible = false
	# add_child runs MenuShell._ready synchronously, so content exists here.
	_build_play_tab()
	_build_garage_tab()
	_build_editor_tab()
	_build_account_tab()
	_build_settings_page()
	shell.select("play")

	# The track editor is a full-screen overlay over the shell, not a tab page: it
	# wants the whole window while it is open. App owns it so a run can launch from
	# it and come back to it.
	editor = TrackEditor.new()
	editor.app = self
	editor.closed.connect(_on_editor_closed)
	editor.play_requested.connect(_on_editor_play)
	ui_root.add_child(editor)


# A tab page: a full-rect scroll area with a centred, width-capped column, so the
# content reads as a phone app on a phone and as a centred column on a desktop
# instead of controls stretched edge to edge.
func _new_tab(name: String) -> VBoxContainer:
	var page := Control.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.content.add_child(page)
	tab_pages[name] = page

	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The account tab's LineEdits live in here; see the note in `_new_overlay`.
	scroll.follow_focus = true
	page.add_child(scroll)

	# A centred band whose single column is capped at a phone-ish width: content
	# reads from the top of the sheet and stays a column on a wide desktop rather
	# than stretching edge to edge.
	var band := HBoxContainer.new()
	band.alignment = BoxContainer.ALIGNMENT_CENTER
	band.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(band)
	var col := _col(12)
	col.custom_minimum_size = Vector2(280, 0)
	col.size_flags_horizontal = Control.SIZE_FILL
	band.add_child(col)
	tab_cols.append(col)
	return col


func _on_tab(name: String) -> void:
	for key in tab_pages:
		tab_pages[key].visible = (key == name)
	match name:
		"play":
			shell.set_title("Play", "Pick a track and go")
			_refresh_custom_list()
			_refresh_daily()
		"garage":
			shell.set_title("Garage", "Choose your car")
		"editor":
			shell.set_title("Editor", "Build your own tracks")
			_refresh_editor_list()
		"account":
			shell.set_title("Account", "Your name, your times")
			_refresh_account_page()


# --- Play tab ---------------------------------------------------------------

func _build_play_tab() -> void:
	var col := _new_tab("play")

	# Mode lives at the very top: endless is a different game from a track run.
	mode_bar = _row(8)
	col.add_child(mode_bar)
	mode_buttons["speedrun"] = _segment(mode_bar, "clock", "Tracks", func(): _set_mode("speedrun"))
	mode_buttons["endless"] = _segment(mode_bar, "infinity", "Endless", func(): _set_mode("endless"))

	# Today's challenge is one compact row: the track and modifier on the left, the
	# action on the right. It is local-only, so it sits above the normal chooser.
	daily_section = _col(6)
	col.add_child(daily_section)
	daily_section.add_child(_section("Daily"))
	var daily_card := PanelContainer.new()
	daily_card.theme_type_variation = "SubCard"
	daily_section.add_child(daily_card)
	var dh := _row(12)
	daily_card.add_child(dh)
	var dtext := _col(2)
	dtext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh.add_child(dtext)
	daily_title = _label("", 17)
	dtext.add_child(daily_title)
	daily_sub = _label("", 12)
	daily_sub.add_theme_color_override("font_color", UiTheme.INK_DIM)
	daily_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dtext.add_child(daily_sub)
	daily_button = _primary_button("Play", _play_daily)
	daily_button.custom_minimum_size = Vector2(88, 44)
	dh.add_child(daily_button)

	# The track chooser only applies to a time attack: endless is one open road, so
	# the whole section is hidden in that mode rather than shown and ignored.
	track_section = _col(8)
	col.add_child(track_section)
	var thead := _row(10)
	track_section.add_child(thead)
	var tinfo := _col(0)
	tinfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	thead.add_child(tinfo)
	play_track_label = _label("Track 1", 20)
	tinfo.add_child(play_track_label)
	play_best_label = _label("best --", 12)
	play_best_label.add_theme_color_override("font_color", UiTheme.INK_DIM)
	tinfo.add_child(play_best_label)
	medals_label = _label("", 11)
	medals_label.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	medals_label.clip_text = true
	medals_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	medals_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	thead.add_child(medals_label)
	var tgrid := _col(0)
	track_section.add_child(tgrid)
	_build_track_list(tgrid)

	# The ghost picker is two chips, so it lives inline on the Play tab.
	col.add_child(_section("Ghost"))
	var gbar := _row(6)
	col.add_child(gbar)
	ghost_buttons["off"] = _segment(gbar, "ghost", "Off", func(): _set_ghost("off"))
	ghost_buttons["self"] = _segment(gbar, "clock", "Your best", func(): _set_ghost("self"))

	var more := _row(8)
	col.add_child(more)
	more.add_child(_action_button("trophy", "Leaderboard", func(): _show_leaderboard(menu_seed)))
	more.add_child(_action_button("clock", "Replays", _show_history))

	# Custom tracks live under the built-in grid: the same picker, one row per track.
	custom_section = _col(6)
	col.add_child(custom_section)
	custom_section.add_child(_section("My tracks"))
	custom_list = _col(6)
	custom_section.add_child(custom_list)
	_refresh_custom_list()

	# The race action stays at the bottom of the Play tab, above the tab bar, so a
	# long track grid never buries it. The scroll column gets a spacer so the last
	# card can still be scrolled clear of the footer.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 128)
	col.add_child(spacer)
	var page: Control = tab_pages["play"]
	var cta_wrap := HBoxContainer.new()
	cta_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	cta_wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cta_wrap.offset_left = 16
	cta_wrap.offset_right = -16
	cta_wrap.offset_top = -112
	cta_wrap.offset_bottom = -12
	page.add_child(cta_wrap)
	var cta := PanelContainer.new()
	cta.custom_minimum_size = Vector2(360, 0)
	cta.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cta_wrap.add_child(cta)
	var cc := _col(4)
	cta.add_child(cc)
	play_cta_label = _label("", 11)
	play_cta_label.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	play_cta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cc.add_child(play_cta_label)
	var race := _primary_button("Race", func(): _start_run(menu_seed))
	race.custom_minimum_size = Vector2(0, 48)
	cc.add_child(race)


# --- Editor tab -------------------------------------------------------------

func _build_editor_tab() -> void:
	var col := _new_tab("editor")
	var intro := _label("Build your own roads. Tap one to edit it, or start a new one.", 13)
	intro.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(intro)
	col.add_child(_primary_button("New track", _new_custom_track))
	editor_list = _col(6)
	col.add_child(editor_list)
	_refresh_editor_list()


# The list of custom tracks: one card per track, with rename / duplicate / delete.
# Tapping the card itself opens the editor for that track.
func _refresh_editor_list() -> void:
	if editor_list == null:
		return
	for c in editor_list.get_children():
		c.queue_free()
	var tracks := CustomTracks.list()
	if tracks.is_empty():
		var empty := _label("No tracks yet. Tap New track to make one.", 13)
		empty.add_theme_color_override("font_color", UiTheme.INK_MUTE)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		editor_list.add_child(empty)
		return
	for t in tracks:
		var row: Dictionary = t
		editor_list.add_child(_custom_row(row))


func _custom_row(t: Dictionary) -> Control:
	var id := int(t["id"])
	var card := PanelContainer.new()
	card.theme_type_variation = "SubCard"
	var col := _col(6)
	card.add_child(col)

	var top := _row(6)
	col.add_child(top)
	var open := Button.new()
	open.text = str(t["name"])
	open.clip_text = true
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open.custom_minimum_size = Vector2(0, 44)
	open.pressed.connect(func(): _open_editor(id))
	top.add_child(open)

	var v := CustomTracks.validate(t["ops"] as Array)
	var info := _label("%d corners \u00b7 %s" % [int(v["corners"]), "ready" if bool(v["ok"]) else str(v["error"])], 12)
	info.add_theme_color_override("font_color", UiTheme.INK_MUTE if bool(v["ok"]) else UiTheme.DANGER)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(info)

	# A swatch of the track's own colours, so the list reads as the roads it holds.
	var swatches := _row(6)
	col.add_child(swatches)
	var colors := CustomTracks.theme_colors(t)
	for c in [colors["ground"], colors["road"]]:
		var dot := ColorRect.new()
		dot.color = c
		dot.custom_minimum_size = Vector2(28, 16)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatches.add_child(dot)

	var actions := _row(6)
	col.add_child(actions)
	actions.add_child(_row_action("pencil", "Rename", func(): _rename_custom(id, t["name"])))
	actions.add_child(_row_action("copy", "Copy", func():
		CustomTracks.duplicate_track(id)
		_refresh_editor_list()
		_refresh_custom_list()))
	actions.add_child(_row_action("trash", "Delete", func(): _confirm_delete_custom(id, str(t["name"]))))
	return card


func _row_action(icon_kind: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.clip_text = true
	b.custom_minimum_size = Vector2(0, 40)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tap(b)
	b.pressed.connect(cb)
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var ic := UiIcon.new()
	ic.kind = icon_kind
	ic.color = UiTheme.INK_DIM
	ic.thickness = 2.0
	ic.custom_minimum_size = Vector2(16, 16)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(ic)
	var l := _label(text, 13)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	return b


func _new_custom_track() -> void:
	var t := CustomTracks.new_track()
	if t.is_empty():
		_confirm("Track limit reached", "You can keep up to %d tracks. Delete one to make room." % CustomTracks.MAX_TRACKS, func(): pass, "OK")
		return
	_refresh_editor_list()
	_refresh_custom_list()
	_open_editor(int(t["id"]))


func _open_editor(id: int) -> void:
	editor.open_for(self, id)
	_show_only("")


func _on_editor_closed() -> void:
	editor.persist()
	editor.visible = false
	_refresh_editor_list()
	_refresh_custom_list()
	_to_menu()
	shell.select("editor")


func _on_editor_play() -> void:
	editor.persist()
	var opts := CustomTracks.opts_for_id(editor.id)
	var v := CustomTracks.validate(editor.ops)
	if not bool(v["ok"]) or opts.is_empty():
		return
	editor.visible = false
	_start_run(editor.id, "speedrun")


func _rename_custom(id: int, current: String) -> void:
	_ask_text("Rename track", current, func(value):
		CustomTracks.rename(id, value)
		_refresh_editor_list()
		_refresh_custom_list())


func _confirm_delete_custom(id: int, name: String) -> void:
	_confirm("Delete track?", "Delete \u201c%s\u201d? This cannot be undone." % name, func():
		CustomTracks.erase(id)
		if menu_seed == id:
			menu_seed = 1
			Storage.set_pref("track", 1)
		_refresh_editor_list()
		_refresh_custom_list())


# --- Custom tracks on the Play tab ------------------------------------------

func _refresh_custom_list() -> void:
	if custom_list == null:
		return
	for c in custom_list.get_children():
		c.queue_free()
	var tracks := CustomTracks.list()
	if tracks.is_empty():
		var empty := _label("No custom tracks yet. Make one in the Editor tab.", 12)
		empty.add_theme_color_override("font_color", UiTheme.INK_MUTE)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		custom_list.add_child(empty)
		return
	for t in tracks:
		var row: Dictionary = t
		var id := int(t["id"])
		var v := CustomTracks.validate(row["ops"] as Array)
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "ToggleButton"
		b.clip_text = true
		b.custom_minimum_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = "%s  \u00b7  %d corners" % [str(row["name"]), int(v["corners"])]
		b.button_pressed = menu_seed == id
		b.disabled = not bool(v["ok"])
		b.pressed.connect(func():
			menu_seed = id
			Storage.set_pref("track", id)
			_refresh_track_list())
		custom_list.add_child(b)



# --- Garage tab -------------------------------------------------------------

func _build_garage_tab() -> void:
	var col := _new_tab("garage")
	var preview := PanelContainer.new()
	preview.theme_type_variation = "SubCard"
	col.add_child(preview)
	var pc := _col(8)
	preview.add_child(pc)
	car_preview = TextureRect.new()
	car_preview.custom_minimum_size = Vector2(0, 96)
	car_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	car_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pc.add_child(car_preview)
	car_name_label = _label("", 18)
	car_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(car_name_label)
	var note := _label("Every car drives the same - pick the one you like.", 12)
	note.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(note)

	col.add_child(_section("Cars"))
	_build_car_list(col)
	_refresh_car_preview()


# --- Account tab ------------------------------------------------------------

func _build_account_tab() -> void:
	var col := _new_tab("account")
	acct_overview = _col(10)
	col.add_child(acct_overview)
	acct_form = _col(10)
	acct_form.visible = false
	col.add_child(acct_form)
	_build_account()


# The account tab, rebuilt from the session each time it is opened: signed out it
# offers create/sign in, signed in it shows who you are and how to leave.
func _refresh_account_page() -> void:
	if acct_overview == null:
		return
	for c in acct_overview.get_children():
		c.queue_free()
	acct_overview.visible = true
	acct_form.visible = false
	var who := Account.current_account()
	var runs := Storage.all_runs()
	var pbs := 0
	for s in Tracks.MENU_TRACKS:
		if Storage.get_best_time(s) != null:
			pbs += 1

	var hero := PanelContainer.new()
	hero.theme_type_variation = "SubCard"
	acct_overview.add_child(hero)
	var hc := _row(14)
	hero.add_child(hc)
	var avatar := Label.new()
	avatar.text = _initials(who) if who != "" else "G"
	avatar.custom_minimum_size = Vector2(48, 48)
	avatar.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	avatar.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	avatar.add_theme_font_override("font", UiTheme.font_weight(700))
	avatar.add_theme_font_size_override("font_size", 18)
	avatar.add_theme_color_override("font_color", UiTheme.ACCENT_TEXT)
	var av := StyleBoxFlat.new()
	av.bg_color = UiTheme.ACCENT
	av.set_corner_radius_all(24)
	avatar.add_theme_stylebox_override("normal", av)
	hc.add_child(avatar)
	var names := _col(2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hc.add_child(names)
	names.add_child(_label(who if who != "" else "Guest", 20))
	var sub := _label("Signed in" if who != "" else "Your times stay on this device", 12)
	sub.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	names.add_child(sub)
	if who != "":
		hc.add_child(_ghost_button("Sign out", func():
			Account.logout()
			_refresh_account_page()
			_refresh_track_list()))
	else:
		hc.add_child(_primary_button("Sign in", func(): _open_account("login")))

	var stats := _row(10)
	acct_overview.add_child(stats)
	stats.add_child(_stat_card("Personal bests", "%d / %d" % [pbs, Tracks.MENU_TRACKS.size()]))
	stats.add_child(_stat_card("Finished runs", str(runs.size())))

	acct_overview.add_child(_section("Account"))
	if who == "":
		acct_overview.add_child(_button("Create an account", func(): _open_account("register")))
	acct_overview.add_child(_button("Open history", _show_history))


func _initials(name: String) -> String:
	var parts := name.strip_edges().split(" ", false)
	if parts.is_empty():
		return "?"
	if parts.size() == 1:
		return parts[0].substr(0, 1).to_upper()
	return (parts[0].substr(0, 1) + parts[parts.size() - 1].substr(0, 1)).to_upper()


func _stat_card(title: String, value: String) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "SubCard"
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var c := _col(2)
	p.add_child(c)
	c.add_child(_label(value, 22))
	var t := _label(title.to_upper(), 10)
	t.add_theme_font_override("font", UiTheme.font_weight(600))
	t.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	c.add_child(t)
	return p


# --- Settings ---------------------------------------------------------------

func _build_settings_page() -> void:
	settings_col = _new_overlay("settings", "Settings", 0.94)
	_settings_controls(settings_col)
	settings_col.add_child(_primary_button("Done", _to_menu))
	# The build version, so a bug report can name the build.
	var ver := _label("Sling Drift  v%s" % VERSION, 12)
	ver.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_col.add_child(ver)


# The Settings "Controls" block. The key bindings are always built, touchscreen
# or not: a tablet with a keyboard attached still reports a touchscreen, and
# gating the rows on `is_touchscreen_available` left Settings showing the
# "Controls" heading with nothing under it to change. The tap hint sits alongside
# the bindings when a touchscreen is present, not instead of them.
func _settings_controls(c: VBoxContainer) -> void:
	c.add_child(_section("Audio"))
	settings_master = _slider_row(c, "Master", audio_master, func(v: float):
		audio_master = v
		audio.set_volumes(audio_master, audio_music, audio_sfx)
		Storage.set_pref("audioMaster", v))
	settings_music = _slider_row(c, "Music", audio_music, func(v: float):
		audio_music = v
		audio.set_volumes(audio_master, audio_music, audio_sfx)
		Storage.set_pref("audioMusic", v))
	settings_sfx = _slider_row(c, "Effects", audio_sfx, func(v: float):
		audio_sfx = v
		audio.set_volumes(audio_master, audio_music, audio_sfx)
		Storage.set_pref("audioSfx", v))
	c.add_child(_section("Feedback"))
	settings_haptics = _toggle_row(c, "Haptics", "Vibrate on grabs, crashes and personal bests. Phones only.", haptics_on,
		func(on: bool):
			haptics_on = on
			Haptics.enabled = on
			Storage.set_pref("haptics", on))
	settings_motion = _toggle_row(c, "Reduce motion", "Turn off the screen shake on a crash or a slingshot.", reduced_motion,
		func(on: bool):
			reduced_motion = on
			game.reduced_motion = on
			Storage.set_pref("reducedMotion", on))
	c.add_child(_section("Controls"))
	if DisplayServer.is_touchscreen_available():
		var t := _label("Tap and hold anywhere to swing. A keyboard works too - rebind its keys below.", 14)
		t.add_theme_color_override("font_color", UiTheme.INK_DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c.add_child(t)
	_key_row(c, "Play", "play", "Hold this key to swing.", input_key)
	_key_row(c, "Reset", "reset", "Press this key to restart the current run.", reset_key)
	_key_row(c, "Pause", "pause", "Press this key to pause and resume.", pause_key)
	c.add_child(_section("Help"))
	c.add_child(_button("How to play", _show_tutorial))


# A labelled 0..1 slider. The percentage is its own label so the control reads at
# a glance and a phone finger has a target bigger than the track.
func _slider_row(parent: VBoxContainer, title: String, value: float, cb: Callable) -> HSlider:
	var row := _row(10)
	parent.add_child(row)
	var lbl := _label(title, 16)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var pct := _label("%d%%" % int(round(value * 100.0)), 14)
	pct.add_theme_color_override("font_color", UiTheme.INK_DIM)
	row.add_child(pct)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(0, 26)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	s.value_changed.connect(func(v: float):
		pct.text = "%d%%" % int(round(v * 100.0))
		cb.call(v))
	return s


# A label + On/Off toggle + one-line hint. The toggle is a ToggleButton so the
# accent pressed state is the same language as the track and ghost pickers.
func _toggle_row(parent: VBoxContainer, title: String, hint: String, on: bool, cb: Callable) -> Button:
	var row := _row(10)
	parent.add_child(row)
	var lbl := _label(title, 16)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var b := Button.new()
	b.toggle_mode = true
	b.theme_type_variation = "ToggleButton"
	b.button_pressed = on
	b.text = "On" if on else "Off"
	b.custom_minimum_size = Vector2(76, 0)
	b.pressed.connect(func():
		b.text = "On" if b.button_pressed else "Off"
		cb.call(b.button_pressed))
	row.add_child(b)
	var h := _label(hint, 12)
	h.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(h)
	return b


func _open_settings() -> void:
	_show_only("settings")


# One rebindable key: a label, the current key as a button, and a one-line hint.
# Clicking the button arms capture; the next key press becomes the binding.
func _key_row(parent: Node, label: String, name: String, hint: String, code: int) -> void:
	var row := _row(10)
	parent.add_child(row)
	var ic := UiIcon.new()
	ic.kind = "key"
	ic.color = UiTheme.INK_DIM
	ic.custom_minimum_size = Vector2(26, 26)
	row.add_child(ic)
	var lbl := _label(label, 16)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var b := _button(_key_name(code), func(): _begin_capture(name))
	b.custom_minimum_size = Vector2(120, 0)
	row.add_child(b)
	key_buttons[name] = b
	var h := _label(hint, 12)
	h.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(h)


func _begin_capture(name: String) -> void:
	key_capturing = name
	key_buttons[name].text = "Press a key..."


func _key_name(code: int) -> String:
	match code:
		KEY_ESCAPE: return "Esc"
		KEY_SPACE: return "Space"
		KEY_ENTER: return "Enter"
		KEY_SHIFT: return "Shift"
		KEY_CTRL: return "Ctrl"
		KEY_UP: return "Up"
		KEY_DOWN: return "Down"
		KEY_LEFT: return "Left"
		KEY_RIGHT: return "Right"
	return OS.get_keycode_string(code) if OS.get_keycode_string(code) != "" else "Key %d" % code


# The three rebindable keys, by name. One place so `_bind_key` and the collision
# check cannot disagree about which key is which.
func _binding(name: String) -> int:
	match name:
		"play": return input_key
		"reset": return reset_key
		"pause": return pause_key
	return 0


func _set_binding(name: String, code: int) -> void:
	match name:
		"play":
			input_key = code
			Storage.set_pref("inputKey", code)
		"reset":
			reset_key = code
			Storage.set_pref("resetKey", code)
		"pause":
			pause_key = code
			Storage.set_pref("pauseKey", code)


# Bind the captured key. No two bindings may collide, so a key already in use is
# refused rather than silently shadowing the other action. Esc always cancels a
# capture, so it is never offered as a binding itself.
func _bind_key(code: int) -> void:
	var which := key_capturing
	key_capturing = ""
	if code == KEY_ESCAPE:
		key_buttons[which].text = _key_name(_binding(which))
		return
	for name in key_buttons:
		if name != which and _binding(name) == code:
			key_buttons[which].text = "Already used"
			return
	_set_binding(which, code)
	key_buttons[which].text = _key_name(code)


# --- The ghost picker -------------------------------------------------------

func _refresh_ghost_overlay() -> void:
	for key in ghost_buttons:
		ghost_buttons[key].button_pressed = (key == ghost_mode)


func _segment(parent: Node, icon_kind: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.theme_type_variation = "ToggleButton"
	b.clip_text = true
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tap(b)
	b.pressed.connect(cb)
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var ic := UiIcon.new()
	ic.kind = icon_kind
	ic.color = UiTheme.INK
	ic.thickness = 2.0
	ic.custom_minimum_size = Vector2(20, 20)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(ic)
	var l := _label(text, 15)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	# The icon and the label are children, so the theme's font_pressed_color
	# does not reach them. Repaint both when the segment is selected, or the
	# chip's tint and its contents disagree.
	b.toggled.connect(func(on: bool):
		ic.color = UiTheme.ACCENT if on else UiTheme.INK
		l.add_theme_color_override("font_color", UiTheme.ACCENT if on else UiTheme.INK))
	parent.add_child(b)
	return b


func _action_button(icon_kind: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.clip_text = true
	b.custom_minimum_size = Vector2(0, 50)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tap(b)
	b.pressed.connect(cb)
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var ic := UiIcon.new()
	ic.kind = icon_kind
	ic.color = UiTheme.INK_DIM
	ic.thickness = 2.0
	ic.custom_minimum_size = Vector2(20, 20)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(ic)
	var l := _label(text, 15)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	return b


func _section(text: String) -> Label:
	var l := _label(text.to_upper(), 11)
	l.add_theme_font_override("font", UiTheme.font_weight(600))
	l.add_theme_color_override("font_color", UiTheme.INK_MUTE)
	return l


func _build_car_list(parent: Node) -> void:
	car_buttons.clear()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	parent.add_child(grid)
	for i in range(Renderer2D.CAR_MODELS.size()):
		var idx := i
		var model: Dictionary = Renderer2D.CAR_MODELS[i]
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "ToggleButton"
		b.custom_minimum_size = Vector2(0, 120)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = str(model["name"])
		var box := _col(2)
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(box)
		var tex := TextureRect.new()
		tex.texture = load(str(model["tex"]))
		tex.custom_minimum_size = Vector2(0, 76)
		tex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(tex)
		var name := _label(str(model["name"]), 12)
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name.clip_text = true
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(name)
		b.pressed.connect(func():
			car_skin = idx
			Storage.set_pref("carSkin", idx)
			game.car_skin = idx
			game.renderer.car_index = idx
			game.renderer.queue_redraw()
			_refresh_car_list()
			_refresh_car_preview())
		grid.add_child(b)
		car_buttons.append(b)


func _refresh_car_list() -> void:
	for i in range(car_buttons.size()):
		car_buttons[i].button_pressed = (i == car_skin)


func _refresh_car_preview() -> void:
	if car_preview == null:
		return
	var model: Dictionary = Renderer2D.CAR_MODELS[car_skin]
	car_preview.texture = load(str(model["tex"]))
	car_name_label.text = str(model["name"])


# A two-column grid of track cards. Each card carries a real mini-map, the track
# number and the player's best, so the chooser reads as a set of roads rather than
# a wall of numbers. Two columns leave enough width for a "10.142s" best on a phone;
# the grid scrolls, so thirteen tracks do not have to fit on one screen.
func _build_track_list(parent: Node) -> void:
	track_buttons.clear()
	track_pb_labels.clear()
	track_medals.clear()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	parent.add_child(grid)
	for s in Tracks.MENU_TRACKS:
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "TrackCard"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 104)
		b.set_meta("track", s)
		b.pressed.connect(func():
			menu_seed = s
			Storage.set_pref("track", s)
			_refresh_track_list())
		var box := _col(2)
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(box)
		var map := TrackMap.new()
		map.custom_minimum_size = Vector2(0, 62)
		map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map.size_flags_vertical = Control.SIZE_EXPAND_FILL
		map.set_track(Track.new(s, Tracks.track_opts(s)))
		box.add_child(map)
		var foot := _row(6)
		foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(foot)
		var num := _label(str(s), 14)
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot.add_child(num)
		var pb := _label("--", 11)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pb.clip_text = true
		pb.add_theme_color_override("font_color", UiTheme.INK_DIM)
		pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot.add_child(pb)
		var medal := MedalIcon.new()
		medal.custom_minimum_size = Vector2(10, 10)
		medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot.add_child(medal)
		grid.add_child(b)
		track_buttons.append(b)
		track_pb_labels[s] = pb
		track_medals[s] = medal


# The per-track best on each card, so the grid answers "which have I run?" without
# opening every track. Only the built-in cards are in the grid; custom tracks have
# their own list. The selected card keeps ink labels on a charcoal card with an accent
# border, so contrast never depends on the selection.
func _refresh_track_bests() -> void:
	for b in track_buttons:
		var s := int(b.get_meta("track"))
		var pb: Label = track_pb_labels.get(s)
		if pb == null:
			continue
		var best: Variant = Storage.get_best_time(s)
		pb.text = "--" if best == null else _fmt_time(float(best))
		var medal: MedalIcon = track_medals.get(s)
		if medal != null:
			medal.medal = "" if best == null else Medals.medal_for(s, float(best))
		_paint_chip(b, pb)
	if medals_label != null:
		medals_label.text = "Medals  " + Medals.summary_text()


func _paint_chip(b: Button, pb: Label) -> void:
	# The selected card is a charcoal card with an accent border, so the labels stay
	# ink/dim on the card. Do not paint them with the accent: the accent is the border.
	var num: Label = pb.get_parent().get_child(0)
	num.add_theme_color_override("font_color", UiTheme.INK)
	pb.add_theme_color_override("font_color", UiTheme.INK_DIM)


func _show_tracks() -> void:
	shell.select("play")


func _refresh_track_list() -> void:
	_refresh_track_visibility()
	_refresh_daily()
	for b in track_buttons:
		b.button_pressed = (int(b.get_meta("track")) == menu_seed)
	_refresh_track_bests()
	if play_track_label == null:
		return
	if CustomTracks.has(menu_seed):
		play_track_label.text = CustomTracks.display_name(menu_seed)
	else:
		play_track_label.text = "Track %d" % menu_seed
	if menu_mode == "speedrun":
		var best: Variant = Storage.get_best_time(menu_seed)
		play_best_label.text = "best --" if best == null else "best %s" % _fmt_time(float(best))
		if play_cta_label != null:
			play_cta_label.text = "%s  ·  %s" % [play_track_label.text, play_best_label.text]
	else:
		# Endless is one shared road, so the record is this player's best distance on it.
		var best_d := float(Storage.get_record(Game.ENDLESS_SEED)["dist"])
		play_best_label.text = "best --" if best_d <= 0.0 else "best %s" % _fmt_dist(best_d)
		if play_cta_label != null:
			play_cta_label.text = "Endless  ·  %s" % play_best_label.text
	_refresh_custom_list()


func _refresh_daily() -> void:
	if daily_title == null:
		return
	daily_challenge = Daily.today()
	var seed := int(daily_challenge["seed"])
	daily_title.text = Daily.summary(daily_challenge)
	var best: Variant = Storage.get_best_time(seed)
	var tries := Storage.get_attempts(seed)
	var best_text := "best --" if best == null else "best %s" % _fmt_time(float(best))
	var tries_text := "no tries yet" if tries == 0 else ("1 try" if tries == 1 else "%d tries" % tries)
	daily_sub.text = "%s \u00b7 %s \u00b7 %s" % [str(daily_challenge["date"]), best_text, tries_text]
	daily_button.text = "Play daily" if best == null else "Beat your daily"


func _play_daily() -> void:
	# Recompute rather than trust the card: the app can sit on this tab across
	# UTC midnight, and the date is what picks the challenge.
	_refresh_daily()
	_set_mode("speedrun")
	_start_run(int(daily_challenge["seed"]))


# Endless has no track to pick, so the chooser is hidden rather than shown and
# ignored. Speedrun is where a track means anything - and the same goes for the
# custom-track picker underneath it.
func _refresh_track_visibility() -> void:
	if track_section != null:
		track_section.visible = (menu_mode != "endless")
	if custom_section != null:
		custom_section.visible = (menu_mode != "endless")
	if daily_section != null:
		daily_section.visible = (menu_mode != "endless")


func _refresh_mode_list() -> void:
	for key in mode_buttons:
		mode_buttons[key].button_pressed = (key == menu_mode)
	_refresh_ghost_overlay()
	_refresh_car_list()


func _set_mode(m: String) -> void:
	menu_mode = m
	Storage.set_pref("mode", m)
	# A custom track is a finite, timed road, so it is a speedrun course. Selecting
	# endless would leave the custom picker hidden with a dead selection behind it.
	if m == "endless" and CustomTracks.has(menu_seed):
		menu_seed = Tracks.MENU_TRACKS[0]
		Storage.set_pref("track", menu_seed)
	_refresh_mode_list()
	_refresh_track_list()


func _set_ghost(g: String) -> void:
	ghost_mode = g
	Storage.set_pref("ghostMode", g)
	_refresh_ghost_overlay()





# =============================================================================
# Leaderboard
# =============================================================================

func _build_board() -> void:
	var col := _new_overlay("board", "Leaderboard")
	lb_title = _label("Track 1", 20)
	col.add_child(lb_title)
	lb_note = _label("", 14)
	col.add_child(lb_note)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	lb_rows = _col(2)
	lb_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lb_rows)

	var pager := _row(8)
	col.add_child(pager)
	lb_prev = _button("Prev", func():
		board_page_no -= 1
		_render_board())
	pager.add_child(lb_prev)
	lb_page_label = _label("1 / 1", 16)
	lb_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pager.add_child(lb_page_label)
	lb_next = _button("Next", func():
		board_page_no += 1
		_render_board())
	pager.add_child(lb_next)

	col.add_child(_button("Back", func(): _to_menu()))


func _render_board() -> void:
	if board_mode == "endless":
		_render_endless_board()
		return
	var seed := board_seed
	var best: Variant = Storage.get_best_time(seed)
	var me: Variant = null
	if best != null:
		me = {"name": _player_name(), "time": float(best)}
	# The server's real runs, when they are for this track. A local best is only
	# handed in when the server has not already listed the player, so they are not
	# drawn twice.
	var reals := _reals_for(seed)
	var listed := false
	for r in reals:
		if bool(r["you"]):
			listed = true
			break
	var page := Leaderboard.board_page(board_page_no, null if listed else me, Leaderboard.PER_PAGE, reals)
	board_page_no = int(page["page"])

	lb_title.text = "Track %d" % seed
	if int(page["total"]) == 0:
		lb_note.text = "No runs yet \u00b7 be the first"
	elif int(page["player_rank"]) > 0:
		lb_note.text = "You are #%d of %d" % [int(page["player_rank"]), int(page["total"])]
	else:
		lb_note.text = "%d racers \u00b7 set a time to join" % int(page["total"])

	for c in lb_rows.get_children():
		c.queue_free()
	for r in page["rows"]:
		var text := "%d   %s   %s" % [int(r["rank"]), str(r["name"]), _fmt_time(float(r["time"]))]
		var steps: Variant = r.get("steps")
		if steps != null and str(steps) != "":
			# Every real run carries its own steps, so every row can be watched.
			var row: Dictionary = r
			var action := "Replay" if bool(row["you"]) else "Watch"
			var b := _button(text + "   " + action, func():
				_watch_steps(seed, str(row["steps"]), str(row["name"]), float(row["time"])))
			lb_rows.add_child(b)
		else:
			lb_rows.add_child(_label(text, 14))

	lb_page_label.text = "%d / %d" % [int(page["page"]), int(page["pages"])]
	lb_prev.disabled = int(page["page"]) <= 1
	lb_next.disabled = int(page["page"]) >= int(page["pages"])


# The endless board is player + distance, furthest first. It is short - one row
# per player - so it is shown whole, with no paging. The server ranks it; the
# client only draws it.
func _render_endless_board() -> void:
	var reals := _reals_for(board_seed, "endless")
	var mine := float(Storage.get_record(Game.ENDLESS_SEED)["dist"])
	lb_title.text = "Endless"
	if reals.is_empty() and mine <= 0.0:
		lb_note.text = "No runs yet \u00b7 be the first"
	else:
		lb_note.text = "%d racers \u00b7 furthest wins" % reals.size()

	for c in lb_rows.get_children():
		c.queue_free()
	var shown_you := false
	for r in reals:
		var row: Dictionary = r
		if bool(row.get("you", false)):
			shown_you = true
		lb_rows.add_child(_label("%d   %s   %s" % [int(row.get("rank", 0)), str(row.get("name", "")), _fmt_dist(float(row.get("dist", 0.0)))], 14))
	# A local best the server has not listed yet, so the player still sees their own
	# distance while the upload lands.
	if not shown_you and mine > 0.0:
		lb_rows.add_child(_label("\u00b7   %s   %s (not uploaded)" % [_player_name(), _fmt_dist(mine)], 14))
	lb_page_label.text = "1 / 1"
	lb_prev.disabled = true
	lb_next.disabled = true


func _show_leaderboard(seed: int) -> void:
	# The board follows the menu mode: endless ranks distances, speedrun ranks times.
	# Endless is one shared road, so its board is keyed by the shared seed, not by
	# whatever track the menu happens to be showing.
	board_mode = menu_mode
	board_seed = Game.ENDLESS_SEED if board_mode == "endless" else seed
	board_page_no = 1
	if board_mode == "speedrun":
		# The page the player belongs on comes from their rank in the merged board, so
		# the real runs have to be counted. Before they load this is a first guess and
		# the board corrects it once they are in.
		var best: Variant = Storage.get_best_time(seed)
		var reals := _reals_for(seed)
		board_page_no = 1 if best == null else Leaderboard.page_for_rank(Leaderboard.player_rank(float(best), reals))
	_render_board()
	_show_only("board")
	# Then fetch the real runs and re-render with them merged in. The local board is
	# drawn first so it is never blank while that loads.
	_load_reals(board_seed, board_mode)


# =============================================================================
# History
# =============================================================================

func _build_history() -> void:
	var col := _new_overlay("history", "History")
	hist_sub = _label("", 14)
	col.add_child(hist_sub)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 320)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	hist_rows = _col(2)
	hist_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(hist_rows)
	col.add_child(_button("Back", func(): _to_menu()))


func _show_history() -> void:
	var runs := Storage.all_runs()
	var who := Account.current_account()
	if runs.size() > 0:
		hist_sub.text = "%s \u00b7 %d finished runs" % [who if who != "" else "Guest", runs.size()]
	else:
		hist_sub.text = "No finished runs yet."
	for c in hist_rows.get_children():
		c.queue_free()
	for i in range(mini(runs.size(), 60)):
		var r: Dictionary = runs[i]
		var seed := int(r["seed"])
		var best: Variant = Storage.get_best_time(seed)
		var pb := best != null and absf(float(r["time"]) - float(best)) < 1e-9
		var label := _seed_name(seed)
		hist_rows.add_child(_label("%s   %s   %s   %s" % [
			label, "Personal best" if pb else "Finished",
			_fmt_time(float(r["time"])), _ago(float(r["at"]))], 14))
	_show_only("history")


# =============================================================================
# Accounts
# =============================================================================

func _build_account() -> void:
	var card := PanelContainer.new()
	card.theme_type_variation = "SubCard"
	acct_form.add_child(card)
	var col := _col(8)
	card.add_child(col)
	acct_title = _style_title(_label("Sign in", 22))
	col.add_child(acct_title)
	acct_user = LineEdit.new()
	acct_user.placeholder_text = "Username"
	col.add_child(acct_user)
	acct_email = LineEdit.new()
	acct_email.placeholder_text = "Email"
	col.add_child(acct_email)
	acct_pass = LineEdit.new()
	acct_pass.placeholder_text = "Password"
	acct_pass.secret = true
	col.add_child(acct_pass)
	acct_error = _label("", 14)
	acct_error.add_theme_color_override("font_color", UiTheme.DANGER)
	acct_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(acct_error)
	acct_submit = _button("Sign in", func():
		if acct_mode == "name":
			_submit_name()
		else:
			_submit_account())
	col.add_child(acct_submit)
	acct_toggle = _button("Create an account", func():
		_open_account("login" if acct_mode == "register" else "register"))
	col.add_child(acct_toggle)
	col.add_child(_button("Back", _refresh_account_page))


func _open_account(mode: String) -> void:
	acct_mode = "register" if mode == "register" else "login"
	acct_title.text = "Create an account" if acct_mode == "register" else "Sign in"
	acct_submit.text = "Create account" if acct_mode == "register" else "Sign in"
	acct_toggle.text = "I already have an account" if acct_mode == "register" else "Create an account"
	acct_toggle.visible = true
	acct_error.text = ""
	acct_pass.text = ""
	# The username field is only for registering; signing in uses the email.
	acct_user.visible = acct_mode == "register"
	acct_email.visible = true
	var known := Account.list_accounts()
	acct_user.placeholder_text = "e.g. %s" % known[0] if known.size() > 0 else "Username"
	# select() refreshes the tab, which resets to the overview; show the form after it.
	shell.select("account")
	acct_overview.visible = false
	acct_form.visible = true


func _submit_account() -> void:
	acct_submit.disabled = true
	acct_error.text = ""
	var res: Dictionary
	if acct_mode == "register":
		res = await Account.register(acct_user.text, acct_email.text, acct_pass.text)
	else:
		res = await Account.login(acct_email.text, acct_pass.text)
	acct_submit.disabled = false
	if not bool(res.get("ok", false)):
		acct_error.text = str(res.get("error", "Could not sign in."))
		return
	# Confirmation is on: there is no session yet, so say so rather than pretending.
	if bool(res.get("pending", false)):
		acct_error.text = "Check your email to confirm, then sign in."
		return
	# Signed in, but the account has no public name yet. Ask for one.
	if bool(res.get("needs_name", false)):
		acct_error.text = "Pick a username to finish."
		acct_mode = "name"
		acct_title.text = "Choose a username"
		acct_submit.text = "Save name"
		acct_toggle.visible = false
		return
	await _after_sign_in()
	_to_menu()
	shell.select("account")


# Pick the public name for an account that signed in without one.
func _submit_name() -> void:
	acct_submit.disabled = true
	acct_error.text = ""
	var made: Dictionary = await Account.ensure_profile(acct_user.text)
	acct_submit.disabled = false
	if not bool(made.get("ok", false)):
		acct_error.text = str(made.get("error", "Could not save that name."))
		return
	acct_toggle.visible = true
	await _after_sign_in()
	_to_menu()


# Everything that has to happen once a player is signed in: the bar and the track
# list change, their times come back from the server, and the guest queue can go.
func _after_sign_in() -> void:
	_refresh_account_page()
	# Pull the account's runs down before rebuilding the chips: `_sync_my_runs` writes
	# the server bests into the local store, so refreshing first would draw the chips
	# with the previous account's (or guest) times and they would not update again
	# until something else triggered a redraw.
	await _sync_my_runs()
	await _flush_queue()


# Heal the account at boot, then pull its runs down.
#
# A session can come back without its username (a token refresh drops it, or the
# install predates the id -> name map). Records are keyed by that name, so without
# it the player would be shown the guest bucket and their best times would look
# gone, and a run set on another device would have no replay to watch. Resolve the
# name in the background and hydrate, exactly as the JS build does at boot. Boot
# never waits on the network and never throws.
func _boot_account() -> void:
	if not Account.signed_in():
		return
	var name := await Account.resolve_account()
	if name == "" and not Account.signed_in():
		return
	_refresh_account_page()
	await _sync_my_runs()
	await _flush_queue()


# Pull the signed-in player's best times back from the server.
#
# The account is the source of truth, not the device: on a fresh install the local
# records are empty even though the account holds times. Merging is a lower-only
# write, so a better local time is never lost to a worse server one.
func _sync_my_runs() -> void:
	var user := Account.current_user_id()
	if user == "" or Account.current_account() == "":
		return
	var runs: Variant = await Api.fetch_my_runs()
	if Account.current_user_id() != user:
		return
	if runs != null:
		_merge_my_runs(runs)
	# Endless distances come down too: the account is the source of truth, so a fresh
	# device pulls its endless bests back rather than showing nothing.
	var endless: Variant = await Api.fetch_my_endless()
	if Account.current_user_id() != user:
		return
	if endless != null:
		_merge_my_endless(endless)
	_refresh_track_list()


# Fold the server's own runs into the local store. Split out from the fetch so the
# merge can be tested without a network.
func _merge_my_runs(runs: Array) -> void:
	for r in runs:
		var row: Dictionary = r
		var seed := int(row["track"])
		var time := float(row["time"])
		var prev: Variant = Storage.get_best_time(seed)
		if prev == null or time < float(prev):
			Storage.save_best_time(seed, time)
		var steps: Variant = row.get("steps")
		if steps == null or str(steps) == "":
			continue
		var replay: Variant = Storage.get_replay(seed)
		if replay == null or time < float(replay.get("time", INF)):
			Storage.save_replay(seed, Replay.make_replay(seed, Replay.decode_steps(str(steps)), time))


func _merge_my_endless(rows: Array) -> void:
	for e in rows:
		var erow: Dictionary = e
		var eseed := int(erow["seed"])
		var emetres := float(erow["metres"])
		var eprev: Dictionary = Storage.get_record(eseed)
		if emetres > float(eprev.get("dist", 0.0)):
			Storage.save_record(eseed, emetres, int(eprev.get("corners", 0)))


# Send anything the queue is holding. A guest's runs wait here until they sign in.
func _flush_queue() -> void:
	if Api.queue_length() == 0:
		return
	var sent: Variant = await Api.flush()
	if sent == null:
		return
	var d: Dictionary = sent
	var mode := str(d.get("mode", "speedrun"))
	if mode == "speedrun":
		await _load_reals(int(d.get("track", board_seed)), "speedrun")
	_refresh_track_list()


# The real runs for a track, as the server last returned them, mapped to the shape
# the board merge wants. Empty when the server has not answered for this track.
func _reals_for(seed: int, mode: String = "speedrun") -> Array:
	var key := Vector2i(seed, int(mode == "endless"))
	var entry: Dictionary = _board_cache.get(key, {})
	return entry["rows"] if entry.get("account") == Account.current_user_id() else []


# Fetch a track's real runs and re-render whatever is showing them. Retrying a
# race while its board is already loading shares the pending request.
func _load_reals(seed: int, mode: String = "speedrun") -> void:
	var user := Account.current_user_id()
	var key := Vector2i(seed, int(mode == "endless"))
	var request_key := "%s/%s/%d" % [user, mode, seed]
	if _boards_loading.has(request_key):
		return
	_boards_loading[request_key] = true
	var rows: Variant = await Api.fetch_board(seed, mode)
	_boards_loading.erase(request_key)
	if rows == null or Account.current_user_id() != user:
		return
	var out := []
	for row in rows:
		if not row is Dictionary:
			continue
		out.append({
			"name": str(row.get("name", "")),
			"time": float(row.get("time", 0.0)),
			"dist": float(row.get("dist", 0.0)),
			"rank": int(row.get("rank", 0)),
			"steps": row.get("steps"),
			"you": bool(row.get("you", false)),
		})
	_board_cache[key] = {"account": user, "rows": out}
	# A live run's PB/WR marks depend on this data, so refresh them as soon as the
	# board arrives rather than waiting for the next run.
	if game != null and game.seed_num == seed and game.mode == mode and game.state == "running":
		_refresh_run_marks()
		_update_hud_marks()
	# The player may have moved on while that was in flight, in which case there is
	# nothing on screen to re-render.
	if overlay == "board" and board_seed == seed and board_mode == mode:
		_render_board()
	if mode == "speedrun":
		_refresh_finish_rank(seed)


# =============================================================================
# Run-end overlays
# =============================================================================

func _build_dead() -> void:
	var col := _new_overlay("dead", "", 0.52)
	dead_tag = _style_title(_label("Crashed", 26))
	col.add_child(dead_tag)
	dead_dist = _label("", 30)
	col.add_child(dead_dist)
	dead_sub = _label("", 16)
	col.add_child(dead_sub)
	col.add_child(_primary_button("Try again", _retry_run))
	col.add_child(_button("Leaderboard", func(): _show_leaderboard(game.seed_num)))
	col.add_child(_button("Main menu", _to_menu))


func _build_finish() -> void:
	var col := _new_overlay("finish", "", 0.68)
	finish_tag = _style_title(_label("Finished", 26))
	col.add_child(finish_tag)
	finish_time = _label("", 30)
	col.add_child(finish_time)
	finish_medal = _label("", 14)
	col.add_child(finish_medal)
	finish_sub = _label("", 16)
	col.add_child(finish_sub)
	var marks := _row(12)
	col.add_child(marks)
	finish_pb_delta = _hud_mark("")
	marks.add_child(finish_pb_delta)
	finish_wr_delta = _hud_mark("")
	marks.add_child(finish_wr_delta)
	finish_rank = _label("", 16)
	col.add_child(finish_rank)
	var row := _row(8)
	col.add_child(row)
	btn_watch = _button("Watch my replay", func(): _watch_own_replay(game.seed_num))
	row.add_child(btn_watch)
	btn_finish_wr = _button("Watch record", func():
		var wr = Leaderboard.world_record(_reals_for(game.seed_num))
		if wr != null:
			_watch_wr(game.seed_num, wr))
	row.add_child(btn_finish_wr)
	btn_finish_lb = _button("Leaderboard", func(): _show_leaderboard(game.seed_num))
	col.add_child(btn_finish_lb)
	col.add_child(_primary_button("Run it again", _retry_run))
	col.add_child(_button("Main menu", _to_menu))


func _build_replay_done() -> void:
	var col := _new_overlay("replay_done", "", 0.42)
	replay_tag = _style_title(_label("Replay", 26))
	col.add_child(replay_tag)
	replay_sub = _label("", 16)
	col.add_child(replay_sub)
	col.add_child(_button("Watch again", func():
		if watching == null:
			return
		var seed := int(watching["seed"])
		if watching["kind"] == "self":
			_watch_own_replay(seed)
		else:
			_watch_steps(seed, str(watching["steps"]), str(watching["name"]), float(watching["time"]))))
	col.add_child(_button("Leaderboard", func(): _show_leaderboard(game.seed_num)))
	col.add_child(_button("Main menu", _to_menu))


# The first-run lesson. It is deliberately short: one idea per card row, and the
# primary button drops straight into a run so the player learns by doing.
func _build_tutorial() -> void:
	var col := _new_overlay("tutorial", "How to play", 0.74)
	var lead := _label("One button. Hold it to grab the next pole and swing round it; let go to fly to the next one. Leave the road and the run ends.", 15)
	lead.add_theme_color_override("font_color", UiTheme.INK_DIM)
	lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(lead)
	_tutorial_step(col, "1", "Hold", "The car latches onto the pole at the distance it already had, then reels in toward the road. Holding is not free - reeling takes time.")
	_tutorial_step(col, "2", "Release", "Let go as the arc ends. The car leaves on the tangent, so a release one frame late leaves the road a sliver off-line.")
	_tutorial_step(col, "3", "Fly straight", "A small nudge steers the car home, but a clean line is still the fastest. A wide grab is never faster than a tight one.")
	_tutorial_step(col, "4", "Find the rhythm", "Speedrun is a timed track; Endless is one road that gets faster and tighter. The HUD shows your PB and WR gap as you drive.")
	col.add_child(_primary_button("Try it now", _tutorial_start))
	col.add_child(_button("Back to menu", _tutorial_back))


func _tutorial_step(parent: VBoxContainer, number: String, title: String, body: String) -> void:
	var row := _row(12)
	parent.add_child(row)
	var badge := _label(number, 20)
	badge.add_theme_color_override("font_color", UiTheme.ACCENT)
	badge.custom_minimum_size = Vector2(26, 0)
	row.add_child(badge)
	var c := _col(2)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(c)
	c.add_child(_label(title, 17))
	var d := _label(body, 13)
	d.add_theme_color_override("font_color", UiTheme.INK_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.add_child(d)


func _show_tutorial() -> void:
	_show_only("tutorial")


func _tutorial_start() -> void:
	tutorial_done = true
	Storage.set_pref("tutorialDone", true)
	_start_run(menu_seed)


func _tutorial_back() -> void:
	tutorial_done = true
	Storage.set_pref("tutorialDone", true)
	_to_menu()


func _build_pause() -> void:
	var col := _new_overlay("pause", "Paused", 0.45)
	col.add_child(_primary_button("Resume", _resume_run))
	col.add_child(_button("Restart run", _restart_paused))
	col.add_child(_button("Main menu", _to_menu))


# =============================================================================
# Flow
# =============================================================================

func _to_menu() -> void:
	_drift_sources.clear()
	_end_watching()
	if game.renderer != null:
		game.renderer.clear_fx()
	audio.pause_all(false)
	audio.music("music_menu")
	game.set_physics_process(false)
	game.load_track(menu_seed, menu_mode)
	_refresh_mode_list()
	_refresh_account_page()
	_refresh_track_list()
	_show_round_button(false)
	hint_label.visible = false
	_show_only("menu")


func _start_run(seed: int, mode: String = "") -> void:
	_drift_sources.clear()
	_end_watching()
	_hide_overlays()
	if game.renderer != null:
		game.renderer.clear_fx()
	audio.pause_all(false)
	audio.music("music_race")
	game.load_track(seed, menu_mode if mode == "" else mode)
	var daily := Daily.is_daily(seed)
	if daily:
		Storage.add_attempt(seed)
	_apply_ghost(seed)
	_hud_reset()
	# Fetch the board in the background so the WR mark can appear during the run.
	# A custom track and a daily challenge are local-only and have no board.
	if not daily and not CustomTracks.has(game.seed_num):
		_load_reals(game.seed_num, game.mode)
	hint_label.text = "Hold to swing · release to sling" if DisplayServer.is_touchscreen_available() \
		else "Hold %s or click · release to sling" % _key_name(input_key)
	hint_label.visible = not game.track.fillets.is_empty()
	_show_round_button(true)
	game.start()


func _apply_ghost(seed: int) -> void:
	# The only ghost is your own best run: it is a replay you own, so it needs no
	# server and no invented racer.
	if game.mode != "speedrun" or ghost_mode != "self":
		return
	game.set_ghost_self(seed)


func _watch_own_replay(seed: int) -> void:
	var replay: Variant = Storage.get_replay(seed)
	if replay == null:
		return
	var best := float(replay.get("time", 0.0))
	watching = {
		"kind": "self", "seed": seed, "name": null, "time": best,
		"label": "%s's best" % _player_name(), "tag": "Your best run",
		"sub": "%s \u00b7 %s" % [_seed_name(seed), _fmt_time(best)],
	}
	_hide_overlays()
	audio.pause_all(false)
	audio.music("music_race")
	if not game.load_replay(seed):
		_end_watching()
		return
	_hud_reset()
	hint_label.visible = false
	_show_round_button(false)
	_show_watch_badge("Watching your best \u00b7 %s" % _fmt_time(best))
	game.start()


# Watch the world record: a real run replays from the steps that travelled with it.
func _watch_wr(seed: int, wr: Dictionary) -> void:
	var steps: Variant = wr.get("steps")
	if steps != null and str(steps) != "":
		_watch_steps(seed, str(steps), str(wr["name"]), float(wr["time"]))


# Watch a run given as raw button steps.
func _watch_steps(seed: int, steps: String, name: String, time: float) -> void:
	watching = {
		"kind": "steps", "seed": seed, "name": name, "time": time,
		"steps": steps,
                "label": "%s's run" % name, "tag": "Replay",
		"sub": "%s \u00b7 Track %d \u00b7 %s" % [name, seed, _fmt_time(time)],
	}
	_hide_overlays()
	audio.pause_all(false)
	audio.music("music_race")
	game.replay_steps = Replay.decode_steps(steps)
	game.replay_index = 0
	game.load_track(seed, "replay")
	_hud_reset()
	hint_label.visible = false
	_show_round_button(false)
	_show_watch_badge("Watching %s \u00b7 %s" % [name, _fmt_time(time)])
	game.start()


func _end_watching() -> void:
	watching = null
	_hide_watch_badge()


# =============================================================================
# Game callbacks
# =============================================================================

# Discrete physics events. The physics reports what changed; App decides what it
# sounds and feels like.
func _on_sfx(name: String) -> void:
	match name:
		"grab":
			audio.play("grab")
			Haptics.fire("grab")
		"release":
			audio.play("release")
			Haptics.fire("release")
		"slingshot":
			audio.play("slingshot")
			Haptics.fire("slingshot")


func _on_game_change(extra: Dictionary) -> void:
	if bool(extra.get("died", false)) or bool(extra.get("finished", false)):
		_drift_sources.clear()
	if game.is_replay():
		if bool(extra.get("died", false)):
			audio.play("crash")
			audio.music("")
			_end_watching()
			_to_menu()
			return
		if bool(extra.get("finished", false)):
			audio.play("finish")
			audio.music("")
			replay_tag.text = str(watching["tag"]) if watching != null else "Replay"
			replay_sub.text = str(watching["sub"]) if watching != null else "That run, replayed."
			_hide_watch_badge()
			_show_only("replay_done")
		return

	if bool(extra.get("died", false)):
		audio.play("crash")
		audio.music("")
		Haptics.fire("crash")
		if game.mode == "speedrun":
			dead_tag.text = "Crashed"
			dead_dist.text = _fmt_time(game.run_time())
			var best: Variant = game.record_time()
			dead_sub.text = "best --" if best == null else "best %s" % _fmt_time(float(best))
		else:
			var prev: Dictionary = extra["prev"]
			var beat := game.metres() > float(prev["dist"])
			dead_tag.text = "New best" if beat else "Crashed"
			dead_dist.text = _fmt_dist(game.metres())
			var best := maxf(float(prev["dist"]), game.metres())
			dead_sub.text = "best %s \u00b7 %d corners" % [_fmt_dist(best), game.car.grabbed]
			# Endless runs are not replayed server-side: the score is the distance, so
			# the client reports it. Best-effort, exactly like a speedrun upload.
			var seed_done := game.seed_num
			Api.enqueue_endless(seed_done, game.metres(), _player_name())
			_submit_endless(seed_done)
		_show_only("dead")
		hint_label.visible = false
		_show_round_button(false)
		_refresh_daily()

	if bool(extra.get("finished", false)):
		var prev2: Variant = extra["prev"]
		var beat2 := prev2 == null or game.run_time() < float(prev2)
		audio.music("")
		if beat2:
			audio.play("pb")
			Haptics.fire("pb")
		else:
			audio.play("finish")
			Haptics.fire("finish")
		finish_tag.text = "New best time" if beat2 else "Finished"
		finish_time.text = _fmt_time(game.run_time())
		var custom := CustomTracks.has(game.seed_num)
		var daily := Daily.is_daily(game.seed_num)
		var medal := "" if custom or daily else Medals.medal_for(game.seed_num, game.run_time())
		finish_medal.text = Medals.label(medal)
		finish_medal.add_theme_color_override("font_color", Medals.color(medal))
		finish_medal.visible = medal != ""
		var best2 := game.run_time() if prev2 == null else minf(float(prev2), game.run_time())
		finish_sub.text = "best %s" % _fmt_time(best2)
		if prev2 == null:
			finish_pb_delta.text = "First PB"
			finish_pb_delta.add_theme_color_override("font_color", UiTheme.GOOD)
		else:
			_set_delta(finish_pb_delta, "PB", game.run_time(), prev2, true, "s")
		finish_pb_delta.visible = true
		_set_delta(finish_wr_delta, "WR", game.run_time(), run_wr_time, true, "s")
		finish_wr_delta.visible = run_wr_time != null
		if daily:
			var mod := str(Daily.challenge_for_seed(game.seed_num)["modifier"])
			finish_rank.text = "Daily \u00b7 %s" % Daily.modifier_label(mod)
		else:
			var rank := 0 if custom else Leaderboard.player_rank(best2, _reals_for(game.seed_num))
			finish_rank.text = "#%d on Track %d" % [rank, game.seed_num] if rank > 0 else ""
		btn_watch.visible = Storage.get_replay(game.seed_num) != null
		btn_finish_wr.visible = not custom and not daily and Leaderboard.world_record(_reals_for(game.seed_num)) != null
		btn_finish_lb.visible = not custom and not daily
		_show_only("finish")
		hint_label.visible = false
		_show_round_button(false)
		# A custom track and a daily challenge are local-only: the server has
		# never heard of their ids and their shape is not the built-in track, so
		# there is no board to upload to. The run is already saved locally (the
		# time, the history and the replay), which is all they need.
		if not custom and not daily:
			var seed_done := game.seed_num
			Api.enqueue(seed_done, Replay.encode_steps(game.steps), _player_name())
			_submit_queued(seed_done)
		_refresh_daily()


# Send queued endless runs. There is no finish card to refresh - endless ends in a
# crash - so this only flushes the queue and updates the local readouts.
func _submit_endless(seed: int) -> void:
	await Api.flush()
	_refresh_track_list()


# Send queued runs, then refresh the finish card and the board against the merged
# board. The rank shown is the server's, not a local estimate.
func _submit_queued(seed: int) -> void:
	await Api.flush()
	await _load_reals(seed)


func _refresh_finish_rank(seed: int) -> void:
	if overlay != "finish" or game.seed_num != seed:
		return
	var best: Variant = Storage.get_best_time(seed)
	if best == null:
		return
	var reals := _reals_for(seed)
	var listed := false
	for r in reals:
		if bool(r["you"]):
			listed = true
			break
	var me: Variant = null if listed else {"name": _player_name(), "time": float(best)}
	var page := Leaderboard.board_page(1, me, Leaderboard.PER_PAGE, reals)
	var rank := int(page["player_rank"])
	finish_rank.text = "#%d on Track %d" % [rank, seed] if rank > 0 else ""
	btn_finish_wr.visible = Leaderboard.world_record(reals) != null


func _on_tick() -> void:
	if game.is_replay():
		hud_dist.text = _fmt_time(game.run_time())
	elif game.mode == "speedrun":
		hud_dist.text = _fmt_time(game.run_time())
		var progress := ""
		var turns := game.track.fillets.size()
		if turns > 0:
			var cleared := game.car.corner
			if game.car.s >= float(game.track.fillets[cleared]["s1"]):
				cleared += 1
			progress = " · %d/%d turns" % [cleared, turns]
		hud_sub.text = ("best --" if run_pb_time == null else "best %s" % _fmt_time(float(run_pb_time))) + progress + _speed_tag()
	else:
		var metres := game.metres()
		hud_dist.text = _fmt_dist(metres)
		hud_sub.text = "best %s \u00b7 %d corners%s" % [
			_fmt_dist(maxf(float(run_pb_dist) if run_pb_dist != null else 0.0, metres)),
			game.car.grabbed,
			_speed_tag(),
		]
	if game.car.grabbed > 0 or game.car.time > 1.2:
		hint_label.visible = false
	_update_hud_marks()


func _speed_tag() -> String:
	var mult := game.car.speed_scale
	if game.track != null:
		mult *= game.track.speed_scale_at(game.car.s)
	return "" if absf(mult - 1.0) < 0.01 else " \u00b7 x%.2f" % mult


func _hud_reset() -> void:
	_refresh_run_marks()
	if game.is_replay():
		hud_mode.text = "REPLAY"
		hud_dist.text = "0.000s"
		hud_sub.text = "%s \u00b7 %s" % [str(watching["label"]), _seed_name(game.seed_num)] \
			if watching != null else "replay \u00b7 %s" % _seed_name(game.seed_num)
		hud_pb_delta.visible = false
		hud_wr_delta.visible = false
	elif game.mode == "speedrun":
		if Daily.is_daily(game.seed_num):
			var mod := str(Daily.challenge_for_seed(game.seed_num)["modifier"])
			hud_mode.text = "DAILY \u00b7 %s" % Daily.modifier_label(mod).to_upper()
		elif CustomTracks.has(game.seed_num):
			hud_mode.text = "CUSTOM · %s" % CustomTracks.display_name(game.seed_num)
		else:
			hud_mode.text = "SPEEDRUN \u00b7 TRACK %d" % game.seed_num
		hud_dist.text = "0.000s"
		hud_sub.text = "best --" if run_pb_time == null else "best %s" % _fmt_time(float(run_pb_time))
	else:
		hud_mode.text = "ENDLESS"
		hud_dist.text = "0 m"
		hud_sub.text = "best %s" % _fmt_dist(float(run_pb_dist) if run_pb_dist != null else 0.0)
	_update_hud_marks()


# The marks a run is measured against. Read once at the start of a run rather
# than every tick: Storage reads a file, and a HUD must not do I/O at 120 Hz.
func _refresh_run_marks() -> void:
	game.clear_paces()
	run_pb_time = Storage.get_best_time(game.seed_num)
	var dist := float(Storage.get_record(game.seed_num)["dist"])
	run_pb_dist = dist if dist > 0.0 else null
	var reals := _reals_for(game.seed_num, game.mode)
	if game.mode == "speedrun":
		var wr = Leaderboard.world_record(reals)
		run_wr_time = wr["time"] if wr != null else null
		run_wr_dist = null
		# Build the reference curves from the actual replays. A mark without a
		# replay gets no curve, so its HUD chip is hidden rather than falling back
		# to the old final-time countdown.
		var pb_rep: Variant = Storage.get_replay(game.seed_num)
		if pb_rep != null:
			game.set_pace("pb", game.seed_num, str(pb_rep["steps"]))
		if wr != null and wr["steps"] != null:
			game.set_pace("wr", game.seed_num, str(wr["steps"]))
	else:
		run_wr_time = null
		var best := 0.0
		for r in reals:
			best = maxf(best, float(r["dist"]))
		run_wr_dist = best if best > 0.0 else null


func _update_hud_marks() -> void:
	if game.is_replay():
		hud_pb_delta.visible = false
		hud_wr_delta.visible = false
		return
	if game.mode == "speedrun":
		# Compare at the same road position, so the chip starts at 0.000 and
		# answers "was that sling good?" instead of counting down to the record.
		var pb_ref: Variant = game.pace_time_at("pb", game.car.s)
		var wr_ref: Variant = game.pace_time_at("wr", game.car.s)
		if pb_ref != null:
			_set_delta(hud_pb_delta, "PB", game.run_time(), pb_ref, true, "s", true)
		if wr_ref != null:
			_set_delta(hud_wr_delta, "WR", game.run_time(), wr_ref, true, "s", true)
		hud_pb_delta.visible = pb_ref != null
		hud_wr_delta.visible = wr_ref != null
	else:
		# Endless is scored by distance, so compare at the same elapsed time.
		var pb_d: Variant = game.pace_distance_at("pb", game.run_time())
		var wr_d: Variant = game.pace_distance_at("wr", game.run_time())
		if pb_d != null:
			_set_delta(hud_pb_delta, "PB", game.metres(), pb_d, false, "m", true)
		if wr_d != null:
			_set_delta(hud_wr_delta, "WR", game.metres(), wr_d, false, "m", true)
		hud_pb_delta.visible = pb_d != null
		hud_wr_delta.visible = wr_d != null


func _set_delta(l: Label, prefix: String, now: float, ref: Variant, lower_is_better: bool, unit: String, hud: bool = false) -> void:
	if ref == null:
		l.text = "%s --" % prefix
		l.add_theme_color_override("font_color", UiTheme.HUD_MUTE if hud else UiTheme.INK_MUTE)
		return
	var d := now - float(ref)
	var ahead := d < 0.0 if lower_is_better else d > 0.0
	var sign := "+" if d >= 0.0 else "-"
	var mag := absf(d)
	var body := ("%.3fs" % mag) if unit == "s" else ("%d m" % roundi(mag))
	l.text = "%s %s%s" % [prefix, sign, body]
	var good := UiTheme.HUD_GOOD if hud else UiTheme.GOOD
	var bad := UiTheme.HUD_BAD if hud else UiTheme.DANGER
	var neutral := UiTheme.HUD_DIM if hud else UiTheme.INK_DIM
	var col := good if ahead else (bad if absf(d) > 0.0005 else neutral)
	l.add_theme_color_override("font_color", col)


func _on_pause() -> void:
	if game.state == "running":
		_drift_sources.clear()
		game.set_held(false)
		game.state = "paused"
		game.renderer.snap_pose()
		audio.pause_all(true)
		_show_only("pause")
		_show_round_button(false)


func _resume_run() -> void:
	_hide_overlays()
	audio.pause_all(false)
	game.state = "running"
	_show_round_button(not game.is_replay())


func _restart_paused() -> void:
	if not game.is_replay():
		_retry_run()
	elif watching != null and watching["kind"] == "self":
		_watch_own_replay(game.seed_num)
	elif watching != null:
		_watch_steps(game.seed_num, watching["steps"], watching["name"], watching["time"])


# The pause key is a toggle: pause a running run, resume a paused one.
func _toggle_pause() -> void:
	if overlay == "" and game.state == "running":
		_on_pause()
	elif overlay == "pause":
		_resume_run()


func _on_restart_round() -> void:
	if game.is_replay():
		return
	_retry_run()


func _retry_run() -> void:
	_start_run(game.seed_num, game.mode)


# =============================================================================
# Lifecycle: tab-out and the Android back button
# =============================================================================

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if editor != null and editor.visible:
				editor.persist()
			# Losing the tab/window mid-run must never cost a run. A replay can
			# keep playing; it is not the player's score.
			if game != null and game.state == "running" and not game.is_replay():
				_on_pause()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_on_back_request()


# Back is the phone's one universal gesture, so it has to mean "up one level":
# close a dialog, leave the editor, resume a pause, then leave a card. Only on
# the menu itself does it leave the app.
func _on_back_request() -> void:
	if dlg_root != null and dlg_root.visible:
		_close_dialog()
		return
	if editor != null and editor.visible:
		_on_editor_closed()
		return
	if overlay == "pause":
		_resume_run()
		return
	if overlay == "tutorial":
		_tutorial_back()
		return
	if overlay != "":
		_to_menu()
		return
	if game != null and game.state == "running":
		_on_pause()
		return
	if shell != null and shell.visible:
		get_tree().quit()


# =============================================================================
# Input: one button, anywhere that is not a control
# =============================================================================

func _drift_source(event: InputEvent) -> String:
	if event is InputEventScreenTouch:
		return "touch:%d" % event.index
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		return "mouse"
	if event is InputEventKey and (event.keycode == input_key or event.keycode == KEY_UP):
		return "key:%d" % event.keycode
	return ""


# A press must miss the UI to start drifting. Read its release before the UI
# can consume it, even if the pointer ends up over a button.
func _input(event: InputEvent) -> void:
	if _drift_sources.is_empty() or event.is_pressed():
		return
	if _drift_sources.erase(_drift_source(event)):
		game.set_held(not _drift_sources.is_empty())


func _unhandled_input(event: InputEvent) -> void:
	# The track editor and the prompt dialog are modal: while either is up, a tap or a
	# key must not reach the one-button mechanic behind them.
	if (editor != null and editor.visible) or (dlg_root != null and dlg_root.visible):
		return
	# A key press while rebinding becomes the new binding, and is swallowed.
	if key_capturing != "" and event is InputEventKey and event.pressed and not event.echo:
		_bind_key(event.keycode)
		get_viewport().set_input_as_handled()
		return
	# The reset key restarts the run in progress, and the run that just ended:
	# the crash and finish cards are where a desktop player expects R to retry,
	# and the card's own button does the same thing. It still refuses a replay
	# and every other overlay, so it cannot yank away a menu. Keyboard-only: on
	# a phone the round restart button does this.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == reset_key:
		var over := overlay == "dead" or overlay == "finish"
		if not game.is_replay() and ((overlay == "" and game.state == "running") or over):
			_retry_run()
		get_viewport().set_input_as_handled()
		return
	# The pause key toggles the pause card: it pauses a run in progress, and resumes
	# one that is paused. It is inert everywhere else, so it cannot yank away a
	# crash/finish card.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == pause_key:
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if overlay != "" or game.is_replay() or not event.is_pressed() or event.is_echo():
		return
	var source := _drift_source(event)
	if source == "":
		return
	if event is InputEventScreenTouch:
		# The original touch can arrive before the emulated mouse press that
		# activates a HUD button.
		for button in [btn_pause, btn_restart_round]:
			if button.is_visible_in_tree() and button.get_global_rect().has_point(event.position):
				return
	if game.state == "ready":
		_retry_run()
	if game.state == "running":
		_drift_sources[source] = true
		game.set_held(true)
		get_viewport().set_input_as_handled()


# =============================================================================
# Formatting
# =============================================================================

# What a seed is called in a HUD line or a replay badge.
func _seed_name(seed: int) -> String:
	if Daily.is_daily(seed):
		return "Daily %s" % Daily.date_for_seed(seed)
	if CustomTracks.has(seed):
		return CustomTracks.display_name(seed)
	return "Track %d" % seed


func _fmt_time(s: float) -> String:
	return "%.3fs" % s


func _fmt_dist(metres: float) -> String:
	return "%d m" % roundi(metres)


func _ago(at_ms: float) -> String:
	var s := maxf(0.0, (float(Time.get_unix_time_from_system()) * 1000.0 - at_ms) / 1000.0)
	if s < 60.0:
		return "just now"
	if s < 3600.0:
		return "%dm ago" % int(s / 60.0)
	if s < 86400.0:
		return "%dh ago" % int(s / 3600.0)
	return "%dd ago" % int(s / 86400.0)
