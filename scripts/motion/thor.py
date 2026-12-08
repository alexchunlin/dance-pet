"""Bake Thor's 16-beat IK choreography and matching lightning overlays (Pillow)."""
from math import atan2, cos, degrees, hypot, pi, radians, sin, sqrt
from pathlib import Path

from PIL import Image, ImageDraw

ASSETS = Path(__file__).resolve().parents[2] / "Sources/DancePet/Resources"
SIZE = 88
GROUND = 73
FRAMES_PER_BEAT = 12
# Each pose specifies hips (x,y), rib-cage lean, ankles (x,lift), wrists relative
# to shoulders, then the angle of Mjolnir's handle. Positive lift clears the floor.
HOME = (40,53,0, 29,0,52,0, -10,10,11,9,-32)
SCORE = [
    # Wind up, throw across the body, reach for the recall and hold the catch.
    (0, HOME),
    (.5,(38,57,-3,29,0,52,0,-12,4,7,10,-68)),
    (1,(38,53,2,29,0,52,3,11,-9,7,3,40)),
    (1.5,(39,56,2,29,0,52,0,12,-8,13,4,40)),
    (2,(45,53,3,29,4,52,0,7,-11,14,-5,45)),
    (2.75,(41,57,-2,29,0,52,0,-9,10,5,12,-68)),
    (3,(36,55,-5,29,0,52,0,-15,4,11,-9,-85)),
    (3.65,(36,55,-5,29,0,52,0,-15,4,11,-9,-85)),
    # Running man: high knee, forward placement, then slide back on the downbeat.
    (4,(40,52,2,30,0,47,11,9,8,10,-10,-15)),
    (4.5,(39,56,-2,25,0,54,0,-12,-5,8,11,-50)),
    (5,(43,52,-2,33,12,50,0,-14,-7,-5,11,-65)),
    (5.5,(40,56,2,26,0,57,0,6,9,12,-8,-18)),
    (6,(38,52,2,31,0,48,13,7,9,9,-11,-5)),
    (6.5,(39,56,-2,24,0,55,0,-10,-4,9,12,-45)),
    (7,(43,52,-3,34,13,50,0,-15,-6,-5,10,-62)),
    (7.5,(40,56,1,28,0,53,0,-4,12,11,1,-26)),
    # Kick-ball-change. Drive a heel out, tuck it in and switch support.
    (8,(36,56,-3,29,0,48,8,-11,-9,8,8,-45)),
    (8.5,(36,55,-4,29,0,62,12,-13,-9,13,-4,-48)),
    (9,(40,56,1,32,3,51,0,-4,10,6,12,-15)),
    (9.5,(44,55,4,18,12,51,0,5,-12,12,-7,24)),
    (10,(42,57,2,33,7,51,0,-4,6,7,11,-14)),
    (10.5,(35,55,-3,29,0,59,11,-14,-5,12,-8,-68)),
    (11,(38,56,0,29,0,49,6,-6,11,8,10,-25)),
    (11.5,(41,55,2,29,0,53,0,1,-10,12,0,8)),
    # Overhead wind-up, hammer drop, held low freeze, then recover to beat one.
    (12,(40,56,1,29,0,53,0,-13,5,4,10,-84)),
    (12.75,(44,52,3,29,0,53,0,-10,-11,0,-14,-39)),
    (13.25,(44,52,3,29,0,53,0,3,-15,-5,-13,24)),
    (13.7,(44,52,3,29,0,53,0,3,-15,-5,-13,24)),
    (14,(34,61,-6,29,0,53,0,-13,10,13,-7,-114)),
    (15,(34,61,-6,29,0,53,0,-13,10,13,-7,-114)),
    (15.5,(37,57,-2,27,3,52,0,-12,6,9,6,-64)),
    (16, HOME),
]


def solve(start, target, upper, lower, bend):
    """Two-link planar IK with a fixed bend direction and reachable endpoint."""
    dx, dy = target[0] - start[0], target[1] - start[1]
    distance = hypot(dx, dy)
    ux, uy = (dx / distance, dy / distance) if distance else (0, 1)
    reach = max(abs(upper - lower), min(upper + lower, distance))
    along = (upper**2 - lower**2 + reach**2) / (2 * reach) if reach else 0
    perp = bend * sqrt(max(0, upper**2 - along**2))
    joint = (start[0] + ux*along - uy*perp, start[1] + uy*along + ux*perp)
    return start, joint, (start[0] + ux*reach, start[1] + uy*reach)


def pose(beat):
    for (a, first), (b, last) in zip(SCORE, SCORE[1:]):
        if a <= beat <= b:
            f = (beat-a)/(b-a)
            f = f*f*(3-2*f)
            return [x + (y-x)*f for x, y in zip(first,last)]
    raise ValueError(beat)


def hammer_pose(beat, hand, angle):
    """Spin about the hammer head during flight, matching the grip at both ends."""
    heading = radians(angle)
    tip = (hand[0] + 11*sin(heading), hand[1] - 11*cos(heading))
    if 1 < beat < 3:
        t = (beat - 1) / 2
        arc = sin(pi*t)
        # Pull the head toward the top-right of the stage, then recall it.
        tip = (tip[0] + (72-tip[0])*arc, tip[1] + (12-tip[1])*arc)
        heading += 4*pi*t
    grip = (tip[0] - 11*sin(heading), tip[1] + 11*cos(heading))
    return grip, tip, heading


def render(head, beat):
    hx, hy, lean, lx, ll, rx, rl, ax, ay, bx, by, angle = pose(beat)
    # Leave room on the hammer side for the fully extended swing.
    hx += 8
    ankles = [(lx+8, GROUND-ll), (rx+8, GROUND-rl)]
    # Lower the pelvis just enough to keep both scheduled contacts reachable.
    for side, (x,y) in zip((-1,1),ankles):
        hy = max(hy, y - sqrt(max(0, 25**2 - (x-hx-side*4)**2)))
    chest = (hx+lean, hy-11)
    canvas = Image.new('RGBA',(SIZE,SIZE))
    ink = ImageDraw.Draw(canvas)
    edge = '#292738'
    def line(points, color, width):
        ink.line([(round(x),round(y)) for x,y in points],fill=color,width=width)
    def poly(points, color):
        ink.polygon([(round(x),round(y)) for x,y in points],fill=color,outline=edge)
    def dot(x,y,r,c):
        ink.ellipse((round(x-r),round(y-r),round(x+r),round(y+r)),fill=c)

    cx,cy=chest
    hem = hx-lean*1.5
    poly([(cx-7,cy-2),(cx+7,cy-2),(hem+10,hy+11),(hem+14,hy+16),
          (hem+3,hy+14),(hem-4,hy+17),(hem-14,hy+14)],'#a92f45')
    line([(cx-5,cy+1),(hem-8,hy+12)],'#e45051',2)
    for side,target in zip((-1,1),ankles):
        hip,knee,ankle=solve((hx+side*4,hy),target,12,13,-side)
        assert hypot(ankle[0]-target[0],ankle[1]-target[1]) < .001
        line([hip,knee,ankle],edge,7);line([hip,knee],'#52627b',5)
        line([knee,ankle],'#745146',5);dot(*knee,2,'#a7b4be')
        x,y=ankle
        poly([(x-2,y-3),(x+2,y-3),(x+2+max(0,side*3),y+1),
              (x+2+max(0,side*3),y+3),(x-2+min(0,side*3),y+3),(x-2,y)],'#735040')
    poly([(cx-7,cy-3),(cx+7,cy-3),(hx+5,hy+1),(hx-5,hy+1)],'#455a72')
    line([(hx-5,hy),(hx+5,hy)],'#a78255',3);dot(hx,hy,1,'#ffd88c')
    for side in (-1,1):
        for j in (0,1):
            x,y=cx+side*(4-j),cy+1+j*4
            dot(x,y,2,'#758ca3');dot(x-.5,y-.5,1,'#e5eff1')
    # Isolate Thor's original helmet, hair and face from the full-body idle sprite.
    tilt=degrees(atan2(lean,17))*.6
    helmet=head.rotate(-tilt,resample=Image.Resampling.NEAREST,expand=True)
    canvas.alpha_composite(helmet,(round(cx-helmet.width/2),round(cy-helmet.height-1)))
    for side,dx,dy in [(-1,ax,ay),(1,bx,by)]:
        shoulder=(cx+side*7,cy-1)
        arm=solve(shoulder,(shoulder[0]+dx,shoulder[1]+dy),9,9,-side)
        start,elbow,hand=arm
        line(arm,edge,6);line([start,elbow],'#d39772',4)
        line([elbow,hand],'#f1bb8a',4);dot(*start,3,'#8094a9')
        if side == -1:
            grip,tip,theta=hammer_pose(beat,hand,angle)
            ux,uy=sin(theta),-cos(theta)
            line([grip,tip],'#6e4937',3)
            def corner(along,across):
                return (tip[0]+along*ux-across*uy, tip[1]+along*uy+across*ux)
            poly([corner(-3,-5),corner(3,-5),corner(3,5),corner(-3,5)],'#8da8be')
            line([corner(2,-4),corner(2,4)],'#deeff4',2)
        dot(*hand,2,'#f5c392')
    bolt=Image.new('RGBA',(SIZE,SIZE)); draw=ImageDraw.Draw(bolt)
    x,y=tip
    path=[(min(SIZE-3,x+14),1),(x+4,y*.35),(x+8,y*.34),(x-1,y*.68),(x+3,y*.66),(x,y)]
    draw.line(path, fill='#56baff',width=3);draw.line(path,fill='#e4faff',width=1)
    return canvas,bolt


def build():
    source=Image.open(ASSETS/'thor.png').resize((40,42),Image.Resampling.NEAREST)
    head=source.crop((5,3,32,23))
    head.paste((0,0,0,0),(0,11,5,20))
    count=16*FRAMES_PER_BEAT
    # Index zero is idle. The next 192 tiles loop. Lower half holds the bolts.
    columns=16
    rows=(count+columns)//columns
    atlas=Image.new('RGBA',(columns*SIZE,rows*SIZE*2))
    for index in range(count+1):
        frame,bolt=render(head,max(0,index-1)/FRAMES_PER_BEAT)
        x,y=index%columns*SIZE,index//columns*SIZE
        atlas.paste(frame,(x,y));atlas.paste(bolt,(x,y+rows*SIZE))
    atlas.save(ASSETS/'thor-dance.png',optimize=True)


if __name__ == '__main__':
    build()
