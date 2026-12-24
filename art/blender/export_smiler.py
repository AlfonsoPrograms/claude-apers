import sys, importlib
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sys.path.insert(0, ROOT + "/art/blender"); import apelib; importlib.reload(apelib)
apelib.export_rigged("Smiler", "Smiler", {n: "smiler_" + n for n in ("stand", "stare", "wave", "creep", "sprint", "unfold", "lunge", "peek")}, ROOT + "/models/smiler/smiler.glb")
