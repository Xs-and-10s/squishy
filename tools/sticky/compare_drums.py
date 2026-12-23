"""Build two matched reels, ten seconds per drummer."""
from pathlib import Path
import wave,array

def bar(n):
    return 48000*240*n//104

def read(name):
    with wave.open(str(Path('build') / f'sticky-{name}.wav')) as f:
        assert f.getparams()[:3] == (1,2,48000)
        return array.array('h', f.readframes(f.getnframes()))

base=read('p2-c3')
for title,start in [('groove',0),('handoff',11)]:
    with wave.open(f'build/sticky-drums-{title}.wav','wb') as out:
        out.setparams((1,2,48000,0,'NONE',''))
        for n in range(1,6):
            x=read(f'r{n}')
            assert x[bar(13):]==base[bar(13):]
            assert (x==base)==(n==1)
            clip=x[bar(start):bar(start+4)]
            for j in range(1800):
                clip[-1-j]=int(clip[-1-j]*j/1800)
            out.writeframes(clip.tobytes()+bytes(2*(480000-len(clip))))
