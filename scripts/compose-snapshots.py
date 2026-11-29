import sys
from PIL import Image, ImageDraw, ImageFilter
raw, out = sys.argv[1], sys.argv[2]
K=2; SW=1512; MB=32; NOTCH=(185,32)

def wallpaper(w,h,seed_shift=0):
    W,H=w//4,h//4
    base=Image.new("RGB",(W,H))
    px=base.load()
    for y in range(H):
        for x in range(W):
            t=x/W; u=y/H
            r=int(30+90*t+40*u); g=int(28+30*(1-t)+50*u*t); b=int(90+110*(1-t)-30*u)
            px[x,y]=(min(r,255),min(g,255),min(b,255))
    d=ImageDraw.Draw(base)
    for (cx,cy,rad,col) in [(0.18,0.9,0.35,(255,120,90)),(0.75,0.15,0.4,(120,90,255)),(0.55,1.1,0.45,(255,170,80)),(0.95,0.8,0.3,(60,170,255))]:
        d.ellipse([ (cx-rad)*W,(cy-rad*1.6)*H,(cx+rad)*W,(cy+rad*1.6)*H ],fill=col)
    base=base.filter(ImageFilter.GaussianBlur(W/9))
    return base.resize((w,h),Image.BICUBIC).convert("RGBA")

def screen_top(height_pt):
    w,h=SW*K,height_pt*K
    img=wallpaper(w,h)
    # menu bar: translucent dark band
    band=Image.new("RGBA",(w,MB*K),(0,0,0,70)); img.alpha_composite(band,(0,0))
    mb=Image.open(f"{raw}/menubar-window.png")
    left=mb.crop((0,0,285*K,mb.height)); right=mb.crop((1180*K,0,mb.width,mb.height))
    img.alpha_composite(left,(0,0)); img.alpha_composite(right,(1180*K,0))
    # camera housing
    nw,nh=NOTCH[0]*K,(NOTCH[1]-1)*K; x0=(w-nw)//2
    m=Image.new("L",(w,h),0); ImageDraw.Draw(m).rounded_rectangle([x0,-40,x0+nw,nh],radius=9*K,fill=255)
    img.paste((0,0,0,255),(0,0),m)
    ImageDraw.Draw(img).ellipse([w//2-5,nh//2-5,w//2+5,nh//2+5],fill=(18,22,30,255))
    return img

def place(img,panel):
    p=Image.open(panel); img.alpha_composite(p,((img.width-p.width)//2,0)); return img

def merged_music():
    # The offscreen-window capture clips large blurs (the album glow); SwiftUI's renderer draws them right
    # but leaves yellow boxes where AppKit controls sit. Use SwiftUI's pixels inside the panel, except near those boxes.
    from PIL import ImageChops
    w=Image.open(f"{raw}/open-music-window.png").convert("RGBA"); s=Image.open(f"{raw}/open-music-swiftui.png").convert("RGBA")
    r,g,b,a=s.split()
    yellow=ImageChops.multiply(ImageChops.multiply(r.point(lambda v:255 if v>200 else 0),g.point(lambda v:255 if v>140 else 0)),b.point(lambda v:255 if v<90 else 0))
    yellow=yellow.filter(ImageFilter.MaxFilter(17))
    inside=w.getchannel("A").point(lambda v:255 if v==255 else 0)
    mask=ImageChops.subtract(inside,yellow)
    out=w.copy(); out.paste(s,(0,0),mask); out.save("music-merged.png")
    return "music-merged.png"

opens=["home","music","shelf","calendar","clipboard","notes","timer","controls","buddy","agents"]
order={"home":"02","music":"03","shelf":"04","calendar":"05","notes":"06","clipboard":"07","timer":"08","controls":"09","buddy":"10","agents":"12"}
for t in opens:
    img=place(screen_top(290),merged_music() if t=="music" else f"{raw}/open-{t}-window.png")
    img.convert("RGB").save(f"{out}/{order[t]}-open-{t}.png",optimize=True)
closed=[("music","01a"),("track-change","01b"),("timer","01c"),("event","01d"),("airpods","01e"),("volume","01f"),("charging","01g")]
for t,n in closed:
    img=place(screen_top(96),f"{raw}/closed-{t}-window.png")
    cw=820*K; x=(img.width-cw)//2
    img.crop((x,0,x+cw,img.height)).convert("RGB").save(f"{out}/{n}-closed-{t}.png",optimize=True)
# teleprompter strip hanging under the notch
img=screen_top(200)
p=Image.open(f"{raw}/prompter-window.png").convert("RGBA")
img.alpha_composite(p,((img.width-p.width)//2,MB*K))
cw=820*K; x=(img.width-cw)//2
img.crop((x,0,x+cw,img.height)).convert("RGB").save(f"{out}/13-prompter.png",optimize=True)
# onboarding window on the desktop
W,H=1000*K,720*K
bg=wallpaper(W,H)
ob=Image.open(f"{raw}/onboarding-welcome-window.png").convert("RGBA")
mask=Image.new("L",ob.size,0); ImageDraw.Draw(mask).rounded_rectangle([0,0,ob.width-1,ob.height-1],radius=12*K,fill=255)
ox,oy=(W-ob.width)//2,(H-ob.height)//2+10*K
sh=Image.new("RGBA",(W,H),(0,0,0,0)); ImageDraw.Draw(sh).rounded_rectangle([ox,oy+16*K,ox+ob.width,oy+ob.height+16*K],radius=14*K,fill=(0,0,0,150))
bg.alpha_composite(sh.filter(ImageFilter.GaussianBlur(30*K)))
bg.paste(ob,(ox,oy),mask)
ImageDraw.Draw(bg).rounded_rectangle([ox,oy,ox+ob.width-1,oy+ob.height-1],radius=12*K,outline=(255,255,255,30),width=1)
bg.convert("RGB").save(f"{out}/11-onboarding-welcome.png",optimize=True)
