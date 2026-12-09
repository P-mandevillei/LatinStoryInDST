"""Run the mocked suites with Lua 5.1 (requires the optional lupa package)."""
import pathlib
import os
import sys
import tempfile
import zipfile

# Keep the optional test runtime outside the mod's distributed game files.
sys.path.insert(0, str(pathlib.Path(tempfile.gettempdir()) / "latin-king-lua"))
from lupa.lua51 import LuaRuntime

root = pathlib.Path(__file__).resolve().parent.parent
os.chdir(root)
for name in sys.argv[1:] or ["libellusprogress", "casa", "dialogselection", "king", "selectionsync", "storyspeech"]:
    path = root / "tests" / (name + "_test.lua")
    print("RUN", path.name, flush=True)
    runtime = LuaRuntime()
    # Exercise the real pet limit, attachment, saving, and migration code.
    bundle = root.parent.parent / "data" / "databundles" / "scripts.zip"
    if bundle.exists():
        with zipfile.ZipFile(bundle) as scripts:
            source = scripts.read("scripts/components/petleash.lua").decode("utf-8")
        runtime.globals().package.preload["components/gamepetleash"] = runtime.eval(
            "function(source) return assert(loadstring(source)) end"
        )(source)
        if name == "storyspeech":
            with zipfile.ZipFile(bundle) as scripts:
                runtime.globals().package.preload["widgets/gametext"] = runtime.eval(
                    "function(source) return assert(loadstring(source)) end"
                )(scripts.read("scripts/widgets/text.lua").decode("utf-8"))
        if name == "casa":
            with zipfile.ZipFile(bundle) as scripts:
                for module, filename in {
                    "components/gamemaprecorder": "components/maprecorder.lua",
                    "gamemapscroll": "prefabs/mapscroll.lua",
                }.items():
                    runtime.globals().package.preload[module] = runtime.eval(
                        "function(source) return assert(loadstring(source)) end"
                    )(scripts.read("scripts/" + filename).decode("utf-8", errors="replace"))
        if name in ("king", "selectionsync"):
            with zipfile.ZipFile(bundle) as scripts:
                for module, filename in {
                    "components/nativecourtsleeper": "components/sleeper.lua",
                    "components/nativecourtinstrument": "components/instrument.lua",
                    "components/gameamphibiouscreature": "components/amphibiouscreature.lua",
                    "gamecommonstates": "stategraphs/commonstates.lua",
                    "gamehoundgraph": "stategraphs/SGhound.lua",
                    "easing": "easing.lua",
                }.items():
                    runtime.globals().package.preload[module] = runtime.eval(
                        "function(source) return assert(loadstring(source)) end"
                    )(scripts.read("scripts/" + filename).decode("utf-8", errors="replace"))
                source = scripts.read("scripts/prefabs/panflute.lua").decode("utf-8")
                source = source.replace('return Prefab("panflute", fn, assets)',
                    'return {OnPlayed = OnPlayed, HearPanFlute = HearPanFlute}')
                runtime.globals().package.preload["nativecourtpanflute"] = runtime.eval(
                    "function(source) return assert(loadstring(source)) end"
                )(source)
            dependency = root.parents[3] / "workshop/content/322330/2522543318/scripts/prefabs/bigfoot.lua"
            if dependency.exists():
                source = dependency.read_text(encoding="utf-8")
                # Load the dependency's actual stomp and its local wake helper,
                # without constructing its artwork or modifying dependency files.
                source = source[source.index("local CANT_TAGS"):source.index("local function SpawnPrint")]
                runtime.globals().package.preload["nativecourtfootstomp"] = runtime.eval(
                    "function(source) return assert(loadstring(source)) end"
                )(source + "\nreturn Stomp")
    runtime.execute(path.read_text(encoding="utf-8-sig"))

lua = LuaRuntime()
for path in [root / "modmain.lua", root / "modinfo.lua", *root.glob("scripts/**/*.lua")]:
    lua.execute("assert(loadstring(...))", path.read_text(encoding="utf-8-sig"))
print("All mod Lua files parse under Lua 5.1.")
