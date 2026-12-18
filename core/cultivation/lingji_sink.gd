class_name LingjiSink
extends RefCounted
## 允许接收灵机的容器接口（B1，规格书第 3 章“先补自身，再补允许接收的容器，全满暂停”）。
##
## 炼化（逐块炼化与采集炼化）所得先补修士自身的灵机池，满了再按登记顺序补进这些容器。
## 首版还没有储能法器（潮珠等在 B2/E 接入），Cultivation.lingji_sinks 默认为空；
## 以后的法器、设施只要继承本类、登记进去即可，不改炼化规则。


## 还能接收多少灵机（>= 0）。
func room() -> float:
	return 0.0


## 存入至多 amount，返回实际存入的量（不超过 room()）。
func put(_amount: float) -> float:
	return 0.0
