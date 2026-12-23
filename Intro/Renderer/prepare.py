import numpy as np,sys,subprocess
from PIL import Image,ImageDraw,ImageFont
W,H=map(int,sys.argv[1:])
x=np.frombuffer(subprocess.check_output('ffmpeg -v error -i music.mp3 -ac 1 -ar 12000 -f f32le -'.split()),'f')
z=np.abs(np.fft.rfft(np.lib.stride_tricks.sliding_window_view(np.pad(x,600),1200)[::100]*np.hanning(1200)))**2
e=np.stack([z[:,a:b].sum(1)**.5 for a,b in [(2,11),(11,135),(135,540)]],1)
e=np.stack([np.convolve(i,np.hanning(15)/7,'same') for i in e.T],1)
(e/e.max(0)).astype('f').tofile('env')
s=min(W,H)/1080
img=Image.new('RGB',(W,H)); d=ImageDraw.Draw(img)
def text(t,y,size,color,spacing=0):
 f=ImageFont.truetype('DejaVuSans.ttf',round(size*s))
 if not spacing:d.text((W/2,H/2+y*s),t,color,font=f,anchor='mm');return
 x=(W-f.getlength(t)-(len(t)-1)*spacing*s)/2
 for a in t:
  d.text((x,H/2+y*s),a,color,font=f,anchor='lm');x+=f.getlength(a)+spacing*s
text('J.A.R.V.I.S.',279,57,'#ffeacd',17)
text('N A T I V E    /    O N L I N E',346,14,'#e5b36c',3)
img.save('name.ppm')
