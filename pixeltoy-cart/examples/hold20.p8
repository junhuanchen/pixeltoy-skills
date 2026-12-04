pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- hold 20 / survive twenty seconds
-- arrows move, x dash
-- graze danger for score and faster dash
arena={l=4,r=123,t=18,b=125}
burst_cols={7,8,9,12,15}
glyph={
 h={'101','101','111','101','101'},
 o={'111','101','101','101','111'},
 l={'100','100','100','100','111'},
 d={'110','101','101','101','110'},
 ['2']={'111','001','111','100','111'},
 ['0']={'111','101','101','101','111'},
}
function _init()
 cartdata('hold20')
 best=flr(dget(0))
 best_time=dget(1)
 if best_time==nil then best_time=0 end
 state='title'
 frame=0
 newbest=false
 newbesttime=false
 reset_run()
 srand(flr(time()*997)+flr(rnd(30000)))
end
function reset_run()
 p={x=64,y=74,face=1,walk=0,dash=0,dash_cd=0,inv=0,dx=0,dy=0,x_held=false}
 hazards={}
 parts={}
 warns={}
 elapsed=0
 graze=0
 combo=0
 max_combo=0
 comb_t=0
 shake=0
 flash=0
 spawn_t=20
 snipe_t=30
 msg=''
 msg_t=0
 msg_col=10
 graze_sfx=0
 newbest=false
 newbesttime=false
 for i=1,4 do spawn_orb(true) end
end
function start_run()
 reset_run()
 state='play'
 msg='go'
 msg_t=28
 msg_col=10
 sfx(4,0)
end
function say(s,c)
 msg=s
 msg_t=30
 msg_col=c
end
function _update()
 frame+=1
 if shake>0 then shake-=1 end
 if flash>0 then flash-=1 end
 if msg_t>0 then msg_t-=1 end
 if graze_sfx>0 then graze_sfx-=1 end
 update_parts()
 if state=='title' then
  if btnp(4) or btnp(5) then start_run() end
  return
 end
 if state=='play' then
  elapsed+=1
  if comb_t>0 then comb_t-=1 else combo=0 end
  update_player()
  update_hazards()
  if state=='play' then
   update_warns()
   update_spawns()
   update_marks()
   if elapsed>=600 then win_run() end
  end
 elseif btnp(4) or btnp(5) then
  start_run()
 end
end
function update_player()
 local mx,my=0,0
 if btn(0) then mx-=1 end
 if btn(1) then mx+=1 end
 if btn(2) then my-=1 end
 if btn(3) then my+=1 end
 if mx!=0 or my!=0 then
  local m=sqrt(mx*mx+my*my)
  mx/=m
  my/=m
  if mx>0 then p.face=1 elseif mx<0 then p.face=-1 end
  p.walk+=1
 end
 local xdown=btn(5)
 if xdown and not p.x_held and p.dash<=0 and p.dash_cd<=0 then
  local dx,dy=mx,my
  if dx==0 and dy==0 then dx=p.face end
  p.dash=7
  p.dash_cd=27
  p.dx=dx
  p.dy=dy
  p.inv=10
  shake=2
  sfx(1,1)
  for i=1,4 do
   add_part(p.x,p.y,rnd(2)-1,rnd(2)-1,12,8,1)
  end
 end
 p.x_held=xdown
 if p.dash_cd>0 then p.dash_cd-=1 end
 if p.inv>0 then p.inv-=1 end
 if p.dash>0 then
  p.dash-=1
  p.x+=p.dx*4.7
  p.y+=p.dy*4.7
  if p.dash%2==0 then
   add_part(p.x,p.y,rnd(1)-0.5,rnd(1)-0.5,12,7,1)
  end
 else
  p.x+=mx*1.75
  p.y+=my*1.75
 end
 p.x=mid(arena.l+4,p.x,arena.r-4)
 p.y=mid(arena.t+13,p.y,arena.b-6)
end
function edge_spawn()
 local side=flr(rnd(4))
 if side==0 then
  return arena.l-3,arena.t+rnd(arena.b-arena.t),1,rnd(1)-0.5
 elseif side==1 then
  return arena.r+3,arena.t+rnd(arena.b-arena.t),-1,rnd(1)-0.5
 elseif side==2 then
  return arena.l+rnd(arena.r-arena.l),arena.t-3,rnd(1)-0.5,1
 else
  return arena.l+rnd(arena.r-arena.l),arena.b+3,rnd(1)-0.5,-1
 end
end
function spawn_orb(initial)
 if not initial and #hazards>=46 then return end
 local x,y,vx,vy=edge_spawn()
 local m=sqrt(vx*vx+vy*vy)
 if m==0 then m=1 end
 local d=elapsed/600
 local spd=0.7+d*1.15+rnd(0.35)
 if initial then spd=0.65+rnd(0.35) end
 local r=2
 if rnd(1)<0.2+d*0.25 then r=3 end
 local col=8
 local roll=rnd(1)
 if roll<0.18 then col=9 elseif roll<0.28 then col=14 elseif roll<0.32 then col=10 end
 add(hazards,{x=x,y=y,vx=vx/m*spd,vy=vy/m*spd,r=r,col=col,kind=1,g=0,life=0,spd=spd})
end
function spawn_hunter()
 if #hazards>=46 then return end
 local x,y,vx,vy=edge_spawn()
 local m=sqrt(vx*vx+vy*vy)
 if m==0 then m=1 end
 local spd=0.72+elapsed/600*0.35
 add(hazards,{x=x,y=y,vx=vx/m*spd,vy=vy/m*spd,r=3,col=14,kind=2,g=0,life=300,spd=spd})
end
function add_warning()
 local x,y=edge_spawn()
 local dx=p.x-x
 local dy=p.y-y
 local m=sqrt(dx*dx+dy*dy)
 if m<1 then m=1 end
 add(warns,{x=x,y=y,dx=dx/m,dy=dy/m,t=20})
 sfx(5,2)
end
function update_warns()
 for i=#warns,1,-1 do
  local w=warns[i]
  w.t-=1
  if w.t<=0 then
   add(hazards,{x=w.x,y=w.y,vx=w.dx*5,vy=w.dy*5,r=2,col=10,kind=3,g=0,life=70,spd=5})
   deli(warns,i)
   shake=2
   sfx(1,3)
  end
 end
end
function update_spawns()
 local d=elapsed/600
 spawn_t-=1
 if spawn_t<=0 then
  spawn_orb(false)
  spawn_t=flr(38-d*30+rnd(5))
 end
 if elapsed>300 then
  snipe_t-=1
  if snipe_t<=0 and #warns<2 then
   add_warning()
   snipe_t=flr(160-d*35)
  end
 end
 if elapsed==240 or elapsed==390 or elapsed==510 then spawn_hunter() end
end
function update_marks()
 if elapsed==1 then say('go',10) end
 if elapsed==150 then say('15 left',10) shake=1 end
 if elapsed==300 then say('10 left',10) shake=2 end
 if elapsed==450 then say('5 left',8) shake=3 end
 if elapsed==570 then say('1 left',8) shake=4 end
end
function update_hazards()
 for i=#hazards,1,-1 do
  local h=hazards[i]
  local gone=false
  if h.kind==2 then
   local dx=p.x-h.x
   local dy=p.y-h.y
   local m=sqrt(dx*dx+dy*dy)
   if m>0 then
    h.vx+=dx/m*0.028
    h.vy+=dy/m*0.028
    local s=sqrt(h.vx*h.vx+h.vy*h.vy)
    if s>0 then
     h.vx=h.vx/s*h.spd
     h.vy=h.vy/s*h.spd
    end
   end
   h.life-=1
   if h.life<=0 then gone=true end
  end
  h.x+=h.vx
  h.y+=h.vy
  if h.kind!=3 then
   if h.x<arena.l+h.r then h.x=arena.l+h.r h.vx=abs(h.vx) end
   if h.x>arena.r-h.r then h.x=arena.r-h.r h.vx=-abs(h.vx) end
   if h.y<arena.t+h.r then h.y=arena.t+h.r h.vy=abs(h.vy) end
   if h.y>arena.b-h.r then h.y=arena.b-h.r h.vy=-abs(h.vy) end
  else
   h.life-=1
   if h.life<=0 or h.x<arena.l-10 or h.x>arena.r+10 or h.y<arena.t-10 or h.y>arena.b+10 then
    gone=true
   end
  end
  if h.g>0 then h.g-=1 end
  if not gone then check_hazard(h) end
  if gone then deli(hazards,i) end
 end
end
function check_hazard(h)
 if state!='play' then return end
 local dx=p.x-h.x
 local dy=p.y-h.y
 local d2=dx*dx+dy*dy
 local hr=h.r+2
 if d2<hr*hr then
  if p.inv<=0 then die() end
 else
  local gr=h.r+6.5
  if d2<gr*gr and h.g<=0 then graze_hazard(h) end
 end
end
function graze_hazard(h)
 h.g=12
 graze+=1
 combo+=1
 if combo>max_combo then max_combo=combo end
 comb_t=80
 p.dash_cd=max(0,p.dash_cd-3)
 for i=1,3 do
  add_part(h.x+(p.x-h.x)*0.4,h.y+(p.y-h.y)*0.4,rnd(2)-1,rnd(2)-1,10,10,1)
 end
 if graze_sfx<=0 then
  sfx(0,2)
  graze_sfx=3
 end
end
function die()
 if state!='play' then return end
 state='dead'
 shake=12
 flash=3
 sfx(2,3)
 for i=1,28 do
  local a=rnd(1)
  add_part(p.x,p.y,cos(a)*(1+rnd(2)),sin(a)*(1+rnd(2)),burst_cols[flr(rnd(5))+1],20+flr(rnd(20)),flr(rnd(2))+1)
 end
 save_records()
end
function win_run()
 state='win'
 elapsed=600
 shake=5
 sfx(3,3)
 for i=1,42 do
  add_part(rnd(128),arena.t+rnd(10),rnd(2)-1,rnd(2)+0.4,burst_cols[flr(rnd(5))+1],50+flr(rnd(30)),1)
 end
 save_records()
end
function save_records()
 local sc=calc_score()
 newbest=false
 newbesttime=false
 if sc>best then
  best=sc
  dset(0,best)
  newbest=true
 end
 local sec=elapsed/30
 if sec>best_time+0.001 then
  best_time=sec
  dset(1,best_time)
  newbesttime=true
 end
end
function calc_score()
 return flr(elapsed/3)+graze*12+max_combo*5
end
function fmt1(v)
 local w=flr(v)
 local d=flr((v-w)*10+0.001)
 return w..'.'..d
end
function add_part(x,y,vx,vy,c,life,size)
 add(parts,{x=x,y=y,vx=vx,vy=vy,col=c,life=life or 10,maxlife=life or 10,size=size or 1})
end
function update_parts()
 for i=#parts,1,-1 do
  local q=parts[i]
  q.x+=q.vx
  q.y+=q.vy
  q.vy+=0.04
  q.life-=1
  if q.life<=0 then deli(parts,i) end
 end
end
function draw_arena()
 rectfill(arena.l,arena.t,arena.r,arena.b,1)
 for x=arena.l,arena.r,16 do line(x,arena.t,x,arena.b,0) end
 for y=arena.t,arena.b,16 do line(arena.l,y,arena.r,y,0) end
 circ(64,71,32,2)
 circ(64,71,6,2)
 local bc=12
 if state=='play' and elapsed>450 and flr(frame/3)%2==0 then bc=8 end
 rect(arena.l-1,arena.t-1,arena.r+1,arena.b+1,bc)
 line(arena.l-1,arena.t-1,arena.l+6,arena.t-1,7)
 line(arena.l-1,arena.t-1,arena.l-1,arena.t+6,7)
 line(arena.r+1,arena.t-1,arena.r-6,arena.t-1,7)
 line(arena.r+1,arena.t-1,arena.r+1,arena.t+6,7)
 line(arena.l-1,arena.b+1,arena.l+6,arena.b+1,7)
 line(arena.l-1,arena.b+1,arena.l-1,arena.b-6,7)
 line(arena.r+1,arena.b+1,arena.r-6,arena.b+1,7)
 line(arena.r+1,arena.b+1,arena.r+1,arena.b-6,7)
end
function draw_man(x,y,face,walk,dashing,winning)
 x=flr(x)
 y=flr(y)
 line(x-4,y+5,x+4,y+5,0)
 if dashing>0 then
  line(x,y+1,x-face*5,y+4,7)
  line(x,y+1,x-face*3,y+6,15)
 elseif winning then
  line(x-2,y+1,x-3,y+6,7)
  line(x+2,y+1,x+3,y+6,7)
 else
  local a=flr(walk/4)%2==0 and 2 or -2
  line(x-1,y+1,x-1+a,y+6,7)
  line(x+1,y+1,x+1-a,y+6,7)
 end
 rectfill(x-2,y-4,x+2,y+1,12)
 if winning then
  line(x-2,y-3,x-5,y-7,15)
  line(x+2,y-3,x+5,y-7,15)
 elseif dashing>0 then
  line(x-2,y-2,x-5,y-1,15)
  line(x+2,y-2,x+5,y-1,15)
 else
  line(x-2,y-2,x-4,y+1,15)
  line(x+2,y-2,x+4,y+1,15)
 end
 line(x-face*2,y-3,x-face*5,y-4,8)
 line(x-face*2,y-2,x-face*5,y-2,8)
 circfill(x,y-8,3,15)
 rectfill(x-3,y-11,x+3,y-10,0)
 line(x-3,y-9,x+3,y-9,8)
 pset(x+face*2,y-8,0)
 pset(x+face,y-6,8)
end
function draw_hazards()
 for h in all(hazards) do
  local x=flr(h.x)
  local y=flr(h.y)
  if h.kind==2 then
   circ(x,y,h.r+2,flr(frame/4)%2==0 and 14 or 2)
   circfill(x,y,h.r,h.col)
   pset(x-1,y-1,7)
  elseif h.kind==3 then
   line(x-h.vx,y-h.vy,x,y,9)
   line(x-h.vx*2,y-h.vy*2,x-h.vx,y-h.vy,2)
   circfill(x,y,h.r,h.col)
   pset(x-1,y-1,7)
  else
   if h.r>2 then circfill(x-h.vx,y-h.vy,h.r-1,h.col) end
   circfill(x,y,h.r,h.col)
   pset(x-1,y-1,7)
  end
 end
end
function draw_warns()
 for w in all(warns) do
  local blink=flr(w.t/3)%2==0
  for k=0,190,6 do
   local x=w.x+w.dx*k
   local y=w.y+w.dy*k
   if x>=arena.l and x<=arena.r and y>=arena.t and y<=arena.b then
    pset(x,y,blink and 10 or 9)
   end
  end
  circfill(w.x,w.y,2,10)
 end
end
function draw_parts()
 for q in all(parts) do
  local c=q.col
  if q.life<q.maxlife/3 then c=q.col==12 and 1 or 6 end
  rectfill(q.x,q.y,q.x+q.size-1,q.y+q.size-1,c)
 end
end
function draw_hud()
 local remain=max(0,20-elapsed/30)
 local w=flr(128*remain/20)
 local tcol=11
 if remain<=10 then tcol=10 end
 if remain<=5 then tcol=8 end
 if remain<=5 and flr(frame/3)%2==0 then tcol=7 end
 rectfill(0,0,127,16,0)
 print('score',2,1,6)
 print(calc_score(),30,1,7)
 local tt=fmt1(remain)
 print(tt,126-#tt*4,1,tcol)
 print('graze',2,8,6)
 print(graze,34,8,7)
 if combo>1 then print('x'..combo,52,8,10) end
 print('dash',100,8,p.dash_cd<=0 and 11 or 2)
 rectfill(0,14,127,15,1)
 if w>0 then rectfill(0,14,w-1,15,tcol) end
 for x=0,127,16 do pset(x,15,0) end
 line(0,16,127,16,1)
end
function draw_msg()
 if msg_t>0 then
  local w=#msg*4
  local x=64-w/2
  print(msg,x+1,61,0)
  print(msg,x,60,msg_col)
 end
end
function printc(s,y,c)
 print(s,64-#s*2,y,c)
end
function draw_end()
 rectfill(20,34,107,105,0)
 local c=state=='win' and 11 or 8
 rect(22,36,105,103,c)
 if state=='win' then
  printc('you held',44,11)
  printc('20.0 seconds',53,7)
 else
  printc('crushed',44,8)
  printc(fmt1(elapsed/30)..' / 20.0',53,7)
 end
 printc('score '..calc_score(),67,10)
 printc('graze '..graze,75,6)
 local sec=elapsed/30
 local taunt='keep moving'
 if state=='win' then taunt='man of steel'
 elseif sec>=18 then taunt='so close!'
 elseif sec>=15 then taunt='almost there'
 elseif sec>=10 then taunt='tough break'
 elseif sec>=5 then taunt='not bad' end
 printc(taunt,83,6)
 if newbest or newbesttime then
  printc('new best!',91,9)
 else
  printc('best '..fmt1(best_time),91,6)
 end
 if flr(frame/10)%2==0 then printc('z retry',99,7) end
end
function big_text(s,x,y,scale,c1,c2)
 local cx=x
 for i=1,#s do
  local ch=sub(s,i,i)
  local g=glyph[ch]
  if g then
   local col=c1
   if i>4 then col=c2 end
   for r=1,5 do
    for k=1,3 do
     if sub(g[r],k,k)=='1' then
      rectfill(cx+(k-1)*scale,y+(r-1)*scale,cx+k*scale-1,y+r*scale-1,col)
     end
    end
   end
  end
  cx+=4*scale
 end
end
function draw_title()
 cls(1)
 draw_arena()
 for i=1,8 do
  local a=frame/60+i/8
  local rr=30+(i%3)*7
  local x=64+cos(a)*rr
  local y=72+sin(a*1.3+i)*rr*0.7
  local col=8
  if i%3==0 then col=9 elseif i%4==0 then col=14 end
  circfill(x,y,2+(i%2),col)
  pset(x-1,y-1,7)
 end
 draw_man(64,76+sin(frame/22)*2,1,frame,0,false)
 rectfill(0,0,127,33,0)
 line(0,33,127,33,1)
 big_text('hold 20',25,7,3,7,10)
 printc('survive twenty seconds',26,6)
 rectfill(0,97,127,127,0)
 line(0,97,127,97,1)
 printc('press z',102,flr(frame/15)%2==0 and 10 or 6)
 printc('arrows move   x dash',112,6)
 printc('best '..fmt1(best_time)..'   top '..best,120,7)
end
function draw_game()
 cls(1)
 local sx,sy=0,0
 if shake>0 then
  sx=flr(sin(frame*0.37)*shake*0.6)
  sy=flr(cos(frame*0.53)*shake*0.6)
 end
 camera(sx,sy)
 draw_arena()
 draw_warns()
 draw_hazards()
 if state=='play' then
  if not (p.inv>0 and p.dash<=0 and flr(frame/2)%2==0) then
   draw_man(p.x,p.y,p.face,p.walk,p.dash,false)
  end
 elseif state=='win' then
  draw_man(p.x,p.y,p.face,p.walk,0,true)
 end
 draw_parts()
 camera()
 draw_hud()
 if state=='play' then draw_msg() else draw_end() end
 if flash>0 then rectfill(0,0,127,127,8) end
end
function _draw()
 if state=='title' then draw_title() return end
 draw_game()
end
__sfx__
000200002c43030420000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200002064518635146251061500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200001866314653106530c64308633046230000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00020000185401c5402054024540285402c5400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200001c34024340000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200002453628536000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
