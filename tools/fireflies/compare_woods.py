"""Render with t4 r4 c5b l4 b1 (or b2, b3), then run this script."""
import array, wave
from pathlib import Path
def bar(n):
    return 48000*120*n//66
with wave.open('build/fireflies-woods-comparison.wav','wb') as w:
    w.setparams((1,2,48000,0,'NONE',''))
    for name in ['c5b-l4','b1','b2','b3']:
        with wave.open(str(Path('build')/f'fireflies-{name}.wav')) as f:
            x=array.array('h',f.readframes(f.getnframes()))
        if name=='c5b-l4':base=x
        assert base[:bar(12)]==x[:bar(12)] and base[bar(17):]==x[bar(17):]
        y=x[bar(11):bar(21)]
        for j in range(2400):
            y[j]=int(y[j]*j/2400)
            y[-1-j]=int(y[-1-j]*j/2400)
        w.writeframes(y.tobytes()+bytes(2*(960000-len(y))))
