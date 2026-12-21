# Create a plan

Give each task one reviewable outcome and independent check. List prerequisites once, earlier IDs only. Leave files unchanged. Flag blockers instead of guessing.

With task_ids, return only a nonempty JSON array matching task_schema per task. Use consecutive supplied IDs from the first. Match project settings, task profiles and exact prompt paths (activity first). Without matching profiles use pending harness/model and no tools. Minimize tools. Copy acceptance strings exactly, covering every scenario. Include real context paths from findings. Use five constraints in order, preserving prefixes:

["Inputs: required formats","Output: expected result","decisions","Simplify: simplification pass","Retest: expected outcome"]
