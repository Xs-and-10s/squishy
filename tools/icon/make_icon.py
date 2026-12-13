# Draws the app icon: a 32x32 pixel scene (Squishy squashed on the Meadow
# floor) scaled to 1024 px with nearest-neighbour. Needs Pillow.
#   python3 tools/icon/make_icon.py ios/Assets.xcassets/AppIcon.appiconset/icon-1024.png /tmp/icon-180.png
from PIL import Image
import math, sys
N=32; S=1024//N
img=Image.new("RGB",(N,N))
px=img.load()
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
sky_top=(74,150,214); sky_bot=(158,208,196)
hill=(116,178,128); hill2=(150,204,176)
dirt=(108,77,56); dirt_dk=(84,58,42); grass=(98,190,72)
for y in range(N):
  for x in range(N):
    px[x,y]=lerp(sky_top,sky_bot,y/N)
# far hills
for x in range(N):
  h=int(19-3*math.sin(x/4.0+0.5)-1.5*math.sin(x/2.3))
  for y in range(h,N): px[x,y]=hill2
  h=int(21-2.5*math.sin(x/3.3+2.2))
  for y in range(h,N): px[x,y]=hill
# cloud
for (cx,cy,r) in [(6,6,2.6),(9,5,3.2),(12,6,2.4),(24,9,1.8),(26,8,2.4)]:
  for y in range(N):
    for x in range(N):
      if (x-cx)**2+((y-cy)*1.3)**2<=r*r: px[x,y]=(236,246,250)
# ground
G=25
for y in range(G,N):
  for x in range(N): px[x,y]=dirt
for x in range(N): px[x,G]=grass; px[x,G+1]=dirt_dk
for (x,y) in [(3,28),(9,30),(20,29),(27,28),(14,31)]: px[x,y]=dirt_dk
for x in [2,5,8,22,25,29]: px[x,G-1]=grass
# squashed blob: ellipse resting on ground
cx,cy=15.5,G-6.2; rx,ry=10.5,6.6
body=(52,120,212); light=(110,170,236); rim=(36,82,170); hi=(214,236,255)
inside=lambda x,y,k=1.0: ((x+.5-cx)/(rx*k))**2+((y+.5-cy)/(ry*k))**2<=1
for y in range(N):
  for x in range(N):
    if inside(x,y):
      bg=px[x,y]
      # translucent: mix body with background
      d=math.hypot((x+.5-(cx-3.5))/rx,(y+.5-(cy-2.5))/ry)
      tones=[(126,184,242),(92,156,232),(62,128,218),(48,106,198)]
      t=tones[min(3,int(d/0.38))]
      base=lerp(t,bg,0.15)
      if not inside(x,y,0.88) : base=rim
      px[x,y]=base
# flat bottom contact squash: rim row on ground line
for x in range(N):
  if inside(x,G-1): px[x,G-1]=rim
# highlight
for (x,y) in [(10,14),(11,14),(12,14),(9,15),(10,15)]: px[x,y]=hi
px[22,19]=hi;px[21,20]=hi
# goo droplets flying
for (x,y,c) in [(3,15,body),(4,14,light),(28,13,body),(27,12,light),(29,17,body)]: px[x,y]=c
big=img.resize((1024,1024),Image.NEAREST)
big.save(sys.argv[1])
img.resize((180,180),Image.NEAREST).save(sys.argv[2])
