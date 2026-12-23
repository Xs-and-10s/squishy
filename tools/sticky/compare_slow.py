"""Half a bar of B, T5, four bars of C and the first two bars of C'."""
from pathlib import Path
import wave,array

def bar(n):
    return int(n*48000*240/104)

def read(name):
    with wave.open(str(Path('build') / f'sticky-{name}.wav')) as f:
        assert f.getparams()[:3] == (1,2,48000)
        return array.array('h',f.readframes(f.getnframes()))

base=read('h4-p2')
with wave.open('build/sticky-slow-comparison.wav','wb') as out:
    out.setparams((1,2,48000,0,'NONE',''))
    for name in ('c1','c2','c3'):
        x=read(name)
        assert x[:bar(14)]==base[:bar(14)] and x[bar(18):]==base[bar(18):]
        clip=x[bar(12.5):bar(20)]
        for j in range(2400):
            clip[-1-j]=int(clip[-1-j]*j/2400)
        out.writeframes(clip.tobytes()+bytes(2*(18*48000-len(clip))))
