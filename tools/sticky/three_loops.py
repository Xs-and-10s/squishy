"""Render the first three loops with the four changes. Run python3 tools/sticky/three_loops.py."""
import subprocess
import wave
from pathlib import Path

folder = Path("build")
folder.mkdir(exist_ok=True)
renderer = folder / "sticky-revised-preview"
subprocess.run(["odin","build","tools/sticky","-o:speed",f"-out:{renderer}"],check=True)

passes = []
for i,(p,c,pattern) in enumerate([("p2","c1","2223"),("p4","c2","3344"),("p2","c3","5535")]):
    path = folder / f"sticky-new-{i+1}.wav"
    mode = "revised-hint" if i else "revised"
    subprocess.run([str(renderer),str(path),"float","linger","duet","h4",p,c,pattern,mode],check=True)
    with wave.open(str(path)) as f:
        assert f.getparams()[:3] == (1,2,48000)
        passes.append(f.readframes(f.getnframes()))

with wave.open(str(folder / "sticky-new-three-loops.wav"),"wb") as f:
    f.setparams((1,2,48000,0,'NONE',''))
    for x in passes:
        f.writeframes(x)
