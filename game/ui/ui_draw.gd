class_name UiDraw
extends RefCounted
## 界面像素素材的绘制工具（第三批 E/F 组）：九宫格、横向平铺、整数像素对齐。
## 界面按 960×540 逻辑像素布局，scale 为逻辑像素到屏幕像素的倍数（1080p 上 2；T26 面板 75%/125% 时为 1.5/2.5）。
## 非整数倍时，九宫格边宽各自取整到整屏幕像素、目标矩形四边取整，边线不出现半像素糊边；中间区域拉伸补满。


## 逻辑坐标 → 屏幕坐标（取整）。
static func snap(v: Vector2) -> Vector2:
	return v.round()


## 九宫格：src 为素材里的一帧，ltrb 为边宽（左、上、右、下，素材像素，ArtManifest.slice_ltrb 的顺序），
## dest 为屏幕矩形（会取整）。
## center_alpha < 1 时只把中间区域画成半透明（作者定：界面面板半透明，边框、文字、图标保持清晰）。
static func nine(ci: CanvasItem, tex: Texture2D, src: Rect2, ltrb: Vector4i, dest: Rect2, scale: float,
		modulate: Color = Color.WHITE, center_alpha: float = 1.0) -> void:
	if tex == null:
		return
	var d := Rect2(dest.position.round(), dest.size.round())
	var l := float(ltrb.x)
	var t := float(ltrb.y)
	var r := float(ltrb.z)
	var b := float(ltrb.w)
	var dl := roundf(l * scale)
	var dt := roundf(t * scale)
	var dr := roundf(r * scale)
	var db := roundf(b * scale)
	var sx := [src.position.x, src.position.x + l, src.end.x - r, src.end.x]
	var sy := [src.position.y, src.position.y + t, src.end.y - b, src.end.y]
	var dx := [d.position.x, d.position.x + dl, d.end.x - dr, d.end.x]
	var dy := [d.position.y, d.position.y + dt, d.end.y - db, d.end.y]
	for j in 3:
		for i in 3:
			var s := Rect2(sx[i], sy[j], sx[i + 1] - sx[i], sy[j + 1] - sy[j])
			var o := Rect2(dx[i], dy[j], dx[i + 1] - dx[i], dy[j + 1] - dy[j])
			if s.size.x > 0.0 and s.size.y > 0.0 and o.size.x > 0.0 and o.size.y > 0.0:
				var m := modulate
				if i == 1 and j == 1:
					m.a *= center_alpha
				ci.draw_texture_rect_region(tex, o, s, m)


## 把 src 按 scale 放大后沿 x 平铺到 dest（屏幕像素，取整），最后一块截短。phase 为起始相位（素材像素，可滚动）。
static func tile_h(ci: CanvasItem, tex: Texture2D, src: Rect2, dest: Rect2, scale: float, phase: float = 0.0,
		modulate: Color = Color.WHITE) -> void:
	if tex == null or dest.size.x <= 0.0:
		return
	var d := Rect2(dest.position.round(), dest.size.round())
	var w := src.size.x * scale
	var x := d.position.x - fposmod(phase, src.size.x) * scale
	while x < d.end.x:
		var x0 := maxf(x, d.position.x)
		var x1 := minf(x + w, d.end.x)
		var s0 := (x0 - x) / scale
		var s1 := (x1 - x) / scale
		ci.draw_texture_rect_region(tex, Rect2(x0, d.position.y, x1 - x0, d.size.y),
			Rect2(src.position.x + s0, src.position.y, s1 - s0, src.size.y), modulate)
		x += w


## 按 scale 原样放大画一帧（左上角取整）。
static func blit(ci: CanvasItem, tex: Texture2D, src: Rect2, at: Vector2, scale: float,
		modulate: Color = Color.WHITE) -> void:
	if tex != null:
		ci.draw_texture_rect_region(tex, Rect2(at.round(), (src.size * scale).round()), src, modulate)
