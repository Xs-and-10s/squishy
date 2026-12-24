"""Matched listening edits of existing B0 and B2 recordings."""
import wave, array, math
from pathlib import Path
def read(name):
    with wave.open(str(Path('build') / ('fireflies-'+name+'.wav'))) as w:
        assert w.getparams()[:3] == (1,2,48000)
        return array.array('h', w.readframes(w.getnframes()))
def bar(n):
    return 48000*120*n//66
def ramp(t):
    t=min(1,max(0,t))
    return t*t*(3-2*t)
def save(name,x):
    with wave.open('build/fireflies-'+name+'.wav','wb') as w:
        w.setparams((1,2,48000,0,'NONE',''))
        w.writeframes(x.tobytes())
home=read('c5b-l4')
orig=read('b2')
def return_at(n):
    x=orig[:]
    cut=bar(n)
    for j in range(cut-1440,cut):
        x[j]=round(orig[j]+ramp((j-cut+1440)/1440)*(home[j]-orig[j]))
    x[cut:]=home[cut:]
    return x
# A low shelf centered at 210 Hz, smoothly restore the low end before T4.
def lighter():
    x=orig[:]
    g=10**(-8/40)
    w=2*math.pi*210/48000
    c=math.cos(w)
    d=math.sqrt(2*g)*math.sin(w)
    a=g+1+(g-1)*c+d
    a1=-2*(g-1+(g+1)*c)
    a2=g+1+(g-1)*c-d
    b0=g*(g+1-(g-1)*c+d)
    b1=2*g*(g-1-(g+1)*c)
    b2=g*(g+1-(g-1)*c-d)
    y1=y2=0
    for j in range(bar(12)-4800,bar(16)):
        y=(b0*orig[j]+b1*orig[j-1]+b2*orig[j-2]-a1*y1-a2*y2)/a
        y2,y1=y1,y
        weight=ramp((j-bar(12))/48000)*ramp((bar(16)-j)/68000)
        x[j]=round(orig[j]+weight*(y-orig[j]))
    return x
reel=array.array('h')
for name,x in [('b2',orig),('b2a',return_at(14)),('b2b',lighter()),('b2c',return_at(15))]:
    assert x[:bar(12)]==orig[:bar(12)] and x[bar(17):]==orig[bar(17):]
    if name!='b2':save(name,x)
    clip=x[bar(11):bar(21)]
    for j in range(2400):
        clip[j]=int(clip[j]*j/2400)
        clip[-1-j]=int(clip[-1-j]*j/2400)
    reel.extend(clip)
    reel.extend(array.array('h',[0])*(960000-len(clip)))
save('b2-edits',reel)
