# Brass Attacks: its chart, composed in note names, emitted as Odin (src/game/brass_chart.odin).
# Run: python3 tools/brass_compose.py src/game/brass_chart.odin
import re,sys
NAMES={'C':0,'D':2,'E':4,'F':5,'G':7,'A':9,'B':11}
def note(t):
    if t=='.': return 'R'
    if t=='-': return 'CUT'
    m=re.fullmatch(r'([A-G])(#|b)?(-?\d)',t); assert m,t
    v=NAMES[m[1]]+{'#':1,'b':-1,None:0}[m[2]]+12*(int(m[3])+1)
    return str(v-62)
def bars(*bs):
    toks=[]
    for b in bs: 
        t=b.split(); assert len(t)==8,(b,len(t)); toks+=t
    assert len(toks)==32
    return toks
def notes(*bs): return '{'+', '.join(note(t) for t in bars(*bs))+'}'
def digits(s):
    s=s.replace('|','').replace(' ','')
    assert len(s)==32,(s,len(s)); return '{'+', '.join('0' if c=='.' else c for c in s)+'}'
def mask(s):
    s=s.replace('|','').replace(' ','');assert len(s)==32,s
    v=0
    for i,c in enumerate(s):
        if c!='.': v|=1<<i
    return hex(v)
CH={'Dm9':'F3 A3 C4 E4','Bb7#11':'Ab3 C4 D4 E4','A7alt':'G3 C#4 F4 C5','DANGER':'Ab3 C#4 F4 Eb5','Eb9':'G3 C#4 F4 A#4',
 'Gm9':'Bb3 D4 F4 A4','C9':'Bb3 D4 E4 A4','Fmaj7':'A3 C4 E4 F4','Bbmaj7':'A3 D4 F4 Bb4','Em7b5':'G3 Bb3 D4 E4','A7b13':'G3 C#4 F4 A4','C7#9':'E3 Bb3 D#4 G4'}
def chords(*cs): return '{'+', '.join('{'+', '.join(note(n) for n in CH[c].split())+'}' for c in cs)+'}'
REST='. . . . . . . .'
VAMP=('Dm9','Dm9','Bb7#11','A7alt')
RIFF=('D2 . D2 A2 . D3 C3 B2','A2 . G2 F2 . Eb3 D3 Ab2','Bb1 . Bb1 F2 . Bb2 Ab2 G2','A1 . A1 E2 . A2 G2 C#2')
WALK=('D2 . F2 . A2 . C3 .','D3 . C3 . A2 . B2 .','Bb2 . Ab2 . F2 . D2 .','A1 . E2 . G2 . C#2 .')
HEAD1=('. Eb5 D5 . Ab4 A4 . C5','. . D5 C5 A4 - . .')
HEAD_A=HEAD1+('. Bb4 D5 E5 . D5 C5 Bb4','Eb5 D5 . G#4 A4 - . .')
HEAD_B=HEAD1+('. G5 F5 E5 . D5 . Bb4','Eb5 D5 . Bb4 A4 . . -')
HEAD_STAB='........|.....1.2|........|.....13.'
CHASE=('Dm9','Gm9','Dm9','A7alt')
CHASE_BASS=('D2 . F2 . A2 . C3 .','G2 . A2 . Bb2 . B2 .','D3 . C3 . A2 . F2 .','E2 . G2 . Bb2 . C#3 .')
def build(V):
    secs=[]
    def sec(name, **k): secs.append((name,k))
    # The intro (once a lap): the blast, the bass answering, the congas scrambling in.
    sec('the riff, alone: D dorian, sure of itself (the motif hides at the end of its second bar); a snare drags it into the congas',
        chords=chords(*VAMP), bass=notes(*RIFF), bass_lvl='1.35', snare=digits('........|........|........|......44'))
    sec('the congas scramble in, the ride with them', chords=chords(*VAMP), bass=notes(*RIFF), bass_lvl='1.2', congas='2', ride='true', chick='true',
        kick=mask('x...x...|x...x...|x...x...|x...x...'), snare=digits('...1....|.1....1.|...1....|.1..1.22'))
    # The head: the heroes (the sax) call, the enemies (the brass) answer.
    common=dict(congas='1', ride='true', chick='true', pad='true', kick=mask('x...x...|x...x...|x...x...|x...x..x'))
    sec('the head: the hook is the motif, the Ab rising to A (Eb D Ab A ... C); the brass answers', chords=chords(*VAMP), lead=notes(*HEAD_A), stab=digits(HEAD_STAB),
        bass=notes(*RIFF), snare=digits('.1......|.1...2.3|...1....|.1...23.'), **common, **({'lap': '1'} if 'swap' in V else {}))
    ANS=('. . . . . Ab4 A4 C5','- . . . . . . .','. . . . . Eb5 D5 Ab4')
    if 'swap' in V: # (every second lap the roles turn round: the section plays the hook, the vibes answer)
        sec('the head, roles turned (every second lap): the section plays the hook, the vibes answer in its gaps', chords=chords(*VAMP), brass=notes(*HEAD_A), lead=notes(REST,*ANS),
            bass=notes(*RIFF), snare=digits('.1......|.1...2.3|...1....|.1...23.'), lap='2', **common)
    sec('the head, answered: it falls home to A' + (' (a hint of the Anthem high over the gap)' if 'hints' in V else ''), chords=chords(*VAMP), lead=notes(*HEAD_B), stab=digits(HEAD_STAB),
        bass=notes(*RIFF), snare=digits('.1......|.1...2.3|...1....|.1...23.'), **common,
        **(dict(glock=notes(REST,'. . . . . D6 F6 A6','- . . . . . . .',REST), glock_lvl='0.4') if 'hints' in V else {}), **({'lap': '1'} if 'swap' in V else {}))
    if 'swap' in V:
        sec('...answered, roles turned', chords=chords(*VAMP), brass=notes(*HEAD_B), lead=notes('- . . . . . . .',*ANS),
            bass=notes(*RIFF), snare=digits('.1......|.1...2.3|...1....|.1...23.'), lap='2', **common)
    pushed=mask('x..xx...|x..xx...|x..xx...|x..xx...')
    sec('the head again: the brass answers in lines now (Ab A C, rising; then the motif), the bass walks', chords=chords(*VAMP), lead=notes(*HEAD_A),
        brass=notes(REST,'. . . . . Ab4 A4 C5','. - . . . . . .','. . . . . Eb5 D5 Ab4'),
        bass=notes(*WALK), congas='1', ride='true', chick='true', pad='true', kick=pushed, snare=digits('.1......|.....2.3|.1......|.....223'))
    sec('...answered', chords=chords(*VAMP), lead=notes(*HEAD_B),
        brass=notes('- . . . . . . .','. . . . . Ab4 A4 C5','. - . . . . . .','. . . . . Eb5 D5 Ab4'),
        bass=notes(*WALK), congas='1', ride='true', chick='true', pad='true', kick=pushed, snare=digits('.1......|.....2.3|.1......|.....223'))
    # The chase: they trade 4 bars, then 2 (a half step up), then 1 (up again), then half bars (up again); over Dm9 Eb9 (the motif's b9 as a chord) Dm9 A7alt.
    chase=dict(congas='2', ride='true', chick='true', kick=mask('x..xx..x|x..xx..x|x..xx..x|x..xx...'), bass=notes(*CHASE_BASS), bass_lvl='0.9')
    sec('the chase: the heroes run 4 bars', chords=chords(*CHASE),
        lead=notes('D5 F5 A5 G5 F5 E5 D5 C5','Bb4 D5 F5 A5 G5 F5 D5 C5','D5 . A4 . C5 D5 . F5','Eb5 D5 . G#4 A4 - . .'),
        snare=digits('.1.1.1.1|.1.1.1.1|...1..1.|.1...2.3'), **chase)
    sec('the enemies answer 4 bars, heavy', chords=chords(*CHASE),
        brass=notes('D5 . . D5 . Eb5 D5 .','D5 . . D5 . F5 G5 -','Ab4 . A4 . C5 . D5 .','Eb5 D5 . Ab4 . . - .'),
        snare=digits('3..2.2..|3..2.2.3|2.2.2.2.|33.3..4.'), **chase)
    sec('trading 2s', chords=chords(*CHASE),
        lead=notes('D5 F5 A5 G5 F5 E5 D5 C5','Bb4 D5 F5 A5 G5 F5 D5 -',REST,REST),
        brass=notes(REST,REST,'Ab4 . A4 . C5 . D5 .','Eb5 D5 . Ab4 . . - .'),
        snare=digits('.1.1.1.1|.1.1.1.3|2.2.2.2.|33.3..44'), crash=mask('x.......|........|x.......|........'), **chase)
    sec('trading 1s, and at the last both on the motif', chords=chords(*CHASE),
        lead=notes('D5 F5 A5 C6 Bb5 A5 - .',REST,'F5 A5 D6 C6 A5 F5 - .','Eb5 D5 Ab4 - . . . .'),
        brass=notes(REST,'D5 . D5 . F5 G5 - .',REST,'. . . . Eb5 D5 Ab4 -'),
        snare=digits('.1.1.1..|3.3.33..|.1.1.1..|33.3.444'), crash=mask('x.......|x.......|x.......|x.......'), **chase)
    sec('the clash: home, everyone in unison, hits every 3 eighths across the bar lines (3 against 4), climbing chromatically into the blast; a breath; a roll',
        chords=chords('DANGER','DANGER','DANGER','DANGER'),
        lead=notes('D5 - . Eb5 - . E5 -','. F5 - . F#5 - . G5','- . Ab5 - . A5 - .','. . . . . . . .'),
        brass=notes('D5 - . Eb5 - . E5 -','. F5 - . F#5 - . G5','- . Ab5 - . A5 - .','- . . . . . . .'),
        stab=digits('........|........|........|4.......'),
        bass=notes('D2 . . Eb2 . . E2 .','. F2 . . F#2 . . G2','. . Ab2 . . A2 . .','D2 . . . . . . .'), bass_lvl='1.1',
        kick=mask('x..x..x.|.x..x..x|..x..x..|x.......'), snare=digits('3..3..3.|.3..3..3|..3..3..|3...4455'),
        **(dict(boing=mask('........|........|........|..x.....')) if 'kit' in V else {}))
    if 'bassbreak' in V:
        sec('the bass break: the bass alone with the congas, the vibes answering in its gaps with the motif',
            chords=chords(*VAMP), bass=notes('D2 F2 A2 C3 B2 A2 G2 F2','E2 . A1 . . . . .','Bb1 D2 F2 Ab2 G2 F2 D2 F2','A1 . E2 . . . . .'), bass_lvl='1.35',
            lead=notes(REST,'. . . . Eb5 D5 Ab4 -',REST,'. . . . E5 D5 C#5 A4'), congas='2', chick='true')
    # The bridge: the mystery (the sax alone over walking quarters, the brass on the Charleston).
    charl=digits('2..1....|2..1....|2..1....|2..1....')
    bridge_kit=dict(ride='true', chick='true', pad='true', kick=mask('x.......|x.......|x.......|x.......'), snare=digits('2..2....|2..2....|2..2....|2..2...1'))
    if 'softbridge' in V: # (a hush: no ride, no kick, only ghost notes on the snare and the hat's foot; the bass softer)
        bridge_kit=dict(chick='true', pad='true', bass_lvl='0.85', snare=digits('1..1....|1..1....|1..1....|1..1...1'))
    sec('the bridge: Gm9 C9 Fmaj7 Bbmaj7', chords=chords('Gm9','C9','Fmaj7','Bbmaj7'), lead=notes('G4 . Bb4 D5 . F5 . E5','. Eb5 E5 . D5 C5 . -','A4 . . . . G4 A4 C5','E5 . . . D5 . . -'),
        stab=charl, bass=notes('G2 . A2 . Bb2 . B2 .','C3 . Bb2 . A2 . G2 .','F2 . A2 . C3 . B2 .','Bb2 . A2 . G2 . F2 .'),
        **bridge_kit)
    sec('...Em7b5 A7 Dm9 A7alt' + (' (the second bar of the Anthem, quietly, in the gap)' if 'hints' in V else ''), chords=chords('Em7b5','A7b13','Dm9','A7alt'), lead=notes('. G4 Bb4 C5 D5 . C5 .','C#5 . . Bb4 A4 . G4 .','F4 . . . . . . -',REST),
        **(dict(glock=notes(REST,REST,REST,'. D6 . . Bb5 . A5 .'), glock_lvl='0.45') if 'hints' in V else {}),
        stab=charl, bass=notes('E2 . G2 . Bb2 . Ab2 .','A2 . C#3 . E3 . Eb3 .','D3 . C3 . A2 . F2 .','A1 . E2 . G2 . C#2 .'),
        **bridge_kit)
    # The breakdown and the fill.
    sec('the breakdown: half time, the bass leads again (the motif, low), congas soft', chords=chords(*VAMP),
        bass=notes('D2 . . . . . Eb2 D2','Ab1 . . . A1 . . .','Bb1 . . . F2 . Ab2 .','A1 . . . E2 . G2 C#2'), bass_lvl='1.3',
        congas='1', pad='true', kick=mask('x.......|x.......|x.......|x.......'), snare=digits('....2...|....2...|....2...|....2..1'),
        **(dict(glock=notes('D5 . F5 A5 . D6 . C#6','. D6 . . Bb5 . A5 .','G5 . D5 . . Bb4 . C5','. C#5 . E5 . G5 . .')) if 'leit' in V else {}))
    sec('the fill: the bass hammers D, Eb, E, then walks into A7; the brass swells; the snare goes from ghosts to hits to rolls', chords=chords('Dm9','Eb9','Em7b5','A7alt'),
        stab=digits('2...2...|2...2...|2...2...|2.2.2.2.'),
        bass=notes('D2 D2 D2 D2 D2 D2 D2 D2','Eb2 Eb2 Eb2 Eb2 Eb2 Eb2 Eb2 Eb2','E2 E2 E2 E2 E2 E2 E2 E2','A1 A1 B1 B1 C2 C2 C#2 C#2'), bass_lvl='1.1',
        congas='2', chick='true', kick=mask('x.x.x.x.|x.x.x.x.|x.x.x.x.|xxxxxxxx'), snare=digits('11111111|22222222|44444444|55553355'),
        **(dict(mroll=notes('D3 . . . . . . .','Eb3 . . . . . . .','E3 . . . . . . .','A2 . . . . . . -')) if 'mroll' in V else {}))
    # The shout: the whole brass section plays the hook in block chords, the sax in unison, a trumpet an octave over; the riff under it.
    shout=dict(congas='2', ride='true', chick='true', pad='true', double='true', kick=pushed, bass=notes(*RIFF), bass_lvl='0.95', **(dict(clap=mask('..x...x.|..x...x.|..x...x.|..x...x.')) if 'kit' in V else {}))
    sec('the shout' + (' (the Anthem rising arpeggio, quietly, over the top into the second)' if 'hints' in V else ''), chords=chords(*VAMP), lead=notes(*HEAD_A), brass=notes(*HEAD_A), stab=digits('........|.......2|........|......3.'),
        snare=digits('..2...2.|..2..2.3|..2...2.|..2..23.'), crash=mask('x.......|........|x.......|........'), **shout,
        **(dict(glock=notes(REST,REST,REST,'. . . . . D6 F6 A6'), glock_lvl='0.45') if 'hints' in V else {}))
    if 'picardy' in V:
        k=dict(shout); k['bass']=notes(*RIFF[:2],'A1 . A1 E2 . A2 G2 C#2','D2 . . . A1 B1 C2 C#2')
        sec('the shout, answered; the turnaround on A7alt opens to D MAJOR for a bar (a glimmer: the hero wins), a bell ringing, before the riff takes it back to minor',
            chords=chords('Dm9','Dm9','A7alt','Dmaj'), lead=notes(*HEAD_B[:2],'Eb5 D5 . Ab4 A4 . . -','F#5 . . . . . . -'), brass=notes(*HEAD_B[:2],'Eb5 D5 . Ab4 A4 . . -',REST),
            stab=digits('........|.......2|........|2.......'), glock=notes(REST,REST,REST,'D6 . . . . . . .'),
            snare=digits('..2...2.|..2..2.3|..2.3445|3.......'), crash=mask('x.......|........|x.......|x.......'), lap='2', **k)
    if True:
      sec('the shout, answered; the motif, then a turnaround (the section swells on A7alt, a snare roll builds, the bass walks up) lands on the riff, from the top', chords=chords(*VAMP), lead=notes(*HEAD_B[:3], 'Eb5 D5 . Ab4 - . . .'), brass=notes(*HEAD_B[:3], 'Eb5 D5 . Ab4 - . . .'),
        stab=digits('........|.......2|........|....2...'),
        snare=digits('..2...2.|..2..2.3|..2...2.|3..3.445'), crash=mask('x.......|........|x.......|........'), **shout, **({'lap': '1'} if 'picardy' in V else {}))
    return secs

CH['Dmaj']='F#3 A3 D4 F#4'
ALLR='{'+', '.join(['R']*32)+'}'
BASE={'leit','kit','picardy','bassbreak','mroll','hints','swap','softbridge'}
CHARTS=[('BRASS_CHART', BASE, "Mark's picks: the leitmotif (and its hints), Squishy's kit, the Picardy lift and the head's roles turned round (every second lap), the bass break, the marimba roll, a hushed bridge")]
out=['package game','','// Brass Attacks (Mark, 2026-12-21): its charts, a section a loop (4 bars of','// swung eighths), round and round (chart_step). Generated from note names','// (tools/brass_compose.py: python3 tools/brass_compose.py src/game/brass_chart.odin).','']
for cname,V,desc in CHARTS:
    out.append(f'// {desc}')
    out.append(f'{cname} := [?]Section {{')
    for name,k in build(V):
        for f in ('lead','brass','bass','glock','mroll'): k.setdefault(f, ALLR)
        out.append('\t// '+name)
        out.append('\t{'+', '.join(f'{a} = {b}' for a,b in k.items())+'},')
    out.append('}')
    out.append('')
open(sys.argv[1],'w').write('\n'.join(out))
print('ok')
