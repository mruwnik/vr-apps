class_name Tasks
# WorkerThreadPool wants every task waited for: one still unwaited at exit has its lambda freed after its script,
# a double free that aborts Godot.

static var ids: Array[int] = []


static func run(f: Callable) -> void:
	var done := ids.filter(func(id: int) -> bool: return WorkerThreadPool.is_task_completed(id))
	for id: int in done:
		WorkerThreadPool.wait_for_task_completion(id)
	ids = ids.filter(func(id: int) -> bool: return id not in done)
	ids.append(WorkerThreadPool.add_task(f))


static func join() -> void:
	for id in ids:
		WorkerThreadPool.wait_for_task_completion(id)
	ids.clear()
