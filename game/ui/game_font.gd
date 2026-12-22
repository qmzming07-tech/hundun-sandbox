class_name GameFont
extends RefCounted
## 界面字体（assets/fonts/README.md）。像素字体只能用字格整数倍的字号，所以界面脚本一律用这里的常量，不写别的数字。
## 默认主题（game/ui/theme.tres）已经是正文 24，控件不指定字体字号时就是它。
## 玩家起的名字一律用正文：标题字体只有几十个字。

const TITLE: FontFile = preload("res://assets/fonts/hundun_title.ttf")
const BODY: FontFile = preload("res://assets/fonts/hundun_body.ttf")
const DIGIT: FontFile = preload("res://assets/fonts/hundun_digit.ttf")
const TITLE_PX := 48
const BODY_PX := 24
const DIGIT_PX := 16
## 只用于调试面板
const DEBUG_PX := 12


## 让一个标签或按钮用标题字体。
static func title(c: Control) -> void:
	c.add_theme_font_override("font", TITLE)
	c.add_theme_font_size_override("font_size", TITLE_PX)
