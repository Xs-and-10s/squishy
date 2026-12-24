"""Compare reed performances against T4 at the original mix levels."""
import wave,array
from pathlib import Path
def sample(step):
    return 48000*60*step//396
for title,first in [('wonder',42),('lights',210)]:
    with wave.open(f'build/fireflies-reed-{title}.wav','wb') as w:
        w.setparams((1,2,48000,0,'NONE',''))
        for take in ['t4','r1','r2','r3']:
            with wave.open(str(Path('build')/f'fireflies-{take}.wav')) as f:
                x=array.array('h',f.readframes(f.getnframes()))
            if take=='t4':
                base=x
            assert len(x)==len(base) and x[:sample(45)]==base[:sample(45)] and x[sample(402):]==base[sample(402):]
            clip=x[sample(first):sample(first+60)]
            for i in range(2400):
                clip[i]=int(clip[i]*i/2400)
                clip[-1-i]=int(clip[-1-i]*i/2400)
            w.writeframes(clip.tobytes()+bytes(2*(480000-len(clip))))
