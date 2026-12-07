class_name Testing
extends RefCounted

var fails: Array[String] = []


func assert_true(cond: bool, msg: String = "") -> void:
	if not cond:
		fails.append(msg)


func assert_near(a: float, b: float, tol: float, msg: String = "") -> void:
	if absf(a - b) > tol:
		fails.append("%s (%s vs %s, tol %s)" % [msg, a, b, tol])
