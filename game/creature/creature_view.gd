class_name CreatureView
extends Node2D
## 敌人的灰盒画法：Astra 第二批第二组（任务 Q）的敌人素材还没画，先用调色板色块拼出轮廓，
## 一眼分得出位格：凡俗砂甲虫只用砂岩色，一阶灵化兽带灵石青晶簇与灵光眼。
## 素材交回后：有 art 条目 <id>.<动作> 时改播帧动画（接口已留，见 _draw_creature）。
##
## 所有敌人一次 _draw 画完。坐标为像素（可视坐标）：敌人的 x 按最短路搬到镜头这一侧，接缝两侧都看得到。

const TILE := 16.0
## 调色板：砂岩阴 / 砂岩 / 浅砂 / 焦炭 / 灵石青暗 / 灵石青 / 灵光 / 骨白 / 地火
const SAND_DARK := Color("#6e5e55")
const SAND := Color("#8a786b")
const SAND_LIGHT := Color("#a8978a")
const CHAR := Color("#1f1a18")
const LING_DARK := Color("#2c6f6a")
const LING := Color("#3fa596")
const LING_GLOW := Color("#8ce0c8")
const BONE := Color("#c9bba9")
const HURT_FLASH := Color(1.8, 1.8, 1.8)
const HP_BG := Color("#1f1a18", 0.8)
const HP_FG := Color("#b83a1e")
## 死亡化尘用哪种方块的颜色（FxLayer 按方块色阶换色）
const DUST_TILE := {
	"creature.sand_crawler": "tile.weathered_sand",
	"creature.spirit_beast": "tile.lingshi_vein.low",
}

var field: CreatureField
var shape: WorldShape
## 镜头中心 x（像素，可视坐标），用来把敌人搬到镜头这一侧
var camera_x := 0.0
var art: ArtManifest
var data: WorldData


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if field == null or shape == null:
		return
	var w_px := float(shape.width_cells) * TILE
	for c in field.creatures:
		var p := c.body.position * TILE
		p.x = camera_x + wrapf(p.x - camera_x, -w_px * 0.5, w_px * 0.5)
		var rect := Rect2(p, c.body.size * TILE)
		if c.encounter != null and art != null and art.has(c.id + "." + c.encounter.phase):
			_draw_formal(c, rect)
		else:
			_draw_creature(c, rect)
		if c.encounter != null:
			_warning(c.encounter, rect)
	if art != null and Input.is_action_pressed("bestiary"):
		_book()


func _draw_creature(c: Creature, r: Rect2) -> void:
	var t := c.state_time
	var mod := Color.WHITE
	if c.state == Creature.State.HURT and t < 0.12:
		mod = HURT_FLASH
	if c.dead:
		# 化尘收尾：身体由下往上散掉
		var k := clampf(t / Creature.DEATH_TIME, 0.0, 1.0)
		r = Rect2(r.position + Vector2(0, r.size.y * k), Vector2(r.size.x, r.size.y * (1.0 - k)))
		mod = Color(1, 1, 1, 1.0 - k * 0.6)
		if r.size.y < 1.0:
			return
	match c.id:
		"creature.sand_crawler":
			_draw_crawler(c, r, mod)
		"creature.spirit_beast":
			_draw_beast(c, r, mod)
		_:
			draw_rect(r, Color(SAND, mod.a))
	if not c.dead and c.hp < c.max_hp:
		var bar := Rect2(r.position + Vector2(0, -5), Vector2(r.size.x, 3))
		draw_rect(bar, HP_BG)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * c.hp / float(c.max_hp), bar.size.y)), HP_FG)


## 砂甲虫：扁平甲壳 + 三对短腿，背甲有两道风化纹。攻击时前探。
func _draw_crawler(c: Creature, r: Rect2, mod: Color) -> void:
	var f := c.facing
	var lunge := 3.0 * f if c.state == Creature.State.ATTACK and c.state_time < 0.2 else 0.0
	var step := sin(c.state_time * 18.0) if c.state == Creature.State.MOVE else 0.0
	var shell := Rect2(r.position + Vector2(2 + lunge, r.size.y * 0.25), Vector2(r.size.x - 4, r.size.y * 0.55))
	for k in 3:
		var lx := shell.position.x + 4 + k * (shell.size.x - 8) / 2.0
		var off := step * (1.0 if k % 2 == 0 else -1.0)
		draw_line(Vector2(lx, shell.end.y - 1), Vector2(lx + off * 2.0, r.end.y), _m(CHAR, mod), 1.5)
	draw_rect(shell, _m(SAND, mod))
	draw_rect(Rect2(shell.position, Vector2(shell.size.x, 2)), _m(SAND_LIGHT, mod))
	draw_rect(Rect2(shell.position + Vector2(0, shell.size.y - 2), Vector2(shell.size.x, 2)), _m(SAND_DARK, mod))
	for k in 2:
		var gx := shell.position.x + shell.size.x * (0.35 + k * 0.3)
		draw_line(Vector2(gx, shell.position.y + 2), Vector2(gx - 2, shell.end.y - 2), _m(SAND_DARK, mod), 1.0)
	# 头与触须（朝向一侧）
	var head_x := shell.end.x - 1 if f > 0 else shell.position.x - 4
	draw_rect(Rect2(Vector2(head_x, shell.position.y + 2), Vector2(5, shell.size.y - 3)), _m(SAND_DARK, mod))
	var tip := Vector2(head_x + (7 if f > 0 else -2), shell.position.y - 1)
	draw_line(Vector2(head_x + (4 if f > 0 else 1), shell.position.y + 3), tip, _m(CHAR, mod), 1.0)


## 灵化兽：瘦长四足兽，骨刺上带灵石青晶簇，眼睛灵光。扑咬时前冲、张口。
func _draw_beast(c: Creature, r: Rect2, mod: Color) -> void:
	var f := c.facing
	var attacking := c.state == Creature.State.ATTACK and c.state_time < 0.25
	var lunge := 5.0 * f if attacking else 0.0
	var gait := sin(c.state_time * 14.0) if c.state == Creature.State.MOVE else 0.0
	var torso := Rect2(r.position + Vector2(6 + lunge, r.size.y * 0.2), Vector2(r.size.x - 12, r.size.y * 0.42))
	# 四条腿
	for k in 4:
		var lx := torso.position.x + 3 + k * (torso.size.x - 6) / 3.0
		var off := gait * (2.5 if k % 2 == 0 else -2.5)
		draw_line(Vector2(lx, torso.end.y - 1), Vector2(lx + off, r.end.y), _m(SAND_DARK, mod), 2.0)
	draw_rect(torso, _m(SAND_DARK, mod))
	draw_rect(Rect2(torso.position, Vector2(torso.size.x, 3)), _m(SAND, mod))
	# 背上的骨刺与晶簇（一阶：带灵光）
	for k in 4:
		var sx := torso.position.x + 4 + k * (torso.size.x - 8) / 3.0
		var h := 4.0 + (k % 2) * 3.0
		draw_line(Vector2(sx, torso.position.y), Vector2(sx - 2 * f, torso.position.y - h), _m(BONE, mod), 1.5)
		draw_rect(Rect2(Vector2(sx - 2 * f - 1.5, torso.position.y - h - 2), Vector2(3, 3)), _m(LING if k % 2 == 0 else LING_DARK, mod))
	# 头
	var head := Rect2(Vector2(torso.end.x - 2 if f > 0 else torso.position.x - 9, torso.position.y - 3), Vector2(11, 9))
	draw_rect(head, _m(SAND, mod))
	var eye := Vector2(head.end.x - 4 if f > 0 else head.position.x + 2, head.position.y + 2)
	var glow := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 220.0 + c.serial)
	draw_rect(Rect2(eye, Vector2(2, 2)), _m(Color(LING_GLOW, glow), mod))
	if attacking:
		var jaw_x := head.end.x if f > 0 else head.position.x - 4
		draw_rect(Rect2(Vector2(jaw_x, head.position.y + 5), Vector2(4, 2)), _m(BONE, mod))
	# 尾巴
	var tail_x := torso.position.x if f > 0 else torso.end.x
	draw_line(Vector2(tail_x, torso.position.y + 3), Vector2(tail_x - 6 * f, torso.position.y - 3 + gait), _m(SAND_DARK, mod), 2.0)


static func _m(c: Color, mod: Color) -> Color:
	return Color(c.r * mod.r, c.g * mod.g, c.b * mod.b, c.a * mod.a)


func _sprite(id: String, at: Vector2, frame: int, face: int, angle := 0.0) -> void:
	var anchor := art.vec2(id, "anchor_px", Vector2.ZERO)
	draw_set_transform(at.round(), angle, Vector2(face, 1))
	draw_texture_rect_region(art.texture(id), Rect2(-anchor, Vector2(art.frame_size(id))), art.frame_rect(id, frame))
	draw_set_transform(Vector2.ZERO)


func _draw_formal(c: Creature, rect: Rect2) -> void:
	var ai := c.encounter
	var id := c.id + "." + ai.phase
	var clip := ArtClip.new(art, id)
	var duration := ai.elapsed
	if ai.warning() and ai.phase != "wake":
		duration *= float(art.frame_count(id)) / (art.fps(id) * float(ai.cfg.windup))
	clip.advance(fmod(duration, float(clip.count()) / art.fps(id)) if art.loops(id) else duration)
	var at := rect.get_center()
	if ai.kind in ["nest", "pool"]:
		at.y = rect.end.y
	if ai.kind == "wall":
		at.x -= c.facing * rect.size.x * 0.5
	if ai.kind == "pool" and ai.wet:
		var base := rect.get_center() + Encounter.offset(field.grid, c.body.center(), ai.home) * TILE
		var start := base + Vector2(ai.water_span.x - 0.5, -0.4) * TILE
		var width := (ai.water_span.y - ai.water_span.x + 1) * TILE
		draw_rect(Rect2(start, Vector2(width, 14)), Color("#42878888"))
		draw_line(start, start + Vector2(width, 0), LING_GLOW)
	if ai.kind == "nest" and (ai.phase == "charge" or (ai.phase == "alert" and clip.frame in art.ints(id, "scrape_frames"))):
		var dust := "fx.charge_dust"
		_sprite(dust, at - Vector2(11 * c.facing, 0), int(ai.elapsed * art.fps(dust)) % art.frame_count(dust), c.facing)
	_sprite(id, at, clip.frame, c.facing)
	for shot in ai.shots:
		var p := rect.get_center() + Encounter.offset(field.grid, c.body.center(), shot[0]) * TILE
		var fx := "fx.water_spike" if ai.kind == "pool" else "fx.crystal_spike"
		_sprite(fx, p, int(ai.elapsed * art.fps(fx)) % art.frame_count(fx), 1, (shot[1] as Vector2).angle())
	if not c.dead and c.hp < c.max_hp:
		draw_rect(Rect2(rect.position - Vector2(0, 5), Vector2(rect.size.x * c.hp / float(c.max_hp), 2)), HP_FG)


## 按住 J 查阅四种生灵。图鉴使用单独画像，不参与碰撞。
func _book() -> void:
	var inverse := get_canvas_transform().affine_inverse()
	draw_set_transform_matrix(inverse)
	var center := get_viewport_rect().get_center()
	draw_rect(Rect2(center - Vector2(232, 68), Vector2(464, 136)), Color("#101e26d1"))
	var x := -216
	for entry in field.defs:
		var id: String = entry.id
		if not art.has(id + ".portrait"):
			continue
		var at := center + Vector2(x, -49)
		draw_texture(art.texture(id + ".portrait"), at)
		if data != null:
			draw_string(GameFont.BODY, at + Vector2(-8, 92), data.text(id), HORIZONTAL_ALIGNMENT_CENTER, 112, GameFont.BODY_PX, BONE)
		x += 112
	draw_set_transform(Vector2.ZERO)


func _warning(ai: Encounter, rect: Rect2) -> void:
	if ai.warning():
		var center := rect.get_center()
		var visible := get_canvas_transform().affine_inverse() * get_viewport_rect()
		var mark := center.clamp(visible.position + Vector2.ONE * 15, visible.end - Vector2.ONE * 15)
		draw_arc(mark, 12, -PI * 0.5, TAU * clampf(ai.elapsed / float(ai.cfg.wake if ai.phase == "wake" else ai.cfg.windup), 0, 1) - PI * 0.5, 24, Color("#ffcd80"), 2)
		draw_line(mark, mark + ai.aim * 25, Color("#ffe1a0"), 2)
