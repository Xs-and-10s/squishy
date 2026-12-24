"""Run python3 tools/fireflies/rotation.py from the project root."""
from pathlib import Path
import array,subprocess,wave
folder=Path('build')
folder.mkdir(exist_ok=True)
exe=folder/'fireflies-rotation'
subprocess.run(['odin','build','tools/fireflies','-out:'+str(exe)],check=True)
def bar(n):
    return int(n*48000*120/66)
def read(path):
    with wave.open(str(path)) as w:
        assert w.getparams()[:3]==(1,2,48000)
        return array.array('h',w.readframes(w.getnframes()))
def save(name,buf):
    with wave.open(str(folder/f'fireflies-{name}.wav'),'wb') as w:
        w.setparams((1,2,48000,0,'NONE',''))
        w.writeframes(buf.tobytes())
cycle=array.array('h')
reel=array.array('h')
for i in range(6):
    peak=['c5b','c5c'][i%2]
    lights=['l1','l2','l3'][i%3]
    path=folder/f'fireflies-{peak}-{lights}.wav'
    subprocess.run([str(exe),str(path),'t4','r4',peak,lights],check=True)
    x=read(path)
    ref=read(folder/f'fireflies-{peak}.wav')
    assert len(x)==bar(36) and x[bar(17):bar(28)]==ref[bar(17):bar(28)]
    assert x[:6000]==ref[:6000] and x[-6000:]==ref[-6000:]
    if lights=='l1':assert x==ref
    if i<3:
        # Last two bars into the opening six, including the reed entrance.
        clip=x[bar(34):]+x[:bar(6)]
        for j in range(2200):
            clip[j]=int(clip[j]*j/2200)
            clip[-j-1]=int(clip[-j-1]*j/2200)
        reel.extend(clip)
        reel.extend(array.array('h',[0])*(720000-len(clip)))
    cycle.extend(x)
save('living-comparison',reel)
save('living-six',cycle)
