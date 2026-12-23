"""Build an offline gapless player from the two 28-bar renders."""
from pathlib import Path
import base64
import wave

def audio(name):
    path = Path('build') / f'sticky-{name}.wav'
    with wave.open(str(path)) as w:
        assert w.getparams()[:3] == (1, 2, 48000)
        return w.readframes(w.getnframes())

p2, p4 = audio('h4-p2'), audio('h4-p4')
def bar(n):
    return 2*(48000*240*n//104)
assert len(p2) == len(p4) == bar(28)
assert p2[:bar(7)] == p4[:bar(7)] and p2[bar(9):] == p4[bar(9):]
assert p2 != p4
cycle = p2+p4
assert cycle == audio('full-p2-then-p4')
html = """<!doctype html><html lang=en><meta charset=utf-8>
<meta name=viewport content="width=device-width, initial-scale=1">
<title>Sticky Business · Alternating loop</title>
<style>
body{margin:10vh auto;padding:0 5vw;max-width:650px;color:#fff6dc;background:#101621;font:17px system-ui}
small{color:#a5e5d7;font: bold 14px monospace;letter-spacing:1px}
h1{font-size:clamp(34px,7vw,60px);margin:.2em 0}p{color:#c8d4df}
button{font:inherit;color:inherit;background:#253344;border:0;padding:14px;border-radius:12px;cursor:pointer}
nav{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:24px 0}
nav button{display:grid;gap:6px}strong{font-size:28px}
.live,#play{background:#a5e5d7;color:#101621}#p4.live{background:#ffc5ac}
input{width:100%;accent-color:#a5e5d7}output{display:block;margin:18px 0;font-variant-numeric:tabular-nums}
</style>
<small>A BLOB CALLED SQUISHY · 104 BPM</small><h1>Sticky Business</h1>
<p>Each pass lasts 28 bars. The melody in A′ alternates on every pass.</p>
<nav><button id=p2><strong>P2</strong>Taking Flight · Jump to A′</button>
<button id=p4><strong>P4</strong>Twice Upon a Time · Jump to A′</button></nav>
<input aria-label="Position in two passes" type=range min=0 value=0 step=.01>
<output></output><button id=play>Play loop</button> <button id=reset>Restart</button>
<script>
const $=s=>document.querySelector(s),seek=$('input'),play=$('#play');
const bytes=Uint8Array.from(atob('%%'),x=>x.charCodeAt(0)),pcm=new Int16Array(bytes.buffer);
const duration=pcm.length/48000,lap=duration/2;seek.max=duration;
let ctx,buf,src,start,pos=0;
function position(){return src?(ctx.currentTime-start)%duration:pos}
function jump(t,run=true){
 if(src){src.stop();src=null}
 pos=t%duration;
 if(run){
  if(!ctx){
   ctx=new AudioContext();buf=ctx.createBuffer(1,pcm.length,48000);
   let channel=buf.getChannelData(0);for(let i=0;i<pcm.length;i++)channel[i]=pcm[i]/32768
  }
  ctx.resume();src=ctx.createBufferSource();src.buffer=buf;src.loop=true;
  src.connect(ctx.destination);start=ctx.currentTime-pos;src.start(0,pos)
 }
 play.textContent=run?'Pause':'Play loop'
}
play.onclick=()=>jump(position(),!src);
$('#reset').onclick=()=>jump(0,!!src);
$('#p2').onclick=()=>jump(lap*6/28);
$('#p4').onclick=()=>jump(lap*34/28);
seek.oninput=()=>jump(+seek.value,!!src);
function tick(){
 const t=position(),b=Math.floor((t%lap)*28/lap);
 seek.value=t;$('#p2').classList.toggle('live',t<lap);$('#p4').classList.toggle('live',t>=lap);
 const section=['I','A','A′','B','C','C′','E','F'][[2,6,10,14,18,22,26,28].findIndex(n=>b<n)];
 $('output').textContent=(t<lap?'P2':'P4')+'  ·  '+section+'  ·  Bar '+(b+1)+' of 28';
 requestAnimationFrame(tick)
}tick()
</script></html>"""
Path('build/sticky-alternating.html').write_text(html.replace('%%',base64.b64encode(cycle).decode()))
