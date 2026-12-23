"""Render the complete Sticky Business cycle. Run python3 tools/sticky/rotation.py."""
import subprocess
import wave
from pathlib import Path

folder = Path("build")
folder.mkdir(exist_ok=True)
renderer = folder / "sticky-rotation-preview"
subprocess.run(["odin","build","tools/sticky",f"-out:{renderer}"],check=True)

def read(path):
    with wave.open(str(path)) as w:
        assert w.getparams()[:3] == (1,2,48000)
        return w.readframes(w.getnframes())

def bar(n):
    return 2*(48000*240*n//104)

passes = []
for i in range(6):
    p = ("p2","p4")[i%2]
    c = ("c1","c2","c3")[i%3]
    path = folder / f"sticky-{p}-{c}.wav"
    subprocess.run([str(renderer),str(path),"float","linger","duet","h4",p,c],check=True)
    audio = read(path)
    assert len(audio)==bar(28)
    passes.append(audio)
    print(i+1,p,c,round(i*len(audio)/96000,3))

# Only A' bars 2–3 and the four bars of Slow Float can differ.
assert len(set(passes))==6
for i,x in enumerate(passes):
    ref = passes[0]
    assert x[:bar(7)]==ref[:bar(7)] and x[bar(9):bar(14)]==ref[bar(9):bar(14)]
    assert x[bar(18):]==ref[bar(18):]
    assert x[bar(7):bar(9)]==passes[i%2][bar(7):bar(9)]
    assert x[bar(14):bar(18)]==passes[i%3][bar(14):bar(18)]

out = folder / "sticky-six-passes.wav"
with wave.open(str(out),"wb") as w:
    w.setparams((1,2,48000,0,'NONE',''))
    for x in passes:
        w.writeframes(x)
assert read(out)==b''.join(passes)
