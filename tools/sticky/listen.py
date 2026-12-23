"""Run python3 tools/sticky/listen.py after rendering the suite."""
from pathlib import Path
from base64 import b64encode
import sys

extended_float = 'float' in sys.argv[1:]
path = Path('build/sticky-float.wav' if extended_float else 'build/sticky-colors-loop.wav')
page = r"""<!doctype html><html lang=en><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1">
<title>Sticky Business · Listening room</title>
<style>
*{box-sizing:border-box}body{background:#10161e;color:#fbf3dd;font:16px system-ui;margin:0 auto;max-width:880px;padding:0 16px 50px}
header{position:sticky;top:0;background:#10161efc;padding:22px 0 14px;z-index:2}
small{font:700 12px monospace;letter-spacing:1.5px;color:#abdaca}
h1{font-size:clamp(28px,5vw,46px);letter-spacing:-1.5px;margin:5px 0 12px}
audio{width:100%;height:42px}#strip{display:flex;gap:3px;margin:14px 0 8px}
button,input,textarea{font:inherit;border:none;border-radius:7px;padding:9px;background:#293644;color:inherit;min-width:0}
button{cursor:pointer;font-weight:650}button:hover{filter:brightness(1.3)}#strip button{background:var(--c);color:#141b21;padding:7px 0}
#strip .active{outline:2px solid white;outline-offset:1px}
article{display:grid;grid-template-columns:1fr auto;align-items:center;gap:8px 15px;border-left:5px solid var(--c);background:#1c2632;margin:9px 0;padding:14px;border-radius:8px}
article.active{background:#273748}article>button{background:none;text-align:left;color:var(--c);padding:0}
article input{grid-column:1/-1;background:#111a24;font-size:14px}input::placeholder{color:#9ba8b6}
span,p{font-size:14px;color:#c8d4df}span{display:block;font-weight:400;margin-top:5px}
div.score{display:flex;gap:5px}.score button{width:36px}.score [aria-pressed=true]{background:var(--c);color:#10161e}
textarea{width:100%;margin-top:12px}#copy{background:#a9e6c8;color:#10161e}
@media(max-width:620px){article{grid-template-columns:1fr}header{padding-top:10px}}
</style>
<header><small>A BLOB CALLED SQUISHY &nbsp; / &nbsp; 104 BPM</small><h1>Sticky Business</h1>
<audio id="song" controls loop preload="auto" src="data:audio/wav;base64,%%"></audio>
<div id="strip"></div><small id="now">28 BARS · LOOP ON</small></header>
<p>Play the loop or jump in by section. Rate each part from 1 (rethink) to 5 (keep). Click a rating again to clear it.</p>
<main></main>
<p>Ratings and notes stay in this browser when local storage is available. Copy your feedback to share it.</p>
<button id="copy">Copy feedback</button><textarea aria-label="Feedback summary" rows=9 readonly></textarea>
<script>
const parts=[
["I",0,"Bass pickup","Two bars of bass and drums.","#fdd183"],
["A",2,"Double Take","The repeated D and the bluesy slide into B.","#fc9b7c"],
["A′",6,"Second Take","Walking clavinet and the high B to B♭ turn.","#ffb7be"],
["B",10,"Cat Burglar","G Dorian. The bass approaches B♭ from A.","#c9a5ff"],
["C",14,"Slow Float","Half-time electric piano over E♭maj9, Fmaj9, Cm9 and D9.","#91cdfb"],
["D",18,"Tag Team","Mallets lead. The pipe follows six sixteenths later, an octave down.","#8ce5cf"],
["E",22,"Home Stretch","Double Take returns with a mallet reply and a stop.","#d3eb84"],
["F",26,"Three Hiccups","Three band hits, a drum fill and a chromatic pickup into I.","#f7c677"]];
const $=s=>document.querySelector(s),song=$('audio'), key='sticky-colors-v1';
let data={};try{data=JSON.parse(localStorage.getItem(key))||{}}catch{}
const stamp=b=>{let t=b*240/104;return Math.floor(t/60)+':'+(t%60).toFixed(1).padStart(4,'0')};
function sync(){
 $('textarea').value='Sticky Business · 28-bar loop\n'+parts.map(([id,b,title])=>id+' '+title+'  '+(data[id].score?data[id].score+'/5':'—')+'  '+data[id].note).join('\n');
 try{localStorage.setItem(key,JSON.stringify(data))}catch{}
}
parts.forEach(([id,b,title,desc,c],i)=>{
 let r=data[id]??={note:'',score:0},row=document.createElement('article'),tab=document.createElement('button');
 tab.style.flex=(parts[i+1]?.[1]??28)-b;tab.textContent=id;tab.title=title;
 for(const el of [row,tab])el.style.setProperty('--c',c);
 row.innerHTML='<button>▶ '+stamp(b)+'　'+id+' · '+title+'<span>'+desc+'</span></button><div class=score></div><input placeholder="What works? What would you change?" maxlength=600>';
 $('#strip').append(tab);$('main').append(row);
 tab.onclick=row.firstChild.onclick=()=>{song.currentTime=b*240/104;song.play()};
 const input=row.lastChild;input.value=r.note;input.setAttribute('aria-label',title+' notes');input.oninput=()=>{r.note=input.value;sync()};
 const scores=row.children[1],paint=()=>[...scores.children].forEach((btn,j)=>btn.setAttribute('aria-pressed',r.score===j+1));
 for(let n=1;n<=5;n++){let btn=document.createElement('button');btn.textContent=n;btn.setAttribute('aria-label',title+' '+n+'/5');btn.onclick=()=>{r.score=r.score===n?0:n;paint();sync()};scores.append(btn)}paint()
});
sync();
song.ontimeupdate=()=>{let bar=song.currentTime*104/240,idx=parts.filter(p=>p[1]<=bar+.00001).length-1;
 for(const parent of [$('main'),$('#strip')])[...parent.children].forEach((el,j)=>el.classList.toggle('active',idx===j));
 $('#now').textContent=parts[idx][0]+' · '+parts[idx][2]+'  /  BAR '+Math.min(28,1+Math.floor(bar))+' OF 28'};
$('#copy').onclick=async()=>{let t=$('textarea');t.select();try{await navigator.clipboard.writeText(t.value);$('#copy').textContent='Copied'}catch{$('#copy').textContent='Selected · press ⌘C or Ctrl+C'}};
</script></html>"""
if extended_float:
    page = (page.replace('sticky-colors-v1', 'sticky-float-v1')
            .replace('Sticky Business', 'Sticky Business · Extended Float')
            .replace('Walking clavinet and the high B to B♭ turn.', 'Short clavinet replies, followed by the high B to B♭ turn.')
            .replace('G Dorian. The bass approaches B♭ from A.', 'G Dorian. Listen for the piano entering under the last phrase at 0:31.')
            .replace('["D",18,"Tag Team","Mallets lead. The pipe follows six sixteenths later, an octave down."',
                     '["C′",18,"Slow Float · Return","Gm9 to C13, Am7 and D9. The bass, backbeat and two-note hook return in stages."'))
path.with_suffix('.html').write_text(page.replace('%%',b64encode(path.read_bytes()).decode()))
