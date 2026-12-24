"""T4, all eight bars of C and one bar of Afterglow in 22.5 s slots."""
import wave,array
import sys
from pathlib import Path
def bar(n):
    return 48000*120*n//66
combo = 'c4' in sys.argv[1:]
target = 'fireflies-c3-c4.wav' if combo else 'fireflies-lights-comparison.wav'
names = ['c3','c4'] if combo else ['r4-clean','c1','c2','c3']
if 'c5' in sys.argv:
    target = 'fireflies-three-peaks.wav'
    names = ['c5a','c5b','c5c']
with wave.open('build/fireflies-r4-clean.wav') as ref:
    base=array.array('h',ref.readframes(ref.getnframes()))
with wave.open(str(Path('build')/target),'wb') as out:
    out.setparams((1,2,48000,0,'NONE',''))
    for name in names:
        with wave.open(str(Path('build')/f'fireflies-{name}.wav')) as w:
            x=array.array('h',w.readframes(w.getnframes()))
        assert x[:bar(20)]==base[:bar(20)] and x[bar(28):]==base[bar(28):]
        y=x[bar(17):bar(29)]
        for j in range(3200):
            y[j]=int(y[j]*j/3200)
            y[-1-j]=int(y[-1-j]*j/3200)
        out.writeframes(y.tobytes()+bytes(2*(1080000-len(y))))

if 'c5' in sys.argv:
    with wave.open('build/fireflies-peaks-closeup.wav','wb') as out:
        out.setparams((1,2,48000,0,'NONE',''))
        for name in names:
            with wave.open(f'build/fireflies-{name}.wav') as f:
                f.setpos(bar(22))
                clip=array.array('h',f.readframes(bar(26)-bar(22)))
            for i in range(2200):
                clip[i]=int(clip[i]*i/2200)
                clip[-1-i]=int(clip[-1-i]*i/2200)
            out.writeframes(clip.tobytes()+bytes(2*(384000-len(clip))))
